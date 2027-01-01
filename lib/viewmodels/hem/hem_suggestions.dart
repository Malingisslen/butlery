part of 'hem_viewmodel.dart';

extension _HemSuggestions on HemViewModel {
  /// The recipe moved or struck from tonight, while nothing took its place.
  String? get _leftTonight {
    final left = dinnerMover.freedRecipeId;
    final plan = _plan;
    if (left == null || plan == null) return null;
    return hemHeroEntry(plan, clock.now())?.isTonight == true ? null : left;
  }

  /// The household-safe pool ([hemSuggestionPool]). Row 3 suggests from it
  /// when the week has no dinner to show; a planned dish is swapped from it.
  /// The library often lands after the week is read, so [resolveRecipe]
  /// calls this on every change of the library; it only works again when
  /// the library's size has changed.
  Future<void> _suggest() async {
    final library = _library;
    final prefsOf = _householdPrefs;
    final hero = _hero;
    final wantsPool =
        hero == null ||
        (!hero.isSuggestion && (_replaceDish != null || _leftTonight != null));
    if (_status != HemPlanStatus.ready ||
        !wantsPool ||
        library == null ||
        prefsOf == null ||
        _suggesting) {
      return;
    }
    final recipes = hemLibraryFor(_plan, library());
    if (recipes.isEmpty || recipes.length == _suggestionLibrarySize) return;
    final generation = _generation;
    _suggesting = true;
    final UserAllergenPreferences? prefs;
    try {
      prefs = await prefsOf();
    } finally {
      _suggesting = false;
    }
    if (isDisposed ||
        generation != _generation ||
        _hero?.isSuggestion == true) {
      return;
    }
    _suggestionLibrarySize = recipes.length;
    // No answer about the household is not a safe answer: nothing to
    // suggest or swap to.
    if (prefs == null) {
      if (_suggestionPool.isEmpty) return;
      _suggestions = HemSuggestions(const []);
      notifyListeners();
      return;
    }
    _suggestions = HemSuggestions(hemSafeRecipes(recipes, prefs));
    if (_hero == null) {
      await _showSuggestion();
    } else {
      notifyListeners();
      if (_leftTonight != null) await _showSuggestion();
    }
  }

  /// "Byt förslag": the next safe recipe in the pool, or down the expiry
  /// ranking when there is one.
  Future<void> _nextSuggestion() async {
    if (_hero?.isSuggestion != true) return;
    _suggestionSkip++;
    await _showSuggestion();
  }

  Future<void> _showSuggestion() async {
    final suggestions = _suggestions;
    final left = _leftTonight;
    final tonight = DayOfWeek.fromDateTime(clock.now());
    final pool = [
      for (final r in suggestions.without(left))
        if (PartyNeedsVerdict.allows(_plan, r, tonight, MealSlot.middag)) r,
    ];
    if (pool.isEmpty) return;
    final generation = _generation;
    // Started before the ranking so both share one pantry read.
    final pantry = _dish.pantryItems();
    final ranked = await _expiryRanking.rankedFor(pool);
    final (:recipe, :forTonight) = hemPickSuggestion(
      ranked ?? pool,
      ranked != null
          ? _suggestionSkip
          : hemDayNumber(clock.now()) + _suggestionSkip,
      without: left,
    );
    final allInPantry = RecipePantryCheck.allAtHome(recipe, await pantry);
    if (isDisposed ||
        generation != _generation ||
        !identical(suggestions, _suggestions)) {
      return;
    }
    final current = _hero;
    if (current != null && !current.isSuggestion && !forTonight) return;
    _hero = HemHero.suggestion(
      recipe: recipe,
      allInPantry: allInPantry,
      forTonight: forTonight,
    );
    notifyListeners();
  }

  List<Recipe> _dishCandidates(WeeklyMenuPlanEntry entry) => hemSwapCandidates(
    _cooks.poolFor(_suggestionPool, entry.cookId),
    fits: (r) =>
        _wish.fits(r, entry.meal) &&
        PartyNeedsVerdict.allows(_plan, r, entry.day, entry.meal),
    currentRecipeId: entry.recipeId,
    inWeek: _weekRecipeIds,
  );

  Future<HemSwapStatus> _writeDish(HemDishSwap swap) => _writing(
    () async => await _replaceDish?.call(swap) ?? HemDishWrite.changed,
  );
}
