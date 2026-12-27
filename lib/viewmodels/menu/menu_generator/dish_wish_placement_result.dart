import 'package:collection/collection.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// A placed recipe of the person's own marked "Ta med nästa vecka".
typedef PlacedMark = ({String recipeId, String title});

/// What the placement put in a suggestion, and which dishes asked for did not
/// come along. The titles name no person and no allergy.
class DishWishPlacementResult {
  const DishWishPlacementResult({
    this.householdId,
    this.placed = const [],
    this.placedMarks = const [],
    this.waitingTitles = const [],
    this.unsuitedTitles = const [],
    this.uncheckedTitles = const [],
  });

  static const DishWishPlacementResult none = DishWishPlacementResult();

  /// The household whose wishes were read; null when none were.
  final String? householdId;

  /// The wishes whose dish went into the suggestion, in placement order.
  final List<HouseholdDishWish> placed;

  /// The person's own marked recipes that went into the suggestion, those
  /// also in [placed] left out.
  final List<PlacedMark> placedMarks;

  /// Asked for, but without a place this time; they wait for a later week.
  final List<String> waitingTitles;

  /// Asked for, but not something everyone who eats can have.
  final List<String> unsuitedTitles;

  /// Asked for, but the recipe could not be checked in full for what someone
  /// who eats avoids, or could not be read.
  final List<String> uncheckedTitles;

  /// The dishes asked for that are in the suggestion, before any later edit.
  int get count => placed.length + placedMarks.length;

  Set<String> get placedRecipeIds => {
    for (final w in placed) w.recipeId,
    for (final m in placedMarks) m.recipeId,
  };

  /// [entries] with `proposedBy` and `votedInBy` (the account hearts) of the
  /// placed wish whose dish an entry holds, matched on recipe id and owner.
  List<WeeklyMenuPlanEntry> stamp(List<WeeklyMenuPlanEntry> entries) {
    if (placed.isEmpty) return entries;
    return [
      for (final entry in entries) _stamped(entry) ?? entry,
    ];
  }

  /// [plan] with the entries not in [before] stamped, when [plan] is the
  /// week of the household whose wishes were placed; otherwise [plan].
  WeeklyMenuPlan stampPlaced(WeeklyMenuPlan plan, Set<String> before) {
    if (!_isHouseholdWeek(plan)) return plan;
    return plan.copyWith(
      entries: [
        for (final entry in plan.entries)
          before.contains(entry.id) ? entry : _stamped(entry) ?? entry,
      ],
    );
  }

  /// The placed dishes among [plan]'s entries not in [before]; the wishes
  /// count only when [plan] is the week of the household they were placed
  /// for. A dish swapped out before it was placed is not counted.
  int countPlaced(WeeklyMenuPlan plan, Set<String> before) {
    final added = _added(plan, before);
    return (_isHouseholdWeek(plan)
            ? placed.where((w) => added.any((e) => _holds(e, w))).length
            : 0) +
        placedMarks
            .where((m) => added.any((e) => e.recipeId == m.recipeId))
            .length;
  }

  /// [waitingTitles] and the placed dishes still among [offered], the recipe
  /// ids the week was asked to take, that [plan] found no meal for.
  List<String> waitingAfter(
    WeeklyMenuPlan plan,
    Set<String> before,
    Set<String> offered,
  ) {
    final landed = {for (final e in _added(plan, before)) e.recipeId};
    bool missed(String id) => offered.contains(id) && !landed.contains(id);
    return List.unmodifiable([
      for (final w in placed)
        if (missed(w.recipeId)) w.recipeTitle,
      for (final m in placedMarks)
        if (missed(m.recipeId)) m.title,
      ...waitingTitles,
    ]);
  }

  bool _isHouseholdWeek(WeeklyMenuPlan plan) =>
      placed.isNotEmpty &&
      householdId != null &&
      plan.householdId == householdId;

  static List<WeeklyMenuPlanEntry> _added(
    WeeklyMenuPlan plan,
    Set<String> before,
  ) => [
    for (final entry in plan.entries)
      if (!before.contains(entry.id)) entry,
  ];

  static bool _holds(WeeklyMenuPlanEntry entry, HouseholdDishWish wish) =>
      wish.recipeId == entry.recipeId &&
      (entry.recipeOwnerId == null ||
          entry.recipeOwnerId == wish.recipeOwnerId);

  WeeklyMenuPlanEntry? _stamped(WeeklyMenuPlanEntry entry) {
    final wish = placed.firstWhereOrNull((w) => _holds(entry, w));
    if (wish == null) return null;
    return entry.copyWith(
      proposedBy: wish.proposedBy,
      votedInBy: List.unmodifiable(wish.votedInBy),
    );
  }
}
