part of 'weekly_menu_plan_viewmodel.dart';

extension _ApplyMenu on WeeklyMenuPlanViewModel {
  Future<int?> _applyGeneratedMenu(
    Map<String, List<Recipe>> generated, {
    DateTime? now,
    ParsedMenuRequest? parsedRequest,
    bool replaceExisting = false,
    Set<DayOfWeek> lunchboxDays = const {},
    void Function(int placed, WeeklyMenuPlan? base)? onPublished,
    void Function(WeekConflict conflict)? onConflictElsewhere,
    ChoiceAdmitted? choiceAdmitted,
    Map<String, SuggestedSwap> dishSwaps = const {},
    DishWishPlacementResult? dishWishes,
  }) async {
    // A refused second tap returns null WITHOUT setting an error: on this
    // surface `LoadingStateBuilder` ranks error above data, so a message here
    // replaces the whole calendar — including the week the first tap just
    // placed. The error state's own retry does not recover it either:
    // `onErrorRetry` calls `loadWeek`, which short-circuits when the resident
    // plan already matches that week, so it never reaches `clearError`.
    // Silence is the lesser fault; making the refusal visible needs a channel
    // the view can tell apart from failure, such as a sentinel result that
    // is neither success nor null. BUT-1987.
    if (_readFailed) {
      _lastApplyLeftWeekUnchanged = true;
      return null;
    }
    if (_applyInFlight) return null;
    _applyInFlight = true;
    _lastApplyRefused = false;
    // Suggested for an own week, or kept as a draft from one, and now placed on
    // a household's.
    if (_plan?.householdId != null) {
      generated = OwnWeekLibrary.withoutInvited(generated);
    }
    // Min resa: the boxes go on the trip's days only, as the dishes do.
    lunchboxDays = fillDaysOf(lunchboxDays);
    _lastApplyLeftWeekUnchanged = true;
    _lastStockLunchCount = 0;
    _lastStockLunchReadFailed = false;
    _lastLeftovers = LeftoverOutcome.none;
    final leftoverWish = parsedRequest?.leftovers ?? LeftoverWish.none;
    final placesEvenings =
        _leftoverDinnersOn() &&
        (leftoverWish.asksForSome || await _leftoverDinnersWanted());
    // Read before anything is captured: the rollback state below must be the
    // state the distribution actually builds on.
    final dislikesByMember = await _readDislikesOrNone();
    _dislikesByMember = dislikesByMember;
    bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt;
    StockLunches stock = StockLunchFill.none;
    final swapFill = SuggestedSwapFill(
      dishSwaps,
      householdId: _plan?.householdId,
      on: _dishSwapsOn,
      portions: _plan == null ? null : _portionHousehold?.latest(_plan!),
    );
    generated = swapFill.usable(generated);
    try {
      // The guard has to be judged on the week it is applied to: a week
      // switch or a presence change during the read reads it again. The
      // fridge and freezer boxes are planned on that same week, inside the
      // loop, so nothing is awaited between the check and the write.
      WeeklyMenuPlan? judged;
      DateTime judgedWeek;
      do {
        judged = _plan;
        judgedWeek = currentWeekStart;
        // Judged with the wish's counts in, so guests it names widen the
        // allergen check before a dish is placed, not after.
        allowedAt = await _allowedAtFor(
          _withWishCounts(judged, parsedRequest),
          judgedWeek,
        );
        stock = await _stockLunchesFor(
          lunchboxDays,
          replaceExisting: replaceExisting,
          dislikesByMember: dislikesByMember,
          now: now ?? clock.now(),
        );
        await swapFill.ready(generated);
      } while (!isDisposed &&
          (!identical(_plan, judged) || currentWeekStart != judgedWeek));
    } catch (e) {
      // With the choice on the pool may hold dishes only some meals can
      // take, so placing them unguarded is not an option.
      AppLogger.warning('Meal allergen scope unreadable (${e.runtimeType})');
      _applyInFlight = false;
      notifyListeners();
      return null;
    }
    if (isDisposed) return null;
    _lastStockLunchReadFailed = stock.readFailed;
    final previousPlan = _plan;
    final previousTray = _tray;
    final previousPlacedIds = _recentlyPlacedEntryIds;
    final previousDishWishes = _dishWishes;
    final previousDishWishesWeek = _dishWishesWeek;
    final previousPlacedLunchboxDays = _recentlyPlacedLunchboxDays;
    final previousOrder = _placementOrder;
    final previousParsedRequest = _lastParsedRequest;
    int? placedCount;
    final ok = await _executeWrite(
      () async {
        final current = _withWishCounts(_plan, parsedRequest);
        // The wish again: emptying the week takes its parties, and one asked
        // for now is to stand before a dish is placed.
        final emptied = replaceExisting && current != null
            ? _withWishCounts(
                _tripView
                    .keepHiddenDays(
                      current,
                      current.withoutEntriesFromToday(now ?? clock.now()),
                    )
                    .withoutOrphanEvenings,
                parsedRequest,
              )
            : current;
        final base = emptied == null || stock.boxes.isEmpty
            ? emptied
            : emptied.copyWith(
                // A lunch chosen meanwhile wins over a planned box.
                lunchboxes: {
                  for (final e in stock.boxes.entries)
                    BoxSlots.lunch(e.key): e.value,
                  ...emptied.lunchboxes,
                },
              );
        final baseIds = base?.entries.map((e) => e.id).toSet() ?? const {};
        final result = _service.distributeFromGeneratedMenu(
          generated: swapFill.cooked(generated),
          weekStart: currentWeekStart,
          existing: base,
          dislikes: _dislikesFor(base, dislikesByMember),
          allowedAt: allowedAt,
          now: now,
          dayPins: parsedRequest?.dayPins ?? const [],
          dinnerDays: parsedRequest?.dinnerDays,
          fillDays: shownDays,
        );
        if (isDisposed) return;
        // Assigned only once the distribution has actually produced a result:
        // set before the guard is evaluated, a refused call would leave the
        // header chips describing a distribution that never ran.
        _lastParsedRequest = parsedRequest;
        final placed =
            dishWishes?.stampPlaced(result.plan, baseIds) ?? result.plan;
        final newIds = placed.entries
            .map((e) => e.id)
            .where((id) => !baseIds.contains(id))
            .toSet();
        // Before the lunchboxes, which take the dish as it is cooked.
        final distributed = swapFill.place(placed, newIds);
        final leftovers = LeftoverLunchFill.place(
          current == null ? distributed : _followed(current, distributed),
          lunchboxDays: lunchboxDays,
          newIds: newIds,
          stock: stock,
          dayPins: parsedRequest?.dayPins ?? const [],
          allowedAt: allowedAt,
          dislikesFor: (plan) => _dislikesFor(plan, dislikesByMember),
          recipeFor: _recipeService.libraryRecipeById,
          suitsLunchbox: _suitsLunchbox,
          now: now ?? clock.now(),
        );
        final wish = {
          ...?choiceAdmitted?.wishAllergens,
          ...?parsedRequest?.globalAllergenAvoid,
        };
        final chosen = _choices.apply(
          _withWishCounts(leftovers.plan, parsedRequest)!,
          current,
          wish: wish,
        );
        final admittedIds = choiceAdmitted?.recipeIds ?? const <String>{};
        final held = _choices.keepChosen(
          chosen,
          current,
          recipeIds: {...admittedIds, ...swapFill.ids},
          wish: wish,
        );
        final sure = swapFill.keepFree(
          held.plan,
          newIds,
          _recipeService.libraryRecipeById,
        );
        final tray = [
          for (final r in result.overflow)
            if (!admittedIds.contains(r.id) && !dishSwaps.containsKey(r.id)) r,
        ];
        final kept = held.removed.isEmpty && sure.removed.isEmpty
            ? chosen
            : _followed(chosen, sure.plan);
        final (plan: withEvenings, outcome: evenings) = placesEvenings
            ? _evenings.place(
                kept,
                newIds: newIds,
                request: parsedRequest,
                wish: leftoverWish,
                wishedRecipeIds: dishWishes?.placedRecipeIds ?? const {},
                hasOverflow: tray.isNotEmpty,
                allowedAt: allowedAt,
                dislikes: (week) => _dislikesFor(week, dislikesByMember),
              )
            : (plan: kept, outcome: LeftoverOutcome.none);
        final placedIds = newIds.intersection({
          for (final e in withEvenings.entries) e.id,
        });
        _evenings.forget();
        _openedByFollow = null;
        // BUT-1975/BUT-1965: publish FIRST. The old order awaited the save
        // before assigning `_plan`, so offline the generated week was never
        // rendered at all.
        final next = withEvenings.nextRevision();
        _plan = next;
        _lastApplyLeftWeekUnchanged = false;
        _setTray(
          _OverflowTray(
            recipes: List.unmodifiable(tray),
            mealTypes: WeeklyMenuPlanViewModel._mealTypesFor(result, generated),
            reason: result.overflowReason,
            total: placedIds.length + tray.length,
          ),
        );
        _recentlyPlacedEntryIds = placedIds;
        _dishWishes = dishWishes == null
            ? _noDishWishes
            : (
                placed: dishWishes.countPlaced(next, baseIds),
                waiting: dishWishes.waitingAfter(next, baseIds, {
                  for (final dishes in generated.values)
                    for (final r in dishes) r.id,
                }),
                unsuited: dishWishes.unsuitedTitles,
                unchecked: dishWishes.uncheckedTitles,
              );
        _dishWishesWeek = next.weekStartDate;
        _recentlyPlacedLunchboxDays = Set.unmodifiable({
          ...stock.boxes.keys,
          ...leftovers.days,
        });
        _lastStockLunchCount = stock.boxes.length;
        _lastLeftovers = evenings;
        _placementOrder = List.unmodifiable(placedIds);
        placedCount = placedIds.length;
        notifyListeners();
        _publishInFlight = false;
        // A caller's callback does UI work, and it sits inside the write
        // closure: letting it throw would skip the save entirely.
        try {
          onPublished?.call(placedIds.length, previousPlan);
        } catch (e) {
          AppLogger.error('applyGeneratedMenu: onPublished threw', e);
        }
        void restoreApplyState() {
          _setTray(previousTray);
          _recentlyPlacedEntryIds = previousPlacedIds;
          _dishWishes = previousDishWishes;
          _dishWishesWeek = previousDishWishesWeek;
          _recentlyPlacedLunchboxDays = previousPlacedLunchboxDays;
          _lastStockLunchCount = 0;
          _lastLeftovers = LeftoverOutcome.none;
          _placementOrder = previousOrder;
          _lastParsedRequest = previousParsedRequest;
          _lastLunchboxChange = null;
        }

        try {
          // With the week it replaces, so a fridge or freezer box placed
          // here is taken in the same batch (BUT-2486 part 6).
          await _conflicts.save(
            next,
            previous: previousPlan?.weekStartDate == next.weekStartDate
                ? previousPlan
                : null,
          );
        } on WeekPlanConflictException catch (e) {
          // BUT-2215: caught here, before `_executeWrite`'s error handler, so
          // BUT-2132's one message is not touched. The server's week goes on
          // screen and the generated week waits behind "Behåll min"; a
          // week that is merged instead keeps its tray.
          final merges = _conflicts.merges(next, e);
          if (!merges && !isDisposed && identical(_plan, next)) {
            restoreApplyState();
          }
          if (await _conflicts.onConflict(
            next,
            e,
            onElsewhere: onConflictElsewhere,
          )) {
            return;
          }
          // The other week is on screen: tray and badges name dishes not in it.
          if (merges && !isDisposed) restoreApplyState();
          rethrow;
        } catch (_) {
          _lastApplyRefused = true;
          // Every piece this method set, including the parsed request the
          // header chips read — a refused distribution must not leave them
          // describing a week that was rejected. Only while it is still the
          // resident plan: the user may have moved on while the refusal was
          // in flight.
          if (!isDisposed && identical(_plan, next)) {
            _plan = previousPlan;
            restoreApplyState();
            _lastApplyLeftWeekUnchanged = true;
            notifyListeners();
          }
          rethrow;
        }
      },
      // BUT-2132, Malin's call 2026-09-20: ONE message on every path. The
      // rollback this method may or may not have performed is not in this
      // line, because a message that names it is false wherever the undo was
      // skipped — and that branch is reachable. P5-U15: the view adds "the
      // week is unchanged" only when [lastApplyLeftWeekUnchanged] says so.
      errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
    );
    _applyInFlight = false;
    // BUT-1987: the footer reads this through `context.watch`, so the release
    // has to be announced or the button never stops spinning.
    if (!isDisposed) notifyListeners();
    if (!ok) return null;
    return placedCount;
  }

  WeeklyMenuPlan? _withWishCounts(
    WeeklyMenuPlan? plan,
    ParsedMenuRequest? request,
  ) => plan == null
      ? null
      : WeeklyMenuPlanService.withWishCounts(
          plan,
          request?.eaterCounts ?? const [],
          householdSize: _evenings.judge.householdSize(plan),
        );

  /// The fridge and freezer boxes a suggestion places on [days] (BUT-2486
  /// part 6), planned on the week it will be built on. A week that changed
  /// while the boxes were read gets none rather than a plan for another week.
  Future<StockLunches> _stockLunchesFor(
    Set<DayOfWeek> days, {
    required bool replaceExisting,
    required Map<String, Set<String>> dislikesByMember,
    required DateTime now,
  }) async {
    final week = _plan;
    if (days.isEmpty || week == null) return StockLunchFill.none;
    final base = replaceExisting ? week.withoutEntriesFromToday(now) : week;
    try {
      final stock = await _stockLunchFill.plan(
        week: base,
        days: days,
        now: now,
        recipeFor: _recipeService.libraryRecipeById,
        dislikes: _dislikesFor(base, dislikesByMember),
      );
      if (!identical(_plan, week)) return StockLunchFill.none;
      return stock;
    } catch (e) {
      // Boxes are an extra: a fault here costs them, never the week.
      AppLogger.warning('Stock lunches failed (${e.runtimeType})');
      return (
        boxes: const <DayOfWeek, Lunchbox>{},
        readFailed: true,
        prefs: null,
      );
    }
  }
}
