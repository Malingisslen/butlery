part of 'weekly_menu_plan_service.dart';

extension _CopyWeek on WeeklyMenuPlanService {
  Future<int> _copyWeek({
    required DateTime fromWeekStart,
    required DateTime toWeekStart,
    Future<LeftoverDinnerRules?> Function(WeeklyMenuPlan week)? leftoverRules,
  }) async {
    final userId = _currentUserId;
    if (userId == null) {
      throw StateError('No authenticated user for copyWeek');
    }
    final normalizedFrom = IsoWeekUtils.weekStartOf(fromWeekStart);
    final normalizedTo = IsoWeekUtils.weekStartOf(toWeekStart);
    if (normalizedFrom == normalizedTo) return 0;

    // BUT-1972: the two reads sit OUTSIDE the wrapper, for the same reason the
    // save was moved out in BUT-1962. Inside it, a throwing read came back as
    // `null`, `copyWeek` returned 0, and the view rendered that as "everything
    // was already there" — the user was told a copy succeeded that never read
    // the week. A throw now reaches the caller, which shows an error instead.
    //
    // A `null` from either read is a different answer and still means what it
    // says: the week is absent. `fetchForWeek` passes `acceptCachedAbsence`, so
    // offline that is a TRUE "nothing to copy" (BUT-1961) and must keep its
    // success message.
    final source = await _repository.fetchForWeek(
      userId: userId,
      weekStart: normalizedFrom,
    );
    if (source == null) return 0;
    // Presence can be set BEFORE a menu is generated, so a source week with no
    // entries but explicit presence must still carry that presence forward.
    //
    // This check must stay BEFORE the destination read. Two reasons, and the
    // second is the one that bites: it saves a Firestore read on every
    // "nothing to copy" tap, and — since a read that throws now reaches the
    // caller — reading the destination first would turn a cleared source week
    // into an ERROR when the destination read fails, where "Inget kopierades"
    // is the true answer. That is the inverse of the defect BUT-1972 fixes.
    if (source.entries.isEmpty &&
        source.presenceBySlot.isEmpty &&
        source.eaterCounts.isEmpty) {
      return 0;
    }

    final destFetched = await _repository.fetchForWeek(
      userId: userId,
      weekStart: normalizedTo,
    );

    var dest =
        destFetched ?? WeeklyMenuPlan.empty(userId: userId, date: normalizedTo);
    _nextWeek.know(dest);

    final newEntries = <WeeklyMenuPlanEntry>[];
    for (final src in source.entries) {
      // A party is not copied: its main dish comes along as an ordinary one.
      if (src.course != null) continue;
      final duplicate = dest.entries.any(
        (e) =>
            e.day == src.day &&
            e.slot == src.slot &&
            e.recipeId == src.recipeId,
      );
      if (duplicate || dest.hasBoxAt(src.day, src.slot)) continue;
      newEntries.add(
        WeeklyMenuPlanEntry.create(
          day: src.day,
          slot: src.slot,
          recipeId: src.recipeId,
          recipeTitle: src.recipeTitle,
          recipeImageUrl: src.recipeImageUrl,
          recipeOwnerId: dest.householdId == null ? null : src.recipeOwnerId,
        ),
      );
    }

    // BUT-1611: presence travels with the week. The destination keeps any
    // explicit selection it already had; the source only fills empty slots.
    final (mergedPresence, presenceAdded) = _mergePresenceForward(
      dest.presenceBySlot,
      source.presenceBySlot,
    );

    final (mergedCounts, countsAdded) = _mergeCountsForward(dest.eaterCounts, {
      for (final MapEntry(key: day, value: bySlot)
          in source.eaterCounts.entries)
        day: {
          for (final MapEntry(key: slot, value: count) in bySlot.entries)
            if (slot != MealSlot.middag || !source.isPartyOn(day)) slot: count,
        },
    });

    if (newEntries.isEmpty && !presenceAdded && !countsAdded) return 0;

    dest = LeftoverDinnerFollow.withoutChanged(
      dest.copyWith(
        entries: [...dest.entries, ...newEntries],
        presenceBySlot: mergedPresence,
        awayBySlot: _awayForward(dest, source),
        eaterCounts: mergedCounts,
      ),
      before: dest,
    );
    // Every step above is now outside `executeServiceOperation`. Nothing
    // between the two reads and this save can fail in a way the caller should
    // not hear about: the reads were hoisted out by BUT-1972, the save by
    // BUT-1962, and what is left in between is pure computation over values
    // already in hand. A wrapper here would only be able to swallow.
    await save(
      await _withCopiedEvenings(
        _withChoices(dest, destFetched),
        LeftoverEveningCopy.wantedFrom(
          source,
          copiedAs: {
            for (final e in newEntries)
              if (e.slot == MealSlot.middag) e.day: e.id,
          },
        ),
        leftoverRules,
      ),
    );
    return newEntries.length;
  }

  static Future<WeeklyMenuPlan> _withCopiedEvenings(
    WeeklyMenuPlan week,
    List<WantedEvening> wanted,
    Future<LeftoverDinnerRules?> Function(WeeklyMenuPlan week)? leftoverRules,
  ) async {
    if (wanted.isEmpty || leftoverRules == null) return week;
    try {
      final rules = await leftoverRules(week);
      return rules == null
          ? week
          : LeftoverEveningCopy.place(week, wanted, rules: rules);
    } catch (e) {
      AppLogger.warning('Copied week without leftovers (${e.runtimeType})');
      return week;
    }
  }

  /// Deep-merges [source] presence into [dest], with dest winning on any
  /// (day, slot) it already holds. Returns the merged map and whether any
  /// source slot was actually copied in.
  static (Map<DayOfWeek, Map<MealSlot, List<String>>>, bool)
  _mergePresenceForward(
    Map<DayOfWeek, Map<MealSlot, List<String>>> dest,
    Map<DayOfWeek, Map<MealSlot, List<String>>> source,
  ) {
    final merged = {
      for (final entry in dest.entries)
        entry.key: {
          for (final slot in entry.value.entries)
            slot.key: List<String>.unmodifiable(slot.value),
        },
    };
    var added = false;
    source.forEach((day, bySlot) {
      final target = merged.putIfAbsent(day, () => <MealSlot, List<String>>{});
      bySlot.forEach((slot, memberIds) {
        if (target.containsKey(slot)) return; // dest wins
        target[slot] = List<String>.unmodifiable(memberIds);
        added = true;
      });
    });
    return (merged, added);
  }

  /// Eater counts travel like presence: the destination keeps its own, the
  /// source only fills (day, slot) pairs the destination has no count for.
  static (Map<DayOfWeek, Map<MealSlot, int>>, bool) _mergeCountsForward(
    Map<DayOfWeek, Map<MealSlot, int>> dest,
    Map<DayOfWeek, Map<MealSlot, int>> source,
  ) {
    var merged = dest;
    var added = false;
    source.forEach((day, bySlot) {
      bySlot.forEach((slot, count) {
        if (dest[day]?.containsKey(slot) ?? false) return;
        merged = withSlotCount(merged, day, slot, count);
        added = true;
      });
    });
    return (merged, added);
  }

  /// BUT-2362: the away lists that belong to the merged presence — the
  /// destination's for every slot it already held, the source's for the
  /// slots the source filled.
  static Map<DayOfWeek, Map<MealSlot, List<String>>> _awayForward(
    WeeklyMenuPlan dest,
    WeeklyMenuPlan source,
  ) {
    var away = dest.awayBySlot;
    source.presenceBySlot.forEach((day, bySlot) {
      for (final slot in bySlot.keys) {
        if (dest.presentMemberIdsFor(day, slot) != null) continue;
        away = WeeklyMenuPlanService._withSlotPresence(
          away,
          day,
          slot,
          source.awayBySlot[day]?[slot],
        );
      }
    });
    return away;
  }
}
