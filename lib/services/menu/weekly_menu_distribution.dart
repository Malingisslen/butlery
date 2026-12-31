part of 'weekly_menu_plan_service.dart';

extension _MenuDistribution on WeeklyMenuPlanService {
  WeeklyMenuDistributionResult _distributeFromGeneratedMenu({
    required Map<String, List<Recipe>> generated,
    required DateTime weekStart,
    WeeklyMenuPlan? existing,
    DateTime? now,
    List<DayPin> dayPins = const [],
    MealDislikes? dislikes,
    bool Function(Recipe recipe, DayOfWeek day, MealSlot slot)? allowedAt,
    Set<int>? dinnerDays,
    Set<DayOfWeek>? fillDays,
  }) {
    final allowed = RecurringRulePins.guardAllowed(
      (recipe, day, slot) => allowedAt?.call(recipe, day, slot) ?? true,
      dayPins,
    );
    bool outsideFill(DayOfWeek day) => !(fillDays?.contains(day) ?? true);
    bool offDay(DayOfWeek day, MealSlot slot) =>
        outsideFill(day) ||
        (slot == MealSlot.middag &&
            !(dinnerDays?.contains(day.isoWeekday) ?? true));
    var allergenBlocked = false;

    final userId = _currentUserId ?? 'anonymous';
    final evaluationTime = now ?? clock.now();
    final normalizedWeekStart = IsoWeekUtils.weekStartOf(weekStart);
    final currentWeekStart = IsoWeekUtils.weekStartOf(evaluationTime);
    final anchorIsToday = normalizedWeekStart == currentWeekStart;

    // Anchor index: 0 = Mon. For current week, start from today's weekday;
    // otherwise start from Monday.
    final anchorIndex = anchorIsToday
        ? DayOfWeek.fromDateTime(evaluationTime).index
        : 0;

    final base =
        existing ??
        WeeklyMenuPlan.empty(userId: userId, date: normalizedWeekStart);
    final mutableEntries = List<WeeklyMenuPlanEntry>.from(base.entries);
    final overflow = <Recipe>[];
    final overflowMealTypes = <String, String>{};

    // Day pins (tacofredag, saved weekly rules) claim their weekday before
    // the generic chronological fill.
    final pinning = DayPinPlacement.place(
      pins: dayPins,
      generated: generated,
      entries: mutableEntries,
      anchorIndex: anchorIndex,
      allowed: (recipe, day, slot) =>
          !outsideFill(day) && allowed(recipe, day, slot),
      slotBlocked: base.hasBoxAt,
      entryFor: (day, slot, recipe) =>
          _entryFor(day: day, slot: slot, recipe: recipe, plan: base),
    );
    final pinnedRecipeIds = pinning.consumedIds;

    for (final entry in generated.entries) {
      final slot = mapMealTypeToSlot(entry.key);
      final recipes = entry.value;

      if (slot.isMulti) {
        // Övrigt — one per day Mon→Sun starting at anchor, no skip.
        var dayCursor = anchorIndex;
        for (final recipe in recipes) {
          if (pinnedRecipeIds.contains(recipe.id)) continue;
          while (dayCursor <= DayOfWeek.sun.index &&
              outsideFill(DayOfWeek.values[dayCursor])) {
            dayCursor += 1;
          }
          if (dayCursor > DayOfWeek.sun.index) {
            overflow.add(recipe);
            overflowMealTypes[recipe.id] = entry.key;
            continue;
          }
          if (!allowed(recipe, DayOfWeek.values[dayCursor], slot)) {
            allergenBlocked = true;
            overflow.add(recipe);
            overflowMealTypes[recipe.id] = entry.key;
            continue;
          }
          mutableEntries.add(
            _entryFor(
              day: DayOfWeek.values[dayCursor],
              slot: slot,
              recipe: recipe,
              plan: base,
            ),
          );
          dayCursor += 1;
        }
      } else {
        // Lunch / middag — fill empty cells chronologically from anchor.
        DayOfWeek? firstFreeDay(Recipe recipe, {required bool honourDislikes}) {
          for (var i = anchorIndex; i <= DayOfWeek.sun.index; i++) {
            final candidate = DayOfWeek.values[i];
            final occupied =
                offDay(candidate, slot) ||
                base.hasBoxAt(candidate, slot) ||
                mutableEntries.any((e) => e.day == candidate && e.slot == slot);
            if (occupied) continue;
            if (!allowed(recipe, candidate, slot)) continue;
            if (honourDislikes &&
                (dislikes?.avoids(recipe, candidate, slot) ?? false)) {
              continue;
            }
            return candidate;
          }
          return null;
        }

        final unplaced = <Recipe>[];
        for (final recipe in recipes) {
          if (pinnedRecipeIds.contains(recipe.id)) continue;
          final day = firstFreeDay(recipe, honourDislikes: true);
          if (day == null) {
            unplaced.add(recipe);
            continue;
          }
          mutableEntries.add(
            _entryFor(day: day, slot: slot, recipe: recipe, plan: base),
          );
        }
        for (final recipe in unplaced) {
          final day = firstFreeDay(recipe, honourDislikes: false);
          if (day == null) {
            if (_hasFreeDay(
              base,
              mutableEntries,
              slot,
              anchorIndex,
              offDay: offDay,
            )) {
              allergenBlocked = true;
            }
            overflow.add(recipe);
            overflowMealTypes[recipe.id] = entry.key;
            continue;
          }
          mutableEntries.add(
            _entryFor(day: day, slot: slot, recipe: recipe, plan: base),
          );
        }
      }
    }

    final newPlan = base.copyWith(entries: mutableEntries);
    final kept = DayPinPlacement.withoutRuleSurplus(
      overflow,
      overflowMealTypes,
      pinning.rulePinsPlaced,
    );
    final keptIds = {for (final r in kept) r.id};
    overflowMealTypes.removeWhere((id, _) => !keptIds.contains(id));
    return WeeklyMenuDistributionResult(
      plan: newPlan,
      overflow: kept,
      overflowMealTypes: overflowMealTypes,
      overflowReason: kept.isEmpty
          ? null
          : WeeklyMenuOverflowReason(
              weekStart: normalizedWeekStart,
              pastDaysSkipped: anchorIndex > 0,
              allergenBlocked: allergenBlocked,
            ),
    );
  }

  /// Whether [slot] still has a free day from [anchorIndex] on. A day whose
  /// [slot] is a box in [base] is not free, nor is a day [offDay] says
  /// gets no middag.
  static bool _hasFreeDay(
    WeeklyMenuPlan base,
    List<WeeklyMenuPlanEntry> entries,
    MealSlot slot,
    int anchorIndex, {
    required bool Function(DayOfWeek day, MealSlot slot) offDay,
  }) {
    for (var i = anchorIndex; i <= DayOfWeek.sun.index; i++) {
      final day = DayOfWeek.values[i];
      if (offDay(day, slot) || base.hasBoxAt(day, slot)) continue;
      if (!entries.any((e) => e.day == day && e.slot == slot)) return true;
    }
    return false;
  }
}
