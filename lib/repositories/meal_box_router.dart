import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';

/// The one [MealBoxRepository] the app is given: every call goes to the
/// person's own boxes or their household's, as
/// [HouseholdPantryScope.mealBoxHouseholdIdFor] decides (BUT-2561). Sitting
/// under `MealBoxService`, it switches the fridge list, the lunch picker and
/// the cooked-food flow at once.
///
/// Each call asks the scope, which keeps its answer for the session, so the
/// router adds no read of its own.
class MealBoxRouter implements MealBoxRepository {
  MealBoxRouter({
    required FirebaseMealBoxRepository personal,
    required HouseholdPantryScope? Function() scope,
    required String? Function() currentUserId,
    required FirebaseMealBoxRepository Function(String householdId) household,
  }) : _personal = personal,
       _scope = scope,
       _currentUserId = currentUserId,
       _household = household;

  final FirebaseMealBoxRepository _personal;

  /// Signed-in scope only; with none (signed out) the own boxes are used.
  final HouseholdPantryScope? Function() _scope;
  final String? Function() _currentUserId;
  final FirebaseMealBoxRepository Function(String householdId) _household;
  final Map<String, FirebaseMealBoxRepository> _households = {};

  /// The household boxes that refused, until a call succeeds, and the sign-in
  /// they refused in: the router outlives it.
  MealBoxRepository? _refusedBy;
  HouseholdPantryScope? _refusedIn;

  /// A household refusing a member removed meanwhile drops the kept standing,
  /// so the next call reads it again, as `PantryRouter` does. Only the first
  /// refusal in a row tells the scope's listeners: the fridge list reads the
  /// boxes again when told, so telling it of every refusal would never end
  /// (BUT-2615).
  Future<T> _guard<T>(
    Future<T> Function(MealBoxRepository repo) call,
  ) async {
    final scope = _scope();
    final repo = await _for();
    try {
      final result = await call(repo);
      _refusedBy = null;
      return result;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied' && !identical(repo, _personal)) {
        final again =
            identical(repo, _refusedBy) && identical(scope, _refusedIn);
        _refusedBy = repo;
        _refusedIn = scope;
        again ? scope?.forget() : scope?.invalidate();
      }
      rethrow;
    }
  }

  Future<MealBoxRepository> _for() async {
    final userId = _currentUserId();
    if (userId == null) return _personal;
    final householdId = await _scope()?.mealBoxHouseholdIdFor(userId);
    if (householdId == null) return _personal;
    return _households.putIfAbsent(householdId, () => _household(householdId));
  }

  @override
  Future<List<MealBox>> list({
    int limit = FirebaseMealBoxRepository.defaultListLimit,
  }) => _guard((r) => r.list(limit: limit));

  @override
  Future<String> add(MealBox box) => _guard((r) => r.add(box));

  @override
  Future<void> setCount(String id, int count) =>
      _guard((r) => r.setCount(id, count));

  @override
  Future<void> adjustCount(String id, int delta) =>
      _guard((r) => r.adjustCount(id, delta));

  @override
  Future<void> foldTakes(MealBox box, Iterable<String> eatenKeys) =>
      _guard((r) => r.foldTakes(box, eatenKeys));

  /// Not guarded: it follows a [list] the household just answered, so a
  /// refusal says nothing about the membership. Telling the scope's listeners
  /// would have the fridge list read and tidy again without end (BUT-2615).
  @override
  Future<MealBox?> tidy(
    MealBox box, {
    required DateTime today,
    required Duration emptyGrace,
  }) async => (await _for()).tidy(box, today: today, emptyGrace: emptyGrace);

  @override
  Future<void> delete(String id) => _guard((r) => r.delete(id));

  @override
  Future<void> restore(MealBox box) => _guard((r) => r.restore(box));

  @override
  Future<void> setStoredOn(String id, DateTime storedOn) =>
      _guard((r) => r.setStoredOn(id, storedOn));

  @override
  Future<String> move(MealBox box, MealBoxLocation to, DateTime storedOn) =>
      _guard((r) => r.move(box, to, storedOn));

  @override
  Future<void> undoMove(MealBox original, String movedId) =>
      _guard((r) => r.undoMove(original, movedId));
}
