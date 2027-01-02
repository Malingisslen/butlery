part of 'weekly_menu_plan_viewmodel.dart';

extension _WeekReads on WeeklyMenuPlanViewModel {
  /// [known] answers in place of the service where the week may be held
  /// already; never on "Min resa".
  Future<void> _fetchWeek(
    DateTime weekStart, {
    Future<WeeklyMenuPlanRead> Function(DateTime week)? known,
  }) async {
    _requestedWeekStart = weekStart;
    final own = _tripView.holdsFor(weekStart);
    // First, so a household week's read is answered by its listener.
    if (own) {
      _conflicts.showOwnWeek();
    } else {
      _conflicts.showWeek(weekStart);
    }
    // Someone's allergens may have changed since the scope was last read.
    _allergenMarks?.invalidate();
    // P5-U24: the first read of a week in this session also brings back the
    // tray this device kept. Not awaited: the week never waits for it.
    if (!_trayRestoreStarted) {
      _trayRestoreStarted = true;
      unawaited(restoreOverflowTray());
    }
    await _runWeekRead(() async {
      final WeeklyMenuPlanRead read;
      bool superseded() =>
          isDisposed ||
          weekStart != _requestedWeekStart ||
          own != _tripView.onTrip;
      try {
        read = own
            ? await _service.readOwnWeek(weekStart)
            : await (known ?? _service.readWeek)(weekStart);
      } catch (e) {
        // A superseded read that throws must not put its error over the
        // week the user moved on to.
        if (superseded()) {
          AppLogger.warning('Stale week read failed: $e');
          return;
        }
        rethrow;
      }
      // BUT-2275: a read of a week the user has already left must not land,
      // nor one of the tab the user has left.
      if (superseded()) return;
      if (read.readFailed) {
        // BUT-1939. `getWeek` spells a failed read as an EMPTY plan, which is
        // indistinguishable from a week with nothing saved.
        _plan = null;
        _readFailed = true;
        // The selection belongs to the week that just failed to load, so it
        // must not survive into the next one.
        _selectionMode = false;
        _selectedEntryIds.clear();
        _reportWeekError(weeklyPlanReadFailedMessage);
        return;
      }
      _readFailed = false;
      final fetched = read.plan;
      _plan = fetched;
      _refreshHouseholdChoices(fetched);
      _recentlyPlacedEntryIds = const {};
      _dishWishes = _noDishWishes;
      _recentlyPlacedLunchboxDays = const {};
      _placementOrder = const [];
      // A week (re)load is a fresh context — drop any in-progress
      // selection so it can't apply to entries from a different week.
      _selectionMode = false;
      _selectedEntryIds.clear();
      notifyListeners();
    });
  }
}
