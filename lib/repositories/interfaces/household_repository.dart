import 'package:butlery/models/household.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/repositories/interfaces/repository.dart';

/// See [HouseholdRepository.shareStanding].
typedef HouseholdShareStanding = ({
  String householdId,
  bool shared,
  bool pantryMerged,
  // Stamped by its own call, so the pantry can be merged without the boxes.
  bool mealBoxesMerged,
});

/// What one merge of the own pantry did. [skipped] rows (no name) stay in
/// the own pantry; [complete] is false when rows were still left to move.
class HouseholdPantryMergeResult {
  const HouseholdPantryMergeResult({
    required this.moved,
    required this.merged,
    required this.skipped,
    this.complete = true,
  }) : disabled = false;

  /// The server's own switch is off; nothing moved.
  const HouseholdPantryMergeResult.disabled()
    : moved = 0,
      merged = 0,
      skipped = 0,
      complete = false,
      disabled = true;

  final int moved;
  final int merged;
  final int skipped;
  final bool complete;
  final bool disabled;
}

/// What one call of the own fridge and freezer boxes' merge did. [skipped]
/// boxes (outside the household rule's bounds) stay among the own boxes;
/// [remaining] boxes were not reached and need another call.
class HouseholdMealBoxMergeResult {
  const HouseholdMealBoxMergeResult({
    required this.moved,
    required this.merged,
    required this.skipped,
    this.remaining = 0,
  }) : disabled = false;

  /// The server's own switch is off; nothing moved.
  const HouseholdMealBoxMergeResult.disabled()
    : moved = 0,
      merged = 0,
      skipped = 0,
      remaining = 0,
      disabled = true;

  final int moved;
  final int merged;
  final int skipped;
  final int remaining;
  final bool disabled;

  bool get complete => !disabled && remaining <= 0;
}

/// The household's fridge and freezer hold more boxes than the merge accepts.
/// [movedBefore] boxes went in on earlier calls of the same merge.
class HouseholdMealBoxesTooLargeException implements Exception {
  const HouseholdMealBoxesTooLargeException({this.movedBefore = 0});

  final int movedBefore;

  @override
  String toString() => 'HouseholdMealBoxesTooLargeException';
}

class HouseholdShareStandingUnknownException implements Exception {
  const HouseholdShareStandingUnknownException();

  @override
  String toString() => 'HouseholdShareStandingUnknownException';
}

/// The household's pantry holds more rows than the merge accepts.
/// [movedBefore] rows went in on earlier calls of the same merge.
class HouseholdPantryTooLargeException implements Exception {
  const HouseholdPantryTooLargeException({this.movedBefore = 0});

  final int movedBefore;

  @override
  String toString() => 'HouseholdPantryTooLargeException';
}

/// Repository for the shared [Household] entity (top-level `households`
/// collection). A household is the symmetric identity that scopes diner
/// profiles and family ratings — both parents are members of the same doc.
abstract class HouseholdRepository extends Repository<Household> {
  /// All households [userId] is a member of. Since BUT-2267 a member of a
  /// group marked as household can be in that household AND their own, so
  /// read [getActiveForUser] for "the" household.
  Future<List<Household>> getForUser(String userId);

  /// The household [userId]'s menu, settings and family views use, picked by
  /// [Household.pickActive]; null when they are in none. Read-only.
  Future<Household?> getActiveForUser(String userId);

  /// [userId]'s active household as the shared list and pantry see it (del 4):
  /// whether it is shared (linked to a group, at least two members) and
  /// whether [userId]'s own pantry has been merged into it. Null when they are
  /// in none. Throws [HouseholdShareStandingUnknownException] when the device
  /// cannot tell (offline, never fetched).
  Future<HouseholdShareStanding?> shareStanding(String userId);

  /// Moves the caller's own pantry into their active household's
  /// (`mergeOwnPantryIntoHousehold`); the server picks the household. Cannot
  /// be undone. Throws [HouseholdPantryTooLargeException] when the
  /// household's pantry is full.
  Future<HouseholdPantryMergeResult> mergeOwnPantryIntoHousehold();

  /// Moves the caller's own fridge and freezer boxes into their active
  /// household's (`mergeOwnMealBoxesIntoHousehold`), same ids. Cannot be
  /// undone. Throws [HouseholdMealBoxesTooLargeException] when the
  /// household's boxes would pass the limit; the server refuses before any
  /// box moves, and the call is not repeated. One call moves at most what the
  /// server allows; [HouseholdMealBoxMergeResult.remaining] says whether to
  /// call again.
  Future<HouseholdMealBoxMergeResult> mergeOwnMealBoxesIntoHousehold();

  /// [userId]'s active household, creating a fresh single-member one if they
  /// are in none. Used to resolve the household id that scopes diner profiles.
  Future<Household> ensureForUser(String userId);

  /// Joins the household of the group `users/{ownerId}/friend_categories/
  /// {groupId}`, which must be marked as household and list the caller
  /// (BUT-2267). Runs on the server; returns the household's id. Repeating it
  /// changes nothing.
  Future<String> joinGroupHousehold({
    required String ownerId,
    required String groupId,
  });

  /// Whether [userId] is a member of household [householdId]. Used by the
  /// diner-profile / family-rating repositories to gate access.
  Future<bool> isMember(String householdId, String userId);

  /// Every stored week of [householdId] as written, keyed by week
  /// (`YYYY-Www`), for the Art. 15 export. Only a member may read them; for
  /// anyone else the list is empty. Read in pages, never capped.
  Future<List<({String weekKey, Map<String, dynamic> data})>> exportWeeks(
    String householdId,
  );

  /// The rows of [householdId]'s shared list (`lists/main/
  /// household_list_items`) as written, for the Art. 15 export: at most
  /// [maxDocuments], in id order, read in pages. Only a member may read them;
  /// for anyone else the list is empty.
  Future<List<({String id, Map<String, dynamic> data})>> exportListItems(
    String householdId, {
    required int maxDocuments,
  });

  /// The rows of [householdId]'s pantry (`household_pantry`), as
  /// [exportListItems] reads the list.
  Future<List<({String id, Map<String, dynamic> data})>> exportPantry(
    String householdId, {
    required int maxDocuments,
  });

  /// [householdId]'s fridge and freezer boxes (`household_meal_boxes`), as
  /// [exportListItems] reads the list.
  Future<List<({String id, Map<String, dynamic> data})>> exportMealBoxes(
    String householdId, {
    required int maxDocuments,
  });

  /// [householdId]'s dish wishes (`dish_wishes`), as [exportListItems] reads
  /// the list.
  Future<List<({String id, Map<String, dynamic> data})>> exportDishWishes(
    String householdId, {
    required int maxDocuments,
  });

  /// The caller's own trip in [householdId] (`household_away/{uid}`) as
  /// written, for the Art. 15 export, or null when there is none. Only a
  /// member may read it; for anyone else the answer is null.
  Future<Map<String, dynamic>?> exportOwnAway(String householdId);

  /// Saves the household's nutrition food choice for one ingredient [key]
  /// (`NutritionKey.storageKey`), or clears it when [foodId] is null
  /// (BUT-643). Allowed for an admin or edit member.
  Future<void> setNutritionFoodChoice({
    required String householdId,
    required String key,
    required int? foodId,
  });

  /// Saves what the household's menu does when someone does not eat the same
  /// (BUT-2488 del 5). Allowed for every member the caller holds to be an
  /// adult; `firestore.rules` decides who is.
  Future<void> setMealFit(String householdId, MealFit mealFit);

  /// Saves the household's own amount for [key] (an ingredient key, or
  /// `NutritionAmountChoice.recipeKey` for one recipe), or clears it when
  /// [choice] is null. Allowed for an admin or edit member.
  Future<void> setNutritionAmountChoice({
    required String householdId,
    required String key,
    required NutritionAmountChoice? choice,
  });
}
