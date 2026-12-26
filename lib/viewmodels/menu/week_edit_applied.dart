// What the "Vad vill du ändra?" field wrote (V-53), for its snackbar and
// its Ångra, and where the "utan X" swaps are. Never persisted or logged.

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/week_edit_preview_types.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';

/// A change the field wrote, for its snackbar and Ångra.
sealed class WeekEditApplied {
  const WeekEditApplied();

  /// The dish as it was, for `undoOrOffer`/`offerPutBack`; null for a count.
  WeeklyMenuPlanEntry? get old;

  /// Set when the dish was an evening of leftovers: Ångra is then the week as
  /// it stood, and [old] is no entry that could be put back.
  WeekRewind? get rewind => null;

  /// Whether [plan] still holds what this change left, so Ångra cannot write
  /// over someone else's later change.
  bool leftAsIs(WeeklyMenuPlan plan);
}

/// "Tisdag: Laxpasta i stället för Lasagne".
final class SwapApplied extends WeekEditApplied {
  const SwapApplied({required this.old, required this.to, this.rewind});

  @override
  final WeeklyMenuPlanEntry old;
  final Recipe to;

  @override
  final WeekRewind? rewind;

  @override
  bool leftAsIs(WeeklyMenuPlan plan) =>
      rewind?.armedOn(plan) ??
      plan.entries.any((e) => e.id == old.id && e.recipeId == to.id);
}

/// "Fredag: Tacos togs bort".
final class RemoveApplied extends WeekEditApplied {
  const RemoveApplied({required this.old, required this.boxes, this.rewind});

  @override
  final WeeklyMenuPlanEntry old;

  /// The leftovers boxes made from the dish, put back with it on Ångra.
  final Map<BoxSlot, Lunchbox> boxes;

  @override
  final WeekRewind? rewind;

  @override
  bool leftAsIs(WeeklyMenuPlan plan) =>
      rewind?.armedOn(plan) ??
      plan.entryAt(old.day, old.slot) == null &&
          !plan.entries.any((e) => e.id == old.id);
}

/// "Lördag middag: 6 äter". [before] null: it followed the ticked members.
final class CountApplied extends WeekEditApplied {
  const CountApplied({
    required this.day,
    required this.slot,
    required this.before,
    required this.after,
  });

  final DayOfWeek day;
  final MealSlot slot;
  final int? before;
  final int after;

  @override
  WeeklyMenuPlanEntry? get old => null;

  @override
  bool leftAsIs(WeeklyMenuPlan plan) => plan.eaterCountFor(day, slot) == after;
}

/// Where the "utan X" swaps are: the list as it stood when they started, and
/// the 1-based [position] of the dish on the card among [total].
class WeekEditAvoidQueue {
  const WeekEditAvoidQueue({
    required this.list,
    required this.position,
    required this.total,
  });

  final AvoidPreview list;
  final int position;
  final int total;
}
