import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:meta/meta.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';
import 'package:butlery/repositories/household_week_attribution.dart';
import 'package:butlery/repositories/household_week_base_copies.dart';
import 'package:butlery/repositories/household_week_live.dart';
import 'package:butlery/repositories/household_week_refusal_triage.dart';
import 'package:butlery/repositories/interfaces/week_plan_store.dart';
import 'package:butlery/repositories/household_week_scope.dart'
    show HouseholdWeekScopeUnknownException;

export 'package:butlery/repositories/household_week_scope.dart'
    show HouseholdWeekScopeUnknownException;

/// The model id of a household week, `{hid}_{YYYY-Www}`, and the document id
/// it is stored under in `households/{hid}/weeks`, the bare week key.
abstract final class HouseholdWeekId {
  static String of(String householdId, DateTime weekStart) =>
      IsoWeekUtils.weekIdFor(householdId, weekStart);

  /// The week key of [id], or null when [id] is not a week of [householdId].
  static String? weekKeyOf(String householdId, String id) {
    final prefix = '${householdId}_';
    if (!id.startsWith(prefix)) return null;
    final key = id.substring(prefix.length);
    return _weekKey.hasMatch(key) ? key : null;
  }

  // The same pattern `firestore.rules` holds the document id to.
  static final RegExp _weekKey = RegExp(
    r'^20[2-9][0-9]-W(0[1-9]|[1-4][0-9]|5[0-3])$',
  );
}

/// The household whose week someone plans in, and whether the group's coming
/// weeks have been moved into it yet (`startHouseholdWeek`).
typedef HouseholdWeekOwner = ({String householdId, bool started});

/// `households/{hid}/weeks/{YYYY-Www}`: the week a household with two or more
/// members plans together (BUT-2561). Every adult member writes it;
/// `firestore.rules` decides who is an adult member, so the check here is
/// that the caller is a member and the week names its household.
///
/// Reads go to the server first: several people write this week, so a cached
/// copy is not trusted over the server while one can be reached.
class FirebaseHouseholdWeekPlanRepository
    extends BaseFirebaseRepository<WeeklyMenuPlan>
    implements WeekPlanStore {
  FirebaseHouseholdWeekPlanRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
    FirebaseFunctions? functions,
  }) : _injectedFunctions = functions;

  /// The revisions a save's stamps and a merge are compared against.
  final HouseholdWeekBaseCopies baseCopies = HouseholdWeekBaseCopies();

  /// The listener on the household week on screen, which answers its reads.
  late final HouseholdWeekLive live = HouseholdWeekLive(
    listen: (hid, weekKey) =>
        HouseholdWeekLive.snapshotsOf(_weeks(hid).doc(weekKey), fromFirestore),
    mayListen: (hid) => _mayRead(requireCurrentUserId(), hid, 'listen'),
    baseCopies: baseCopies,
    currentUserId: () => currentUserId,
  );

  // Resolved lazily, as in `FirebaseHouseholdRepository`, so unit tests that
  // never call [startHouseholdWeek] need no Firebase app.
  final FirebaseFunctions? _injectedFunctions;
  FirebaseFunctions? _functionsCache;
  FirebaseFunctions get _functions => _functionsCache ??=
      (_injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1'));

  /// The rules refuse a list longer than this.
  static const int maxContributors = 200;

  @override
  String get collectionName => FirestoreCollections.householdWeeks;

  CollectionReference<Map<String, dynamic>> _weeks(String householdId) =>
      firestore
          .collection(FirestoreCollections.households)
          .doc(householdId)
          .collection(FirestoreCollections.householdWeeks);

  @override
  WeeklyMenuPlan fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final householdId = doc.reference.parent.parent!.id;
    return WeeklyMenuPlan.fromMap('${householdId}_${doc.id}', doc.data()!);
  }

  /// The week as stored: `variants` is refused by the rules on a household
  /// week, so it is never sent.
  @override
  Map<String, dynamic> toFirestore(WeeklyMenuPlan entity) =>
      entity.toFirestore()..remove('variants');

  @override
  String getId(WeeklyMenuPlan entity) => entity.id;

  /// Whether [userId] is a member of [householdId], from the household
  /// document; the scope that chose this household has just read it, so the
  /// cache answers without a read.
  Future<bool> _isMember(String userId, String householdId) async {
    try {
      final snap = await getDocCacheFirst(
        firestore.collection(FirestoreCollections.households).doc(householdId),
      );
      final members = snap.data()?['memberUserIds'];
      return members is List && members.contains(userId);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  bool _namesItsHousehold(WeeklyMenuPlan plan) {
    final hid = plan.householdId;
    return hid != null &&
        plan.userId == hid &&
        HouseholdWeekId.weekKeyOf(hid, plan.id) != null;
  }

  @override
  Future<bool> validateCreatePermission(
    String userId,
    WeeklyMenuPlan entity,
  ) async =>
      _namesItsHousehold(entity) &&
      await _isMember(userId, entity.householdId!);

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    WeeklyMenuPlan? entity,
  ) async => _isMember(userId, resourceId);

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    WeeklyMenuPlan entity,
  ) async =>
      _namesItsHousehold(entity) &&
      entity.id == resourceId &&
      await _isMember(userId, entity.householdId!);

  /// Only the server deletes a household's weeks.
  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  Future<bool> _mayRead(String actorId, String householdId, String op) async {
    if (await validateReadPermission(actorId, householdId, null)) return true;
    logPermissionCheck(
      userId: actorId,
      resource: 'households/$householdId/$collectionName',
      operation: op,
      granted: false,
      auditRepository: auditRepository,
    );
    return false;
  }

  /// [userId] is the household id here. The week [live] watches is answered
  /// by its listener; any other, or that one once the listener gives up
  /// waiting, is read from the server first.
  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final householdId = userId;
    final actorId = requireCurrentUserId();
    final watched = await live.read(
      householdId,
      HouseholdWeekLive.weekKeyOf(weekStart),
    );
    if (watched.answered) return watched.week;
    if (!await _mayRead(actorId, householdId, 'fetchForWeek')) {
      throw PermissionDeniedException(
        'Household week read denied',
        resource: collectionName,
        operation: 'read',
      );
    }
    final DocumentSnapshot<Map<String, dynamic>> snapshot;
    try {
      snapshot = await _weeks(
        householdId,
      ).doc(IsoWeekUtils.weekKeyOf(weekStart)).get();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      // The cached household can still list someone who has left; the rules
      // answer for the server's copy.
      logPermissionCheck(
        userId: actorId,
        resource: 'households/$householdId/$collectionName',
        operation: 'fetchForWeek',
        granted: false,
        details: 'refused by the server',
        auditRepository: auditRepository,
      );
      throw PermissionDeniedException(
        'Household week read refused',
        resource: collectionName,
        operation: 'read',
      );
    }
    if (!snapshot.exists) return null;
    final week = fromFirestore(snapshot);
    // With pending writes it is this device's own save, recorded when sent.
    if (!snapshot.metadata.hasPendingWrites) {
      baseCopies.recordServer(actorId, week);
    }
    return week;
  }

  /// The household whose week [userId] plans in: their active household
  /// (`Household.pickActive`) when it is linked to a group and has two or more
  /// members, else null. One query. Throws when the answer comes only from an
  /// on-device cache that holds no household, because offline "none" cannot
  /// be told from "never fetched", and a wrong "none" would plan in the
  /// person's own week instead (BUT-2561).
  Future<String?> householdWeekOwnerFor(String userId) async =>
      (await householdWeekOwner(userId))?.householdId;

  /// [householdWeekOwnerFor] together with whether `startHouseholdWeek` has
  /// run for that household, from the same query.
  Future<HouseholdWeekOwner?> householdWeekOwner(String userId) async {
    if (requireCurrentUserId() != userId) {
      throw PermissionDeniedException(
        'Household week scope asked for another account',
        resource: FirestoreCollections.households,
        operation: 'householdWeekOwnerFor',
      );
    }
    final snap = await firestore
        .collection(FirestoreCollections.households)
        .where('memberUserIds', arrayContains: userId)
        .limit(50)
        .get();
    if (snap.docs.isEmpty) {
      if (snap.metadata.isFromCache) {
        throw const HouseholdWeekScopeUnknownException();
      }
      return null;
    }
    final active = Household.pickActive(
      [for (final d in snap.docs) Household.fromMap(d.id, d.data())],
      userId,
    );
    if (active == null || !active.isLinkedToGroup) return null;
    if (active.members.length < 2) return null;
    return (
      householdId: active.id,
      started: active.householdWeekStartedAt != null,
    );
  }

  /// Moves the household group's coming weeks into the household's week, once
  /// (`startHouseholdWeek`; the server stamps the household when done).
  Future<void> startHouseholdWeek(String householdId) async {
    try {
      await _functions
          .httpsCallable(
            'startHouseholdWeek',
            // A failed start is retried next session, so the first week read
            // should not wait long on it.
            options: HttpsCallableOptions(timeout: const Duration(seconds: 15)),
          )
          .call<Object?>({'householdId': householdId});
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied') {
        logPermissionCheck(
          userId: requireCurrentUserId(),
          resource: 'households/$householdId',
          operation: 'startHouseholdWeek',
          granted: false,
          details: e.message,
          auditRepository: auditRepository,
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> save(WeeklyMenuPlan plan) =>
      saveWithMealBoxTakes(plan, const []);

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) async {
    final actorId = requireCurrentUserId();
    if (!await validateUpdatePermission(actorId, plan.id, plan)) {
      logPermissionCheck(
        userId: actorId,
        resource: 'households/${plan.householdId}/$collectionName',
        operation: 'save',
        granted: false,
        details: 'week ${IsoWeekUtils.weekKeyOf(plan.weekStartDate)}',
        auditRepository: auditRepository,
      );
      throw PermissionDeniedException(
        'Household week save denied',
        resource: collectionName,
        operation: 'save',
      );
    }
    final householdId = plan.householdId!;
    final ref = _weeks(householdId).doc(
      HouseholdWeekId.weekKeyOf(householdId, plan.id),
    );
    final stamped = HouseholdWeekAttribution.stamp(
      plan: plan.copyWith(
        updatedAt: plan.updatedAt,
        contributorUserIds: contributorsAfterSave(plan, actorId),
      ),
      baseEntries: baseCopies.entriesBefore(actorId, plan),
      actorId: actorId,
      now: clock.now(),
    );
    final data = toFirestore(stamped);
    final ownTakes = await _ownBoxTakes(actorId, takes);
    baseCopies.recordPending(actorId, stamped);
    try {
      if (ownTakes.isEmpty) {
        await ref.set(data);
      } else {
        final batch = firestore.batch()..set(ref, data);
        for (final take in ownTakes) {
          batch.set(
            FirebaseMealBoxRepository.takeRef(firestore, actorId, take),
            FirebaseMealBoxRepository.takeWriteMap(take),
            SetOptions(merge: true),
          );
        }
        await batch.commit();
      }
      baseCopies.confirm(actorId, stamped);
    } on FirebaseException catch (e) {
      baseCopies.forget(actorId, stamped);
      if (e.code != 'permission-denied') rethrow;
      await HouseholdWeekRefusalTriage.resolve(
        ref: ref,
        plan: plan,
        parse: fromFirestore,
        error: e,
        resource: collectionName,
        onStored: (stored) => baseCopies.recordServer(actorId, stored),
      );
    }
  }

  /// Everyone who left a trace on [plan] plus [actorId], the stored list
  /// first. The rules only let the list grow, and refuse it above
  /// [maxContributors]; past that only the actor is added.
  @visibleForTesting
  static List<String> contributorsAfterSave(
    WeeklyMenuPlan plan,
    String actorId,
  ) {
    final all = <String>{
      ...plan.contributorUserIds,
      actorId,
      for (final e in plan.entries) ...[
        if (e.proposedBy != null && e.proposedBy!.isNotEmpty) e.proposedBy!,
        if (e.recipeOwnerId != null && e.recipeOwnerId!.isNotEmpty)
          e.recipeOwnerId!,
        ...e.votedInBy.where((id) => id.isNotEmpty),
      ],
    };
    if (all.length <= maxContributors) return all.toList();
    return <String>{...plan.contributorUserIds, actorId}.toList();
  }

  /// The takes whose box is the actor's own: a box in a household week can
  /// be another member's, and only its owner may write `users/{uid}/meal_boxes`.
  /// Read from the cache where the fridge list has been opened.
  Future<List<MealBoxTake>> _ownBoxTakes(
    String actorId,
    List<MealBoxTake> takes,
  ) async {
    final own = <MealBoxTake>[];
    for (final take in takes) {
      try {
        final snap = await getDocCacheFirst(
          FirebaseMealBoxRepository.takeRef(firestore, actorId, take),
        );
        if (snap.exists) own.add(take);
      } on FirebaseException catch (e) {
        AppLogger.warning('Box take ${take.boxId} skipped: ${e.code}');
      }
    }
    return own;
  }

  /// How many weeks from the current one a recipe deletion looks at. Older
  /// weeks keep the dish, as history.
  static const int scrubWeeksAhead = 60;

  /// Removes [recipeId] from this and coming weeks of household [userId]
  /// (the household id). One query; a week is written only when it held the
  /// recipe, as a new revision, so a stale copy is refused and retried once.
  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async {
    final householdId = userId;
    final actorId = requireCurrentUserId();
    if (!await _isMember(actorId, householdId)) {
      logPermissionCheck(
        userId: actorId,
        resource: 'households/$householdId/$collectionName',
        operation: 'removeRecipeFromAllPlans',
        granted: false,
        auditRepository: auditRepository,
      );
      return 0;
    }
    final snapshot = await _weeks(householdId)
        .where(
          FieldPath.documentId,
          isGreaterThanOrEqualTo: IsoWeekUtils.weekKeyOf(clock.now()),
        )
        .limit(scrubWeeksAhead)
        .get();
    var changed = 0;
    for (final doc in snapshot.docs) {
      if (await _scrubRecipe(
        doc.reference,
        fromFirestore(doc),
        recipeId,
        actorId,
      )) {
        changed++;
      }
    }
    return changed;
  }

  Future<bool> _scrubRecipe(
    DocumentReference<Map<String, dynamic>> ref,
    WeeklyMenuPlan read,
    String recipeId,
    String actorId,
  ) async {
    var plan = read;
    for (var attempt = 1; ; attempt++) {
      final kept = plan.entries.where((e) => e.recipeId != recipeId).toList();
      final scrubbed = plan
          .copyWith(entries: kept)
          .withoutLunchboxesOf(recipeId);
      if (kept.length == plan.entries.length &&
          scrubbed.lunchboxes.length == plan.lunchboxes.length) {
        return false;
      }
      final next = scrubbed.nextRevision();
      final asMap = toFirestore(next);
      try {
        await ref.update({
          'entries': asMap['entries'],
          'lunchboxes': asMap['lunchboxes'] ?? FieldValue.delete(),
          'revId': next.revId,
          'baseRevId': next.baseRevId,
          'contributorUserIds': FieldValue.arrayUnion([actorId]),
        });
        return true;
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied' || attempt >= 2) rethrow;
        final fresh = await ref.get(const GetOptions(source: Source.server));
        if (!fresh.exists) return false;
        plan = fromFirestore(fresh);
      }
    }
  }
}
