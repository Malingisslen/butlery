import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/week_review/week_review_store.dart';

/// "Ta med nästa vecka" on the dinners of "Hur gick veckan" that were not
/// cooked (BUT-2541).
class WeekReviewNextWeekTaker {
  const WeekReviewNextWeekTaker(this._service, this._store);

  final NextWeekService Function()? _service;
  final WeekReviewStore _store;

  bool canTake(WeeklyMenuPlan week, WeeklyMenuPlanEntry entry) =>
      _service?.call().canMarkEntry(week, entry) ?? false;

  /// Asks for [entries] next week. Called once the week is settled, so what
  /// it did joins that settling's Ångra record.
  Future<List<NextWeekMark>> take(
    String uid,
    WeeklyMenuPlan week,
    List<WeeklyMenuPlanEntry> entries,
  ) async {
    final service = _service?.call();
    if (service == null || entries.isEmpty) return const [];
    final marks = <NextWeekMark>[];
    final made = <WeekReviewNextWeek>[];
    for (final entry in entries) {
      final mark = await service.markEntry(week, entry);
      marks.add(mark);
      if (!mark.created) continue;
      made.add((
        entryId: entry.id,
        householdId: mark.householdId,
        previousAt: mark.previousAt,
      ));
    }
    if (made.isEmpty) return marks;
    final undo = await _store.readUndo(uid);
    if (undo != null) await _store.writeUndo(uid, undo.withNextWeek(made));
    return marks;
  }

  /// Ångra for [made], named by the entries of [week]. One that cannot be
  /// taken back is logged; the groceries are back either way.
  Future<void> undo(
    String uid,
    WeeklyMenuPlan week,
    List<WeekReviewNextWeek> made,
  ) async {
    final service = _service?.call();
    if (service == null) return;
    for (final one in made) {
      for (final entry in week.entries) {
        if (entry.id != one.entryId) continue;
        final result = await service.undo(
          NextWeekMark(
            outcome: NextWeekMarkOutcome.marked,
            recipeId: entry.recipeId,
            title: entry.recipeTitle,
            ownerId: entry.recipeOwnerId ?? uid,
            householdId: one.householdId,
            previousAt: one.previousAt,
          ),
        );
        if (result != NextWeekUndo.undone) {
          AppLogger.warning('Week review: next week not undone ($result)');
        }
      }
    }
  }
}
