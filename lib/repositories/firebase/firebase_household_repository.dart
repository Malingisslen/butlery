import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:meta/meta.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/household_meal_box_merge_call.dart';
import 'package:butlery/repositories/firebase/household_row_export.dart';
import 'package:butlery/repositories/firebase/household_share_standing.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

/// Firestore implementation of [HouseholdRepository].
///
/// Top-level `households` collection (NOT user-scoped). Access is gated by
/// membership: a member can read; only an admin can change its name, and an
/// admin or edit member can change a nutrition food choice. Permission checks
/// for update read the CURRENT document — never the caller-supplied new state — so a
/// caller cannot grant themselves admin by submitting an elevated entity.
/// Firestore rules are the authoritative second layer (see firestore.rules).
class FirebaseHouseholdRepository extends BaseFirebaseRepository<Household>
    implements HouseholdRepository {
  /// 50 is a generous ceiling that also caps
  /// the read fan-out if the data is ever malformed.
  static const int _maxHouseholdsPerUser = 50;

  FirebaseHouseholdRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
    FirebaseFunctions? functions,
    required HomeHouseholdLookup homeHouseholdFor,
  }) : _injectedFunctions = functions,
       _homeHouseholdFor = homeHouseholdFor;

  /// The person's "Mitt hem", which every pick of their active household
  /// here takes first.
  final HomeHouseholdLookup _homeHouseholdFor;

  @visibleForTesting
  HomeHouseholdLookup get homeHouseholdFor => _homeHouseholdFor;

  /// Resolved lazily so constructing the repository never calls
  /// `FirebaseFunctions.instanceFor`, which throws in unit tests that do not
  /// initialise Firebase; only [joinGroupHousehold] needs it.
  final FirebaseFunctions? _injectedFunctions;
  FirebaseFunctions? _functionsCache;
  FirebaseFunctions get _functions => _functionsCache ??=
      (_injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1'));

  @override
  String get collectionName => FirestoreCollections.households;

  @override
  Household fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Household.fromMap(doc.id, doc.data()!);

  @override
  Map<String, dynamic> toFirestore(Household entity) => entity.toFirestore();

  @override
  String getId(Household entity) => entity.id;

  /// Loads the stored household without running read-permission validation —
  /// used internally by update/delete permission checks to inspect the
  /// authoritative current state.
  Future<Household?> _loadRaw(String id) async {
    final doc = await collection.doc(id).get();
    if (!doc.exists) return null;
    return fromFirestore(doc);
  }

  @override
  Future<bool> validateCreatePermission(String userId, Household entity) async {
    // You can only create a household you are a member of.
    return entity.isMember(userId);
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Household? entity,
  ) async {
    // The base read() fetches the doc first, so a null entity only reaches
    // here when the doc genuinely doesn't exist — nothing to protect. Firestore
    // rules are the authoritative isolation layer.
    if (entity == null) return true;
    return entity.isMember(userId);
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Household entity,
  ) async {
    // Check the CURRENT doc, not the submitted entity — prevents self-elevation.
    final current = await _loadRaw(resourceId);
    if (current == null) return false;
    return current.canAdmin(userId);
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  @override
  Future<List<Household>> getForUser(String userId) async {
    // A caller may only list their OWN households.
    final callerId = requireCurrentUserId();
    if (callerId != userId) {
      AppLogger.warning(
        'getForUser denied: ${callerId.maskedUserId} requested '
        '${userId.maskedUserId}',
      );
      return [];
    }
    final snap = await collection
        .where('memberUserIds', arrayContains: userId)
        .limit(_maxHouseholdsPerUser)
        .get();
    return snap.docs.map(fromFirestore).toList();
  }

  @override
  Future<Household?> getActiveForUser(String userId) async =>
      Household.pickActive(
        await getForUser(userId),
        userId,
        homeHouseholdId: _homeHouseholdFor(userId),
      );

  @override
  Future<HouseholdShareStanding?> shareStanding(String userId) async {
    final callerId = requireCurrentUserId();
    if (callerId != userId) {
      logPermissionCheck(
        userId: callerId,
        resource: collectionName,
        operation: 'shareStanding',
        granted: false,
        details: 'asked for another account',
        auditRepository: auditRepository,
      );
      return null;
    }
    return readHouseholdShareStanding(
      collection
          .where('memberUserIds', arrayContains: userId)
          .limit(_maxHouseholdsPerUser),
      userId,
      homeHouseholdId: _homeHouseholdFor(userId),
    );
  }

  @override
  Future<HouseholdPantryMergeResult> mergeOwnPantryIntoHousehold() async {
    final callerId = requireCurrentUserId();
    var moved = 0;
    var merged = 0;
    var skipped = 0;
    // The server moves at most 400 rows a call and says how many are left;
    // ten calls cover the 2 000 rows a household pantry may hold.
    for (var call = 0; call < 10; call++) {
      final Map<String, dynamic> data;
      try {
        final result = await _functions
            .httpsCallable(
              'mergeOwnPantryIntoHousehold',
              options: HttpsCallableOptions(
                timeout: const Duration(seconds: 90),
              ),
            )
            .call<Map<String, dynamic>>(<String, dynamic>{});
        data = Map<String, dynamic>.from(result.data);
      } on FirebaseFunctionsException catch (e) {
        if (e.code == 'failed-precondition' &&
            e.message == 'household-pantry-too-large') {
          // An earlier call may already have moved rows.
          throw HouseholdPantryTooLargeException(movedBefore: moved + merged);
        }
        if (e.code == 'permission-denied') {
          logPermissionCheck(
            userId: callerId,
            resource: collectionName,
            operation: 'mergeOwnPantryIntoHousehold',
            granted: false,
            details: e.message,
            auditRepository: auditRepository,
          );
        }
        rethrow;
      }
      if (data['status'] == 'disabled') {
        return const HouseholdPantryMergeResult.disabled();
      }
      moved += (data['moved'] as num?)?.toInt() ?? 0;
      merged += (data['merged'] as num?)?.toInt() ?? 0;
      skipped = (data['skipped'] as num?)?.toInt() ?? 0;
      final remaining = (data['remaining'] as num?)?.toInt() ?? 0;
      if (remaining <= 0) {
        return _mergeLogged(
          callerId,
          HouseholdPantryMergeResult(
            moved: moved,
            merged: merged,
            skipped: skipped,
          ),
        );
      }
    }
    // Rows were still left after ten calls; the next start picks them up.
    return _mergeLogged(
      callerId,
      HouseholdPantryMergeResult(
        moved: moved,
        merged: merged,
        skipped: skipped,
        complete: false,
      ),
    );
  }

  @override
  Future<HouseholdMealBoxMergeResult> mergeOwnMealBoxesIntoHousehold() async {
    final callerId = requireCurrentUserId();
    final result = await callMergeOwnMealBoxes(
      _functions,
      onDenied: (message) => logPermissionCheck(
        userId: callerId,
        resource: collectionName,
        operation: 'mergeOwnMealBoxesIntoHousehold',
        granted: false,
        details: message,
        auditRepository: auditRepository,
      ),
    );
    if (result.disabled) return result;
    // The move cannot be undone, so it leaves a trace, as the pantry's does.
    logPermissionCheck(
      userId: callerId,
      resource: collectionName,
      operation: 'mergeOwnMealBoxesIntoHousehold',
      granted: true,
      details:
          'moved ${result.moved}, merged ${result.merged}, '
          'skipped ${result.skipped}, remaining ${result.remaining}',
      auditRepository: auditRepository,
    );
    return result;
  }

  /// The move cannot be undone, so it leaves a trace like a refusal does.
  HouseholdPantryMergeResult _mergeLogged(
    String callerId,
    HouseholdPantryMergeResult result,
  ) {
    logPermissionCheck(
      userId: callerId,
      resource: collectionName,
      operation: 'mergeOwnPantryIntoHousehold',
      granted: true,
      details:
          'moved ${result.moved}, merged ${result.merged}, '
          'skipped ${result.skipped}, complete ${result.complete}',
      auditRepository: auditRepository,
    );
    return result;
  }

  @override
  Future<Household> ensureForUser(String userId) async {
    final existing = await getActiveForUser(userId);
    if (existing != null) return existing;
    AppLogger.info('Creating first household for ${userId.maskedUserId}');
    return create(Household.create(creatorId: userId));
  }

  @override
  Future<String> joinGroupHousehold({
    required String ownerId,
    required String groupId,
  }) async {
    final result = await _functions
        .httpsCallable('joinGroupHousehold')
        .call<Map<String, dynamic>>(<String, dynamic>{
          'ownerId': ownerId,
          'groupId': groupId,
        });
    return result.data['householdId'] as String;
  }

  /// Mirrors `firestore.rules`: the same key shape, a positive id, and one
  /// key per write named in `nutritionChoiceKey`.
  static final RegExp _choiceKeyShape = RegExp(r'^[a-zåäö0-9_]{1,60}$');

  @override
  Future<void> setNutritionFoodChoice({
    required String householdId,
    required String key,
    required int? foodId,
  }) async {
    if (!_choiceKeyShape.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'not a nutrition choice key');
    }
    if (foodId != null && foodId <= 0) {
      throw ArgumentError.value(foodId, 'foodId', 'must be positive');
    }
    final userId = requireCurrentUserId();
    final current = await _loadRaw(householdId);
    final allowed = current != null && current.canEdit(userId);
    logPermissionCheck(
      userId: userId,
      resource: 'Household/$householdId/nutritionFoodChoices',
      operation: 'update',
      granted: allowed,
      auditRepository: auditRepository,
    );
    if (!allowed) {
      throw StateError('Not allowed to change this household');
    }
    await collection.doc(householdId).update({
      FieldPath(['nutritionFoodChoices', key]): foodId ?? FieldValue.delete(),
      'nutritionChoiceKey': key,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setMealFit(String householdId, MealFit mealFit) async {
    final userId = requireCurrentUserId();
    final current = await _loadRaw(householdId);
    final allowed = current != null && current.isMember(userId);
    logPermissionCheck(
      userId: userId,
      resource: 'Household/$householdId/mealFit',
      operation: 'update',
      granted: allowed,
      auditRepository: auditRepository,
    );
    if (!allowed) {
      throw StateError('Not allowed to change this household');
    }
    await collection.doc(householdId).update({
      'mealFit': mealFit == MealFit.allFit ? FieldValue.delete() : mealFit.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setNutritionAmountChoice({
    required String householdId,
    required String key,
    required NutritionAmountChoice? choice,
  }) async {
    if (!NutritionAmountChoice.keyShape.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'not a nutrition amount key');
    }
    if (choice != null && !choice.isValid) {
      throw ArgumentError.value(choice, 'choice', 'not an allowed amount');
    }
    final userId = requireCurrentUserId();
    final current = await _loadRaw(householdId);
    final allowed = current != null && current.canEdit(userId);
    logPermissionCheck(
      userId: userId,
      resource: 'Household/$householdId/nutritionAmountChoices',
      operation: 'update',
      granted: allowed,
      auditRepository: auditRepository,
    );
    if (!allowed) {
      throw StateError('Not allowed to change this household');
    }
    final stored = current.nutritionAmountChoices;
    if (choice != null &&
        !stored.containsKey(key) &&
        stored.length >= NutritionAmountChoice.maxEntries) {
      throw const NutritionAmountChoicesFullException();
    }
    await collection.doc(householdId).update({
      FieldPath(['nutritionAmountChoices', key]):
          choice?.toMap() ?? FieldValue.delete(),
      'nutritionAmountKey': key,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<bool> isMember(String householdId, String userId) async {
    // Defense-in-depth: only answer membership questions about the caller.
    if (requireCurrentUserId() != userId) return false;
    final household = await _loadRaw(householdId);
    return household?.isMember(userId) ?? false;
  }

  static const int _weekExportPage = 100;

  @override
  Future<List<({String weekKey, Map<String, dynamic> data})>> exportWeeks(
    String householdId,
  ) async {
    if (!await _mayExport(householdId, 'weeks')) return const [];
    // Never capped: every week is read.
    final rows = await readHouseholdRowPages(
      collection
          .doc(householdId)
          .collection(FirestoreCollections.householdWeeks)
          .orderBy(FieldPath.documentId),
      null,
      pageSize: _weekExportPage,
    );
    return [for (final r in rows) (weekKey: r.id, data: r.data)];
  }

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportListItems(
    String householdId, {
    required int maxDocuments,
  }) => _exportRows(
    householdId,
    'lists/main/household_list_items',
    (household) => household
        .collection(FirestoreCollections.householdLists)
        .doc(FirestoreCollections.householdMainList)
        .collection(FirestoreCollections.householdListItems),
    maxDocuments,
  );

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportPantry(
    String householdId, {
    required int maxDocuments,
  }) => _exportRows(
    householdId,
    'household_pantry',
    (household) => household.collection(FirestoreCollections.householdPantry),
    maxDocuments,
  );

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportMealBoxes(
    String householdId, {
    required int maxDocuments,
  }) => _exportRows(
    householdId,
    'household_meal_boxes',
    (household) =>
        household.collection(FirestoreCollections.householdMealBoxes),
    maxDocuments,
  );

  @override
  Future<List<({String id, Map<String, dynamic> data})>> exportDishWishes(
    String householdId, {
    required int maxDocuments,
  }) => _exportRows(
    householdId,
    'dish_wishes',
    (household) =>
        household.collection(FirestoreCollections.householdDishWishes),
    maxDocuments,
  );

  @override
  Future<Map<String, dynamic>?> exportOwnAway(String householdId) async {
    if (!await _mayExport(householdId, 'household_away')) return null;
    final own = await collection
        .doc(householdId)
        .collection(FirestoreCollections.householdAway)
        .doc(requireCurrentUserId())
        .get();
    return own.data();
  }

  /// Whether the caller is a member of [householdId], logged as a read of
  /// [resource] either way.
  Future<bool> _mayExport(String householdId, String resource) async {
    final userId = requireCurrentUserId();
    final household = await _loadRaw(householdId);
    final allowed = household?.isMember(userId) ?? false;
    logPermissionCheck(
      userId: userId,
      resource: 'Household/$householdId/$resource',
      operation: 'read',
      granted: allowed,
      auditRepository: auditRepository,
    );
    return allowed;
  }

  Future<List<({String id, Map<String, dynamic> data})>> _exportRows(
    String householdId,
    String resource,
    CollectionReference<Map<String, dynamic>> Function(
      DocumentReference<Map<String, dynamic>> household,
    )
    rowsOf,
    int maxDocuments,
  ) async {
    if (!await _mayExport(householdId, resource) || maxDocuments <= 0) {
      return const [];
    }
    return readHouseholdRowPages(
      rowsOf(collection.doc(householdId)).orderBy(FieldPath.documentId),
      maxDocuments,
    );
  }
}
