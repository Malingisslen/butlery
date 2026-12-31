part of 'weekly_menu_plan_viewmodel.dart';

extension _WeekWrites on WeeklyMenuPlanViewModel {
  Future<bool> _writeWeek(
    WeeklyMenuPlan Function(WeeklyMenuPlan plan) edit, {
    required String errorPrefix,
    void Function()? onPublished,
  }) async {
    if (_readFailed) return false;
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    if (current == null) return false;
    final updated = edit(current);
    if (identical(updated, current)) return false;
    return _executeWrite(() async {
      if (isDisposed) return;
      await _publishThenSave(updated, current, onPublished: onPublished);
    }, errorPrefix: errorPrefix);
  }

  /// BUT-1975: `executeAsyncVoid` minus the loading flag, for WRITES.
  ///
  /// Reads own `isLoading`; writes must not, or an unacked write leaves the
  /// calendar showing a spinner over a plan it already has. Error handling is
  /// otherwise identical, so a refusal still reaches the user as its Swedish
  /// prefix.
  ///
  /// [guarded] takes [_publishInFlight] here, and the operation releases it
  /// itself once published.
  Future<bool> _executeWrite(
    Future<void> Function() operation, {
    required String errorPrefix,
    bool guarded = true,
  }) async {
    if (isDisposed) return false;
    if (guarded) {
      if (_publishInFlight) return false;
      _publishInFlight = true;
    }
    clearError();
    try {
      await operation();
      return true;
    } on WeekPlanConflictException {
      // BUT-2215: reported on [weekConflicts], never as this error (D-04).
      return false;
    } catch (e) {
      AppLogger.error(errorPrefix, e);
      _reportWeekError(errorPrefix);
      return false;
    } finally {
      if (guarded) _publishInFlight = false;
    }
  }

  /// BUT-1975/BUT-1965: put [updated] on screen now, persist after.
  ///
  /// Awaiting the save BEFORE assigning `_plan` is what made an offline edit
  /// invisible. A failure rolls the calendar back
  /// to [previous] and rethrows, so the caller's Swedish prefix still reaches
  /// the user.
  Future<void> _publishThenSave(
    WeeklyMenuPlan updated,
    WeeklyMenuPlan previous, {
    bool settleEvenings = true,
    void Function()? onPublished,
  }) async {
    // BUT-2215: the published copy is the one saved, so a second quick edit,
    // offline too, names this copy's revId as its base. BUT-2483: a new
    // dish's choices go on before it is shown, or the next save drops them.
    // BUT-2540: the evenings are settled on the chosen week, since a dish
    // cooked with a choice gives no leftovers.
    final opened = _openedIn(updated);
    final chosen = _choices.apply(updated, previous);
    final settled = settleEvenings
        ? _evenings.settle(before: previous, after: chosen, opened: opened)
        : chosen;
    final next =
        (identical(settled, chosen) ? chosen : _choices.apply(settled, chosen))
            .nextRevision();
    _plan = next;
    final endedPair = _endPairIfEmptied(next);
    notifyListeners();
    _refreshHouseholdChoices(next);
    // Released HERE, not when the save acks. A guard held across the save
    // lasts the whole outage and allows exactly one offline edit.
    _publishInFlight = false;
    onPublished?.call();
    try {
      await _conflicts.save(next, previous: previous);
    } on WeekPlanConflictException catch (e) {
      _lastLunchboxChange = null;
      if (await _conflicts.onConflict(next, e)) return;
      _putPairBack(endedPair);
      rethrow;
    } catch (_) {
      _putPairBack(endedPair);
      // Roll back only what is still on screen. The user may have navigated to
      // another week, or a later edit may have superseded this one, while the
      // refusal was in flight — restoring unconditionally would drag the
      // calendar back to a week they had left.
      if (!isDisposed && identical(_plan, next)) {
        _plan = previous;
        _lastLunchboxChange = null;
        notifyListeners();
      }
      rethrow;
    }
  }
}
