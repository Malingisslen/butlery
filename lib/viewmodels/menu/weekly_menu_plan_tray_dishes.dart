// Brickan C (Malin 2026-12-07): what one dish in the overflow tray offers.
// A part of the week-menu view model because it edits the tray's private,
// immutable state the same way the rest of the tray code does.
part of 'weekly_menu_plan_viewmodel.dart';

extension TrayDishActions on WeeklyMenuPlanViewModel {
  /// Brickan C: the meal [recipe] was suggested for, which decides the week
  /// dishes it may replace.
  MealSlot overflowSlotOf(Recipe recipe) =>
      mapMealTypeToSlot(_tray.mealTypes[recipe.id] ?? recipe.mealType);

  /// Brickan C: the week dish the latest "Ersätt" put in the tray, until
  /// anything else changes the tray.
  String? get overflowDisplacedTitle =>
      _overflow.isEmpty ? null : _tray.displacedTitle;

  /// Brickan C: "Släng" on one tray dish. Class 1, so the caller follows it
  /// with a 7 s Ångra ([undoDropTrayDish]). The recipe stays in Mina recept.
  TrayDishDrop? dropTrayDish(String recipeId) {
    final before = _tray;
    final index = before.recipes.indexWhere((r) => r.id == recipeId);
    if (index < 0) return null;
    _setTray(before.withRecipes([...before.recipes]..removeAt(index)));
    notifyListeners();
    return TrayDishDrop._(before, before.recipes[index], index, _trayRevision);
  }

  /// Ångra for [dropTrayDish]: the tray exactly as it was when nothing has
  /// changed it since, otherwise the dish back in its place in the same
  /// tray. Returns whether it came back.
  bool undoDropTrayDish(TrayDishDrop dropped) {
    if (isDisposed) return false;
    if (_trayRevision == dropped._revision) {
      _setTray(dropped._before);
      _watchPendingTray();
    } else if (!_putBackTrayDish(
      dropped.recipe,
      dropped._index,
      dropped._before.lineage,
    )) {
      return false;
    }
    notifyListeners();
    return true;
  }

  /// Brickan C: "Ersätt en rätt i veckan". [recipe] leaves the tray and
  /// takes [entry]'s place, in one save, and [entry]'s dish goes to the
  /// tray so nothing is lost. It goes there only when it passes the
  /// household's allergen-safe pool, because a tray chip can be dragged into
  /// any place without a confirmation (BUT-2345 keeps the restored tray to
  /// the same bar). The caller runs the manual-add allergen confirmation for
  /// [recipe] first. Null when nothing changed or the save was refused, which
  /// puts the tray back.
  Future<TrayReplacement?> replaceWithTrayDish({
    required WeeklyMenuPlanEntry entry,
    required Recipe recipe,
  }) async {
    if (entry.recipeId == recipe.id) return null;
    if (!_overflow.any((r) => r.id == recipe.id)) return null;
    if (!(_plan?.entries.any((e) => e.id == entry.id) ?? false)) return null;
    final sorted = _overflow.any((r) => r.id == entry.recipeId)
        ? const _PoolSort()
        : await _sortAgainstSafePool([entry.recipeId]);
    if (isDisposed) return null;
    final displaced = sorted.safe.isEmpty ? null : sorted.safe.single;
    final before = _tray;
    final index = before.recipes.indexWhere((r) => r.id == recipe.id);
    if (index < 0) return null;
    final next = [...before.recipes]..removeAt(index);
    if (displaced != null) next.add(displaced);
    _setTray(
      _OverflowTray(
        recipes: List.unmodifiable(next),
        mealTypes: {
          ...before.mealTypes,
          if (displaced != null) displaced.id: entry.slot.name,
        },
        reason: before.reason,
        total: before.total,
        unresolvedIds: next.isEmpty ? const [] : before.unresolvedIds,
        lineage: before.lineage,
        displacedTitle: displaced == null ? null : entryTitle(entry),
        placing: before.placing,
      ),
    );
    final revision = _trayRevision;
    notifyListeners();
    final replaced = await _replaceWithoutSwapMark(
      entryId: entry.id,
      recipeId: recipe.id,
      recipeTitle: recipe.title,
    );
    if (isDisposed) return null;
    if (!replaced) {
      _trayBackAfterReplace(
        before,
        revision,
        recipe,
        index,
        displaced?.id,
        entry.id,
      );
      notifyListeners();
      return null;
    }
    return TrayReplacement._(
      entry: entry,
      recipe: recipe,
      before: before,
      index: index,
      revision: revision,
      displacedToTray: displaced != null,
    );
  }

  /// Ångra for [replaceWithTrayDish]: [TrayReplacement.entry] gets its own
  /// dish back and the tray dish returns to the tray. The tray changes first
  /// and comes back if the save is refused, like every write here.
  Future<bool> undoReplaceWithTrayDish(TrayReplacement replaced) async {
    if (isDisposed) return false;
    final undoPrev = _tray;
    _trayBackAfterReplace(
      replaced._before,
      replaced._revision,
      replaced.recipe,
      replaced._index,
      replaced.displacedToTray ? replaced.entry.recipeId : null,
      replaced.entry.id,
    );
    final undoRevision = _trayRevision;
    notifyListeners();
    final entry = replaced.entry;
    final ok = await _replaceWithoutSwapMark(
      entryId: entry.id,
      recipeId: entry.recipeId,
      recipeTitle: entry.recipeTitle,
      recipeImageUrl: entry.recipeImageUrl,
    );
    if (isDisposed) return false;
    if (!ok && _trayRevision == undoRevision) {
      _setTray(undoPrev);
      notifyListeners();
    }
    return ok;
  }

  /// [replaceEntryRecipe] without "Bytt från": the dish that leaves lives in
  /// the tray, so "Byt tillbaka" must not offer it too, or it could be placed
  /// twice. Any earlier "Bytt från" on the entry is cleared as well.
  Future<bool> _replaceWithoutSwapMark({
    required String entryId,
    required String recipeId,
    required String recipeTitle,
    String? recipeImageUrl,
  }) => _writeEntries((current) {
    final replaced = _service.replaceEntryRecipe(
      plan: current,
      entryId: entryId,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl:
          recipeImageUrl ??
          _recipeService.getRecipeById(recipeId)?.primaryImageUrl,
    );
    if (identical(replaced, current)) return current;
    return replaced.copyWith(
      entries: [
        for (final e in replaced.entries)
          e.id == entryId
              ? WeeklyMenuPlanEntry(
                  id: e.id,
                  day: e.day,
                  slot: e.slot,
                  recipeId: e.recipeId,
                  recipeTitle: e.recipeTitle,
                  recipeImageUrl: e.recipeImageUrl,
                )
              : e,
      ],
    );
  }, errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed);

  /// The tray as it was before a replacement when nothing has changed it
  /// since; otherwise the displaced dish out and the tray dish back in. The
  /// tray dish still sits in [entryId] while this runs (Ångra reverts the
  /// week after the tray), so that entry does not count as the week holding
  /// it.
  void _trayBackAfterReplace(
    _OverflowTray before,
    int revision,
    Recipe recipe,
    int index,
    String? displacedId,
    String entryId,
  ) {
    if (_trayRevision == revision) {
      _setTray(before);
      _watchPendingTray();
      return;
    }
    if (displacedId != null && _overflow.any((r) => r.id == displacedId)) {
      _overflow = [
        for (final r in _overflow)
          if (r.id != displacedId) r,
      ];
    }
    _putBackTrayDish(recipe, index, before.lineage, exceptEntryId: entryId);
  }

  /// Puts [recipe] back at [index] in the resident tray, only while that
  /// tray carries the [lineage] the dish came from (BUT-2131), the dish is
  /// not already there and the visible week does not hold it outside
  /// [exceptEntryId].
  bool _putBackTrayDish(
    Recipe recipe,
    int index,
    Object lineage, {
    String? exceptEntryId,
  }) {
    if (!identical(_tray.lineage, lineage)) return false;
    if (_overflow.any((r) => r.id == recipe.id)) return false;
    final inWeek =
        _plan?.entries.any(
          (e) => e.recipeId == recipe.id && e.id != exceptEntryId,
        ) ??
        false;
    if (inWeek) return false;
    _overflow = [..._overflow]
      ..insert(index.clamp(0, _overflow.length), recipe);
    return true;
  }

  void _watchPendingTray() {
    if (_tray.unresolvedIds.isEmpty) return;
    _pendingTraySub ??= _recipeService.stateStream.listen(
      (_) => unawaited(_resolvePendingTray()),
    );
  }
}

/// Brickan C: one dish "Släng" took out of the tray, held for its Ångra.
class TrayDishDrop {
  const TrayDishDrop._(this._before, this.recipe, this._index, this._revision);

  final _OverflowTray _before;
  final Recipe recipe;
  final int _index;

  /// The tray's revision right after the drop.
  final int _revision;
}

/// Brickan C: a tray dish that took [entry]'s place, held for its Ångra.
class TrayReplacement {
  const TrayReplacement._({
    required this.entry,
    required this.recipe,
    required _OverflowTray before,
    required int index,
    required int revision,
    required this.displacedToTray,
  }) : _before = before,
       _index = index,
       _revision = revision;

  /// The week's dish as it was before the replacement.
  final WeeklyMenuPlanEntry entry;

  /// The tray dish that now has [entry]'s place.
  final Recipe recipe;

  /// Whether [entry]'s dish went to the tray. It does not when it fails the
  /// household's allergen-safe pool or the recipe list does not know it.
  final bool displacedToTray;

  final _OverflowTray _before;
  final int _index;

  /// The tray's revision right after the replacement.
  final int _revision;
}
