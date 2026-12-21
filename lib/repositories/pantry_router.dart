import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';

/// The one [PantryRepository] the app is given: every call goes to the
/// person's own pantry or their household's, as [HouseholdPantryScope]
/// decides (BUT-2561 del 4). Sitting under `PantryService`, it switches every
/// reader of the pantry at once: the menu's scoring, the list's strike-out,
/// the recipe check, Hem and the check-off.
///
/// The Art. 15 export stays the person's own; the household's rows go in the
/// family export.
class PantryRouter implements PantryRepository {
  PantryRouter({
    required FirebasePantryRepository personal,
    required HouseholdPantryScope? Function() scope,
    required FirebasePantryRepository Function(String householdId) household,
  }) : _personal = personal,
       _scope = scope,
       _household = household;

  final FirebasePantryRepository _personal;

  /// Signed-in scope only; with none (signed out) the own pantry is used.
  final HouseholdPantryScope? Function() _scope;
  final FirebasePantryRepository Function(String householdId) _household;
  final Map<String, FirebasePantryRepository> _households = {};

  /// A household's pantry refusing a member removed meanwhile drops the kept
  /// standing, so the next call reads it again, as `WeekPlanRouter` does.
  Future<T> _guard<T>(
    String userId,
    Future<T> Function(PantryRepository repo) call,
  ) async {
    final repo = await _for(userId);
    try {
      return await call(repo);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied' && !identical(repo, _personal)) {
        _scope()?.invalidate();
      }
      rethrow;
    }
  }

  Future<PantryRepository> _for(String userId) async {
    final householdId = await _scope()?.householdIdFor(userId);
    if (householdId == null) return _personal;
    return _households.putIfAbsent(householdId, () => _household(householdId));
  }

  /// [watch] on whichever pantry is in scope, started again when the scope
  /// changes (a merge, a join).
  Stream<T> _follow<T>(
    String userId,
    Stream<T> Function(PantryRepository repo) watch,
  ) {
    return (_scope()?.changes ?? const Stream<void>.empty())
        .startWith(null)
        .switchMap((_) => Stream.fromFuture(_for(userId)))
        .switchMap(
          (repo) => watch(repo).handleError((Object e) {
            if (e is FirebaseException &&
                e.code == 'permission-denied' &&
                !identical(repo, _personal)) {
              _scope()?.invalidate();
            }
            throw e;
          }),
        );
  }

  @override
  Future<String> add(String userId, PantryItem item) async =>
      _guard(userId, (r) => r.add(userId, item));

  @override
  Future<void> updateFields(
    String userId,
    String itemId,
    Map<String, Object> changes, {
    PantryItem? before,
    bool requireOwnLastChange = false,
  }) => _guard(
    userId,
    (r) => r.updateFields(
      userId,
      itemId,
      changes,
      before: before,
      requireOwnLastChange: requireOwnLastChange,
    ),
  );

  @override
  Future<void> adjustQuantity(
    String userId,
    String itemId,
    double delta,
  ) => _guard(userId, (r) => r.adjustQuantity(userId, itemId, delta));

  @override
  Future<void> remove(
    String userId,
    String itemId, {
    bool requireOwnLastChange = false,
  }) async => _guard(
    userId,
    (r) => r.remove(
      userId,
      itemId,
      requireOwnLastChange: requireOwnLastChange,
    ),
  );

  @override
  Future<List<PantryItem>> getAll(String userId) async =>
      _guard(userId, (r) => r.getAll(userId));

  @override
  Stream<List<PantryItem>> watchAll(String userId) =>
      _follow(userId, (repo) => repo.watchAll(userId));

  @override
  Stream<PantrySnapshot> watchAllWithSource(String userId) =>
      _follow(userId, (repo) => repo.watchAllWithSource(userId));

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 1000,
  }) => _personal.exportAllByUser(userId, maxDocuments: maxDocuments);
}
