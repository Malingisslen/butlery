part of 'meal_allergen_scope.dart';

/// The marks of a whole week, by the scope's own rules.
extension MealWeekVerdicts on MealAllergenScope {
  /// What the entries in [plan] are to those of the household who eat them:
  /// [unsafe] when someone avoids an allergen the dish contains, [unchecked]
  /// when nobody could check one of them, a swap on the dish is not read yet
  /// (BUT-2488) or [recipeFor] cannot find its recipe. Letting unknown dishes
  /// into the menu's suggestions does not make them known, so they are
  /// [unchecked] whatever that choice says, and so is every dish of a meal
  /// where somebody's allergens could not be read (BUT-2761). Unknown is never called
  /// contains (B-160, BUT-2550). What a party's guests need is asked apart
  /// ([PartyNeedsVerdict.marks]).
  ({Set<String> unsafe, Set<String> unchecked}) householdVerdicts(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final unsafe = <String>{};
    final unchecked = <String>{};
    for (final entry in plan.entries) {
      final written = recipeFor(entry.recipeId);
      final allRead = knownPrefsAt(entry.day, entry.meal) != null;
      if (written == null) {
        if (!allRead ||
            prefsAt(entry.day, entry.meal).trackedAllergens.isNotEmpty) {
          unchecked.add(entry.id);
        }
        continue;
      }
      switch (_unknownMarked._judgeEntry(plan, entry, written)) {
        case _Judged.safe:
          if (!allRead) unchecked.add(entry.id);
        case _Judged.unchecked:
          unchecked.add(entry.id);
        case _Judged.unsafe:
          unsafe.add(entry.id);
      }
    }
    return (unsafe: unsafe, unchecked: unchecked);
  }

  /// [householdVerdicts] with what each party's guests need: the worse of the
  /// two for every entry.
  ({Set<String> unsafe, Set<String> unchecked}) entryVerdicts(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final home = householdVerdicts(plan, recipeFor);
    final guests = PartyNeedsVerdict.marks(plan, recipeFor);
    final unsafe = {...home.unsafe, ...guests.unsafe};
    return (
      unsafe: unsafe,
      unchecked: {...home.unchecked, ...guests.unchecked}.difference(unsafe),
    );
  }

  /// The boxes of [plan] someone eating them cannot eat, and the boxes whose
  /// dish could not be judged, an allergen nobody could check included as in
  /// [entryVerdicts]. An unjudged box is never reported as safe.
  ({Set<BoxSlot> unsafe, Set<BoxSlot> unjudged}) lunchboxVerdicts(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final (:unsafe, unchecked: unjudged) = PartyNeedsVerdict.boxMarks(
      plan,
      recipeFor,
    );
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      final id = box.recipeIdIn(plan);
      final written = id == null ? null : recipeFor(id);
      if (written == null) {
        unjudged.add(at);
        continue;
      }
      // A box holds the dish as it was cooked, also when the recipe has been
      // rewritten since.
      final CookedDish(:recipe, :settled) = SwappedDish.asCooked(
        written,
        box.variantsIn(plan),
        alreadyCooked: true,
      );
      final mustKnow =
          !settled &&
          (household.trackedAllergens.isNotEmpty ||
              (_byLunchbox[at]?.prefs.trackedAllergens.isNotEmpty ?? false));
      if (mustKnow || !_unknownMarked.safeForBox(recipe, at)) {
        if (_unknownPasses.safeForBox(recipe, at)) {
          unjudged.add(at);
        } else {
          unsafe.add(at);
        }
      } else if (!_allReadFor(at)) {
        unjudged.add(at);
      }
    }
    return (unsafe: unsafe, unjudged: unjudged.difference(unsafe));
  }

  /// The allergens [safeForBox] judges the box at [at] by.
  Set<String> allergensForBox(BoxSlot at) {
    final takers = _byLunchbox[at];
    final named = takers?.prefs.trackedAllergens ?? const <String>{};
    if (at.slot != MealSlot.lunch) {
      return {...prefsAt(at.day, at.slot).trackedAllergens, ...named};
    }
    return takers != null && takers.alone
        ? named
        : {...household.trackedAllergens, ...named};
  }

  /// Whether everyone [safeForBox] asks about at [at] was read.
  bool _allReadFor(BoxSlot at) => at.slot == MealSlot.lunch
      ? isComplete || (_byLunchbox[at]?.alone ?? false)
      : knownPrefsAt(at.day, at.slot) != null;
}
