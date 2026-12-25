// "Vad vill du ändra?" (V-53): the week writes the field needs that the
// calendar did not have yet. A part of the week-menu view model because the
// write goes through the same publish-then-save path, conflict handling and
// rollback as every other edit of the week on screen.
part of 'weekly_menu_plan_viewmodel.dart';

extension WeekEditWrites on WeeklyMenuPlanViewModel {
  /// "Vi blir 6 på lördag": [count] people eat [day]'s [slot]; null removes
  /// the stored count so it follows the ticked members again. Who is ticked
  /// and who is away stay as they are, so the allergen check is unchanged
  /// (a count larger than the ticked members checks the whole household,
  /// meny-inkop 3b).
  ///
  /// True only when the count changed and was published. A count outside
  /// 1..20, övrigt, an unread week and an unchanged count save nothing.
  Future<bool> setEaterCount(DayOfWeek day, MealSlot slot, int? count) async {
    if (_readFailed || slot.isMulti) return false;
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    if (current == null) return false;
    if (count != null && !isValidEaterCount(count)) return false;
    if (current.eaterCountFor(day, slot) == count) return false;
    var published = false;
    final ok = await _executeWrite(
      () async {
        final updated = current.copyWith(
          eaterCounts: withSlotCount(current.eaterCounts, day, slot, count),
        );
        if (isDisposed) return;
        published = true;
        await _publishThenSave(updated, current);
      },
      errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
      guarded: false,
    );
    return ok && published;
  }

  /// The allergens each meal of the week on screen avoids, as the calendar
  /// marks already hold them in memory; null while they are being read or
  /// when nothing wires them. Reading this never starts a read.
  MealAllergenScope? get allergenScopeNow {
    final plan = _plan;
    if (plan == null) return null;
    return _allergenMarks?.scopeFor(plan);
  }
}
