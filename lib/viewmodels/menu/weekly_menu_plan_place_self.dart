// "Jag placerar själv" (Malin 2026-12-07): a suggestion that is not in the
// week goes into the overflow tray, and the calendar lights the free places
// its dishes fit. A part of the week-menu view model because it builds the
// tray's private, immutable state the same way the rest of the tray code does.
part of 'weekly_menu_plan_viewmodel.dart';

extension PlaceSelfTray on WeeklyMenuPlanViewModel {
  /// Whether the tray holds a suggestion the user is placing by hand.
  bool get isPlacingSelf => _tray.placing && _overflow.isNotEmpty;

  /// Puts [menu]'s dishes in the tray to be placed by hand, in place of the
  /// tray there was. With the per-meal allergy choice off a tray dish can be
  /// dragged into any place without a confirmation, so each dish goes through the household's allergen-safe
  /// pool first, the bar a restored tray meets (BUT-2345). A dish the pool
  /// does not hold is left out and counted on [trayDroppedAsUnsafe].
  ///
  /// Returns how many dishes went into the tray. Null when the pool could
  /// not be read; the tray is then left as it was, as it is when no dish
  /// passes (0).
  Future<int?> trayForPlacingSelf(Map<String, List<Recipe>> menu) async {
    final byId = <String, Recipe>{};
    final mealTypes = <String, String>{};
    for (final section in menu.entries) {
      for (final recipe in section.value) {
        // The tray holds a dish once; its first meal decides where it fits.
        if (byId.containsKey(recipe.id)) continue;
        byId[recipe.id] = recipe;
        mealTypes[recipe.id] = section.key;
      }
    }
    if (byId.isEmpty) return 0;
    final sorted = await _sortAgainstSafePool(
      byId.keys.toList(),
      recipeFor: (id) => byId[id],
    );
    if (isDisposed || sorted.pending.isNotEmpty) return null;
    if (sorted.unsafe.isNotEmpty) _trayDropped.add(sorted.unsafe.length);
    if (sorted.safe.isEmpty) return 0;
    _setTray(
      _OverflowTray(
        recipes: List.unmodifiable(sorted.safe),
        mealTypes: {for (final r in sorted.safe) r.id: mealTypes[r.id]!},
        total: sorted.safe.length,
        placing: true,
      ),
    );
    notifyListeners();
    return sorted.safe.length;
  }

  /// Whether the free place [day]/[slot] of the week on screen is lit while
  /// placing by hand: a tray dish belongs to that meal and the day has not
  /// passed.
  bool isPlaceSelfTarget(DayOfWeek day, MealSlot slot) {
    final plan = _plan;
    if (!isPlacingSelf || plan == null) return false;
    if (plan.entriesAt(day, slot).isNotEmpty || plan.hasBoxAt(day, slot)) {
      return false;
    }
    final now = clock.now();
    final start = plan.weekStartDate;
    final date = DateTime(start.year, start.month, start.day + day.index);
    if (date.isBefore(DateTime(now.year, now.month, now.day))) return false;
    return _overflow.any((r) => overflowSlotOf(r) == slot);
  }

  /// The tray dishes that belong to [slot], in tray order.
  List<Recipe> trayDishesFor(MealSlot slot) => [
    for (final recipe in _overflow)
      if (overflowSlotOf(recipe) == slot) recipe,
  ];
}
