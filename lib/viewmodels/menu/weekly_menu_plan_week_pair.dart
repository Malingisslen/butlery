// BUT-2548: two weeks one wish filled go to the shopping list together. A
// part of the week-menu view model because the pair ends with what happens
// to the week on screen: its send, its clearing and their Ångra.
part of 'weekly_menu_plan_viewmodel.dart';

extension FilledWeekPairs on WeeklyMenuPlanViewModel {
  /// Keeps the two weeks [outcome] leaves planned, until they are sent.
  void rememberFilledWeeks(TwoWeekOutcome outcome) {
    final pairs = _weekPairs;
    final first = outcome.pair?.first;
    final placed = outcome.placements.firstOrNull;
    if (pairs == null || !outcome.bothPlanned) return;
    if (first == null || placed == null) return;
    final householdId = placed.published.householdId;
    unawaited(pairs.write((first: first, householdId: householdId)));
    final unsaved = outcome.unsaved;
    if (unsaved == null) return;
    final write = pairs.writes;
    unawaited(() async {
      try {
        if (await unsaved == WeekPassEnd.placed) return;
      } catch (_) {
        // Refused all the same; the flow that made the save reports it.
      }
      if (pairs.writes == write) pairs.forget(first, householdId: householdId);
    }());
  }

  /// Remembers the tray of the week on screen. The answer adds its dishes to
  /// the tray there is by then, but not one the week on screen has taken.
  void Function() keepTray() {
    final before = _tray;
    return () {
      if (isDisposed || identical(before, _tray)) return;
      final here = {
        for (final r in _tray.recipes) r.id,
        ..._tray.unresolvedIds,
        for (final e in _plan?.entries ?? const <WeeklyMenuPlanEntry>[])
          e.recipeId,
      };
      final recipes = [
        for (final r in before.recipes)
          if (!here.contains(r.id)) r,
      ];
      if (recipes.isEmpty) return;
      _setTray(
        _OverflowTray(
          recipes: List.unmodifiable([...recipes, ..._tray.recipes]),
          mealTypes: {...before.mealTypes, ..._tray.mealTypes},
          reason: _tray.reason ?? before.reason,
          total: _tray.total + recipes.length,
          unresolvedIds: _tray.unresolvedIds,
        ),
      );
      notifyListeners();
    };
  }

  /// The week filled together with the one on screen, for the line that leads
  /// there; null when there is none. Costs no read: before the send this
  /// device knows the pair, after it the rows on the list do.
  DateTime? get pairedWeek {
    final plan = _plan;
    if (plan == null || plan.entries.isEmpty || _tripView.onTrip) return null;
    return _weekPairs?.weekBeside(
          currentWeekStart,
          householdId: plan.householdId,
        ) ??
        _shoppingListGenerator.weekSentWith(currentWeekStart);
  }

  /// Ångra for the suggestion that filled [week]. Returns the pair it ended,
  /// for [keepWeekPair].
  FilledWeekPair? forgetWeekPair(WeeklyMenuPlan week) =>
      _weekPairs?.forget(week.weekStartDate, householdId: week.householdId);

  /// Neither week could be put back, so both are as filled as before Ångra.
  void keepWeekPair(FilledWeekPair? pair) {
    if (pair == null) return;
    _putPairBack(pair);
    if (!isDisposed) notifyListeners();
  }

  /// "Behåll min". An emptied week ends the pair here, since with another week
  /// on screen the save publishes nothing that would.
  Future<bool> _keepMine(WeekConflict conflict) async {
    final endedPair = _endPairIfEmptied(conflict.local);
    var kept = false;
    try {
      return kept = await _conflicts.keepMine(conflict);
    } finally {
      if (!kept) _putPairBack(endedPair);
    }
  }

  /// The week that goes to the list with the one on screen, none once the
  /// two have been sent: the list's rows name them from then on.
  List<DateTime> get _weeksToSendToo => _tripView.onTrip
      ? const []
      : [
          ?_weekPairs?.weekBeside(
            currentWeekStart,
            householdId: _plan?.householdId,
          ),
        ];

  /// Ends the pair when [published] leaves its week without a dish: filled
  /// again by hand it is no longer half of the wish. Returns the pair, for
  /// [_putPairBack] when the save is refused or taken back.
  FilledWeekPair? _endPairIfEmptied(WeeklyMenuPlan published) =>
      published.entries.isNotEmpty
      ? null
      : _weekPairs?.forget(
          published.weekStartDate,
          householdId: published.householdId,
        );

  /// A pair filled since is newer and stays.
  void _putPairBack(FilledWeekPair? pair) {
    if (pair == null || _weekPairs?.read() != null) return;
    unawaited(_weekPairs?.write(pair));
  }

  /// The pair is sent, so the list's rows take over. A list made from a live
  /// menu, or on "Min resa", is of neither week, and rows on another list the
  /// user picked name no week, so there the pair stays.
  void _pairSent(MenuShoppingSource source, MenuShoppingMergeReceipt receipt) {
    if (receipt.onChosenList) return;
    if (source.ownWeek || source.origin != ShoppingRowOrigin.plan) return;
    for (final week in source.sent?.mondays ?? [source.week]) {
      final pair = _weekPairs?.forget(
        week,
        householdId: _plan?.householdId,
      );
      if (pair != null) _sentPair = (receipt: receipt, pair: pair);
    }
  }

  /// Ångra for the send: the weeks are as unsent as before it, so the next
  /// one is for both again.
  void _pairBackAfterSend(MenuShoppingMergeReceipt receipt) {
    final sent = _sentPair;
    if (sent == null || !identical(sent.receipt, receipt)) return;
    _sentPair = null;
    _putPairBack(sent.pair);
  }
}
