import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';

/// Reads `recipe_household_index/{ownerId}`; the client never writes it.
///
/// Not a [BaseFirebaseRepository], for the reason `FirebaseChatGroupRepository`
/// gives: `firestore.rules` refuses every client write and every `list` here,
/// so a serializer would be a dead write path. Who may read is decided by the
/// rule (`readerIds` on the owner's share document) and by the callable.
class FirebaseHouseholdRecipeIndexRepository
    with PermissionValidationMixin
    implements HouseholdRecipeIndexRepository {
  FirebaseHouseholdRecipeIndexRepository({
    FirebaseFirestore? firestore,
    required AuthRepository authRepository,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _authRepository = authRepository,
       _injectedFunctions = functions;

  static const String collection = 'recipe_household_index';

  /// The server's `INDEX_SCHEMA_VERSION`. A newer index is read as empty
  /// rather than guessed at.
  static const int knownSchemaVersion = 1;

  final FirebaseFirestore _firestore;
  final AuthRepository _authRepository;
  final FirebaseFunctions? _injectedFunctions;
  FirebaseFunctions? _functionsCache;

  // europe-west1, as every callable; created on first use so a read-only
  // caller never touches the functions plugin.
  FirebaseFunctions get _functions => _functionsCache ??=
      (_injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1'));

  String _requireUserId(String operation) {
    final userId = _authRepository.currentUserId;
    if (userId == null || userId.isEmpty) {
      logPermissionCheck(
        userId: 'anonymous',
        resource: collection,
        operation: operation,
        granted: false,
        details: 'not signed in',
      );
      throw PermissionDeniedException(
        'Sign-in required for shared household recipes',
        operation: operation,
      );
    }
    return userId;
  }

  @override
  Future<List<Recipe>> readSharedRecipes(String ownerId) async {
    final userId = _requireUserId('read_household_recipe_index');
    if (ownerId.isEmpty || ownerId == userId) return const [];
    try {
      final doc = await _firestore.collection(collection).doc(ownerId).get();
      return recipesFromIndex(ownerId, doc.data());
    } on FirebaseException catch (e) {
      // Not (or no longer) a reader: the owner stopped sharing, the caller
      // left, or is not an adult. Nothing is shared with us.
      if (e.code == 'permission-denied' || e.code == 'not-found') {
        return const [];
      }
      rethrow;
    }
  }

  /// The recipes in one index document. A row is `{core: {...}}` with the
  /// server's locked keys and no owner, so the owner is stamped as
  /// `createdBy`: a dish placed from it must name its owner in the week
  /// (`recipeOwnerId`), or the household could not open it. A row that does
  /// not parse is left out; the rest stand.
  static List<Recipe> recipesFromIndex(
    String ownerId,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return const [];
    final version = data['schemaVersion'];
    if (version is! int || version != knownSchemaVersion) return const [];
    final rows = data['recipes'];
    if (rows is! Map) return const [];
    final out = <Recipe>[];
    for (final entry in rows.entries) {
      final id = entry.key;
      final row = entry.value;
      if (id is! String || id.isEmpty || row is! Map) continue;
      final core = row['core'];
      if (core is! Map) continue;
      try {
        out.add(
          Recipe.fromMap(id, {
            'core': <String, dynamic>{
              ...Map<String, dynamic>.from(core),
              'createdBy': ownerId,
            },
          }),
        );
      } catch (e) {
        AppLogger.warning(
          'Shared household recipe row skipped (${e.runtimeType})',
        );
      }
    }
    return out;
  }

  @override
  Future<HouseholdRecipeShareResult> setShare({
    required String householdId,
    required bool on,
  }) async {
    _requireUserId('set_household_recipe_share');
    final result = await _functions
        .httpsCallable(
          'setHouseholdRecipeShare',
          // The server may build the whole index inside the call (300 s).
          options: HttpsCallableOptions(timeout: const Duration(seconds: 300)),
        )
        .call<Map<String, dynamic>>(<String, dynamic>{
          'householdId': householdId,
          'on': on,
        });
    final data = result.data;
    final ids = data['householdIds'];
    return HouseholdRecipeShareResult(
      on: data['on'] == true,
      householdIds: ids is List ? ids.whereType<String>().toList() : const [],
      indexReady: data['indexReady'] == true,
    );
  }
}
