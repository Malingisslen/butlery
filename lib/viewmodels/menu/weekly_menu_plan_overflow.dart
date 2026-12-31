part of 'weekly_menu_plan_viewmodel.dart';

extension _PlaceOverflow on WeeklyMenuPlanViewModel {
  Future<void> _assignFromOverflow({
    required Recipe recipe,
    required DayOfWeek day,
    required MealSlot slot,
  }) async {
    // BUT-1986: prune at publish, and put the chip back if the save is
    // refused. Waiting for the ack left the chip on screen through an offline
    // outage, so the same recipe could be dropped into a second slot. The tray
    // is the recipe's only remaining home — `_fetchWeek` does not repopulate
    // it — so the restore is what keeps a refused save from losing it.
    final before = _overflow;
    final lineage = _tray.lineage;
    final targetWeek = currentWeekStart;
    final index = before.indexWhere((r) => r.id == recipe.id);
    final pruned = before.where((r) => r.id != recipe.id).toList();
    if (pruned.length != before.length) {
      _overflow = pruned;
      notifyListeners();
    }
    final saved = await assignRecipe(day: day, slot: slot, recipe: recipe);
    if (isDisposed || saved) return;
    // BUT-2125: restore into whatever tray is resident NOW, not only the one
    // this drop pruned. The old identity test lost the recipe outright when a
    // SECOND drop pruned its own chip first: the tray was then that drop's
    // list, the test failed, and the recipe was in neither the tray nor the
    // week. The conditions below all have to hold before it goes back:
    //   - the chip was in the tray to begin with,
    //   - the resident tray is the one the chip came from (BUT-2131): a
    //     placement, a cleared week or a new generation retired it on purpose,
    //   - the user is still on the week this drop targeted,
    //   - the recipe is not already in the tray (a duplicate chip), and
    //   - no entry on the resident week carries it, which is what a later
    //     re-distribution that actually placed it would leave behind.
    if (index < 0) return;
    if (!identical(_tray.lineage, lineage)) return;
    if (currentWeekStart != targetWeek) return;
    if (_overflow.any((r) => r.id == recipe.id)) return;
    final placed = _plan?.entries.any((e) => e.recipeId == recipe.id) ?? false;
    if (placed) return;
    final restored = List<Recipe>.of(_overflow);
    restored.insert(index.clamp(0, restored.length), recipe);
    _overflow = restored;
    notifyListeners();
  }

  Future<int?> _placeOverflowInNextWeek({
    String? recipeId,
    DateTime? now,
  }) async {
    final reason = _tray.reason;
    if (_tripView.onTrip ||
        _overflow.isEmpty ||
        reason == null ||
        !reason.nextWeekOffered) {
      return null;
    }
    if (recipeId != null && !_overflow.any((r) => r.id == recipeId)) {
      return null;
    }
    if (!WeeklyMenuPlanViewModel._nextWeekNotPassed(
      reason,
      now ?? clock.now(),
    )) {
      return null;
    }
    if (_applyInFlight) return null;
    _applyInFlight = true;
    final target = reason.nextWeekStart;
    final before = _tray;
    final toPlace = [
      for (final recipe in before.recipes)
        if (recipeId == null || recipe.id == recipeId) recipe,
    ];
    int? moved;
    _OverflowTray? oneDishPrev;
    var oneDishRevision = -1;
    void rollBack() {
      if (oneDishPrev == null) return _setTray(before);
      if (_trayRevision == oneDishRevision) return _setTray(oneDishPrev!);
      final index = before.recipes.indexWhere((r) => r.id == recipeId);
      _putBackTrayDish(before.recipes[index], index, before.lineage);
    }

    final ok = await _executeWrite(
      () async {
        final dislikesByMember = await _readDislikesOrNone();
        final read = await _service.readWeek(target);
        if (isDisposed) return;
        if (read.readFailed) throw StateError(weeklyPlanReadFailedMessage);
        final allowedAt = await _allowedAtFor(read.plan, target);
        if (isDisposed) return;
        final generated = <String, List<Recipe>>{};
        for (final recipe in toPlace) {
          final mealType = before.mealTypes[recipe.id] ?? recipe.mealType;
          (generated[mealType] ??= []).add(recipe);
        }
        final result = _service.distributeFromGeneratedMenu(
          generated: generated,
          weekStart: target,
          existing: read.plan,
          now: now,
          dislikes: _dislikesFor(read.plan, dislikesByMember),
          allowedAt: allowedAt,
        );
        if (isDisposed) return;
        final rest = result.overflow;
        moved = toPlace.length - rest.length;
        if (recipeId != null) {
          if (moved == 0) return;
          oneDishPrev = _tray;
          _setTray(
            _tray.withRecipes([
              for (final recipe in _tray.recipes)
                if (recipe.id != recipeId) recipe,
            ]),
          );
          oneDishRevision = _trayRevision;
        } else {
          _setTray(
            _OverflowTray(
              recipes: List.unmodifiable(rest),
              mealTypes: before.mealTypes,
              reason: WeeklyMenuOverflowReason(
                weekStart: target,
                nextWeekOffered: false,
                allergenBlocked:
                    result.overflowReason?.allergenBlocked ?? false,
              ),
              total: before.total,
              unresolvedIds: rest.isEmpty ? const [] : before.unresolvedIds,
              lineage: before.lineage,
            ),
          );
        }
        final showsTarget = _plan?.weekStartDate == target;
        final previousPlan = _plan;
        final next = _choices.apply(result.plan, read.plan).nextRevision();
        if (showsTarget) _plan = next;
        notifyListeners();
        try {
          await _conflicts.save(next);
        } on WeekPlanConflictException catch (e) {
          if (_conflicts.merges(next, e) &&
              await _conflicts.onConflict(next, e)) {
            return;
          }
          if (!isDisposed) {
            rollBack();
            notifyListeners();
          }
          unawaited(_conflicts.onConflict(next, e));
          rethrow;
        } catch (_) {
          if (!isDisposed) {
            rollBack();
            if (showsTarget && identical(_plan, next)) {
              _plan = previousPlan;
            }
            notifyListeners();
          }
          rethrow;
        }
      },
      errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
      guarded: false,
    );
    _applyInFlight = false;
    if (!isDisposed) notifyListeners();
    return ok ? moved : null;
  }
}

/// P5-U23/U24: the overflow tray's state. Immutable, so a rollback can put
/// the whole tray back in one assignment.
/// Q5-01: a tray that "Släng resten" took away, held for its Ångra.
class OverflowTrayDiscard {
  const OverflowTrayDiscard._(this._tray, this._revision);

  final _OverflowTray _tray;

  /// The tray's revision right after the discard.
  final int _revision;

  /// How many recipes the tray showed ("3 rätter slängdes ur brickan").
  int get count => _tray.recipes.length;
}

/// What became of the dishes asked for next week in the latest suggestion.
typedef _DishWishReceipt = ({
  int placed,
  List<String> waiting,
  List<String> unsuited,
  List<String> unchecked,
});

const _DishWishReceipt _noDishWishes = (
  placed: 0,
  waiting: [],
  unsuited: [],
  unchecked: [],
);

class _OverflowTray {
  _OverflowTray({
    required this.recipes,
    this.mealTypes = const {},
    this.reason,
    this.total = 0,
    this.unresolvedIds = const [],
    Object? lineage,
    this.displacedTitle,
    this.placing = false,
  }) : lineage = lineage ?? Object();

  /// "Jag placerar själv" (Malin 2026-12-07): the tray holds a suggestion
  /// the user places by hand, so the calendar lights the places it fits.
  /// Not kept on the device.
  final bool placing;

  /// Brickan C: the week dish the latest "Ersätt" put in the tray, for the
  /// tray's "… fick lämna veckan". Any other change to the tray drops it.
  final String? displacedTitle;

  /// A fresh empty tray. Each call starts a new [lineage], so an emptying
  /// that retires the tray is never mistaken for a drop that pruned it.
  static _OverflowTray get empty => _OverflowTray(recipes: const []);

  /// BUT-2131: shared by every tray derived from one generation, placement
  /// or restore, and by nothing else. A drop's refusal puts its chip back
  /// only while the resident tray carries the lineage the chip came from.
  final Object lineage;

  /// P5-U24: kept ids the recipe list could not answer for yet. Hidden from
  /// the tray, never dropped as "deleted" (see restoreOverflowTray).
  final List<String> unresolvedIds;

  final List<Recipe> recipes;
  final Map<String, String> mealTypes;
  final WeeklyMenuOverflowReason? reason;
  final int total;

  /// Emptying the visible tray empties it for good: pending ids go too.
  _OverflowTray withRecipes(List<Recipe> next) => _OverflowTray(
    recipes: List.unmodifiable(next),
    mealTypes: mealTypes,
    reason: reason,
    total: total,
    unresolvedIds: next.isEmpty ? const [] : unresolvedIds,
    lineage: lineage,
    placing: placing,
  );

  /// Dishes put back that had no free meal; [waiting] are ids whose recipe
  /// this device cannot read yet.
  _OverflowTray withAdded(List<Recipe> added, List<String> waiting) =>
      _OverflowTray(
        recipes: List.unmodifiable([...recipes, ...added]),
        mealTypes: mealTypes,
        reason: reason,
        total: total + added.length,
        unresolvedIds: List.unmodifiable([...unresolvedIds, ...waiting]),
        lineage: lineage,
      );
}
