// lib/viewmodels/menu/leftover_evenings.dart

import 'dart:math';

import 'package:clock/clock.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';
import 'package:butlery/services/menu/leftover_dinner_planner.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';

/// The leftover evenings of a week (BUT-2540): places them in a suggestion,
/// keeps them true after an edit, puts a dish on an evening that no longer
/// holds, and brings the evening back when the edit is undone.
class LeftoverEvenings {
  LeftoverEvenings({
    required this.recipeFor,
    required this.library,
    required this.addMiddag,
    required this.prefsAt,
    required this.householdSize,
    this.dislikesFor,
    this.overlaid = _asIs,
    this.weekWish,
    this.warmUp,
    Random? random,
  }) : _random = random ?? Random();

  final Recipe? Function(String recipeId) recipeFor;

  /// The recipes an opened evening may be filled from.
  final List<Recipe> Function(WeeklyMenuPlan week) library;

  final WeeklyMenuPlan Function(
    WeeklyMenuPlan week,
    DayOfWeek day,
    Recipe recipe,
  )
  addMiddag;

  /// What the middag of a day has to avoid; null when that is not known, and
  /// then nothing is safe.
  final UserAllergenPreferences? Function(WeeklyMenuPlan week, DayOfWeek day)
  prefsAt;

  final int? Function(WeeklyMenuPlan week) householdSize;
  final MealDislikes? Function(WeeklyMenuPlan week)? dislikesFor;

  /// The week with the household's trips laid over it.
  final WeeklyMenuPlan Function(WeeklyMenuPlan week) overlaid;

  final Future<WeekWish> Function(DateTime weekStart)? weekWish;

  /// Reads what [prefsAt] and [dislikesFor] answer from.
  final Future<void> Function()? warmUp;

  final Random _random;

  /// What [settle] may fill a week by; null until [warm] has read that week's
  /// wish, since a wish not read may say "utan nötter".
  ({String weekId, WeekWish wish})? _wish;
  final List<_Opened> _opened = [];

  static WeeklyMenuPlan _asIs(WeeklyMenuPlan week) => week;

  /// Whether an edit of [week] has to be preceded by [warm].
  bool concern(WeeklyMenuPlan? week) =>
      week != null &&
      (week.leftoverEvenings.isNotEmpty ||
          _opened.any((o) => o.weekId == week.id));

  /// Reads what [settle] needs. Never throws: what could not be read leaves
  /// an evening the edit touches open.
  Future<void> warm(WeeklyMenuPlan week) async {
    try {
      _wish = null;
      final wish = await weekWish?.call(week.weekStartDate) ?? WeekWish.none;
      await warmUp?.call();
      _wish = (weekId: week.id, wish: wish);
    } catch (e) {
      AppLogger.warning('Leftover evenings: not all read (${e.runtimeType})');
    }
  }

  /// Forgets the evenings Ångra could bring back, and the wish read, when a
  /// new suggestion or a restored week takes over.
  void forget() {
    _opened.clear();
    _wish = null;
  }

  LeftoverDinnerRules _rules({
    MealDislikes? Function(WeeklyMenuPlan week)? dislikes,
    bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt,
  }) => LeftoverDinnerRules(
    recipeFor: recipeFor,
    eatersAt: (week, day) => LeftoverEaters.at(
      overlaid(week),
      day,
      householdSize: householdSize(week),
    ),
    isSafeAt: (recipe, week, day) =>
        (allowedAt?.call(recipe, day, MealSlot.middag) ?? true) &&
        _isSafe(recipe, week, day, dislikes ?? dislikesFor),
  );

  bool _isSafe(
    Recipe recipe,
    WeeklyMenuPlan week,
    DayOfWeek day,
    MealDislikes? Function(WeeklyMenuPlan week)? dislikes,
  ) {
    final prefs = prefsAt(week, day);
    return prefs != null &&
        StockLunchFill.isRecipeSafe(
          recipe,
          day,
          prefs: prefs,
          dislikes: dislikes?.call(week) ?? MealDislikes.none,
          slot: MealSlot.middag,
        );
  }

  /// [week] with leftover evenings among the new dishes [newIds]. A dish the
  /// wish named, one on a day the wish or a fixed day pinned, and one of
  /// [wishedRecipeIds] is never replaced. [hasOverflow]: dishes were left
  /// over, so every evening has one already.
  WeeklyMenuPlan place(
    WeeklyMenuPlan week, {
    required Set<String> newIds,
    required ParsedMenuRequest? request,
    required LeftoverWish wish,
    required Set<String> wishedRecipeIds,
    required bool hasOverflow,
    required bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt,
    required MealDislikes? Function(WeeklyMenuPlan week) dislikes,
  }) {
    if (wish.off) return week;
    final novelty = request?.novelty;
    // A dish taken away could be one of those the wish counted.
    final counted =
        novelty != null && (novelty.safeCount != null || novelty.minFresh > 0);
    if (!wish.asksForSome && (hasOverflow || counted)) return week;
    final fresh = [
      for (final e in week.entries)
        if (e.slot == MealSlot.middag && newIds.contains(e.id)) e,
    ];
    final pinned = {
      for (final pin in request?.dayPins ?? const <DayPin>[])
        if (mapMealTypeToSlot(pin.mealType) == MealSlot.middag)
          pin.weekdayIndex - 1,
    };
    final boxes = LeftoverDinnerPlanner.plan(
      week: week,
      cooked: {for (final e in fresh) e.day},
      open: {
        for (final e in fresh)
          if (!pinned.contains(e.day.index) &&
              !wishedRecipeIds.contains(e.recipeId) &&
              !_wasAskedFor(e.recipeId, request))
            e.day,
        // "3 middagar, rester på torsdag" fills Monday to Wednesday.
        for (final weekday in wish.days)
          if (DayOfWeek.values[weekday - 1] case final day
              when !week.isOccupied(day, MealSlot.middag) &&
                  !pinned.contains(day.index) &&
                  !_hasPassed(week, day))
            day,
      },
      rules: _rules(dislikes: dislikes, allowedAt: allowedAt),
      wish: wish,
    );
    var next = week;
    for (final MapEntry(key: day, value: box) in boxes.entries) {
      next = next.withBox((day: day, slot: MealSlot.middag), box);
    }
    return next;
  }

  /// Whether the dish may be one of the few the wish singled out ("varav 1
  /// vegansk", "2 billiga"). A demand on every middag singles out none.
  bool _wasAskedFor(String recipeId, ParsedMenuRequest? request) {
    final subs = [
      for (final slot in request?.slotRequests ?? const <SlotRequest>[])
        if (mapMealTypeToSlot(slot.mealType) == MealSlot.middag)
          ...slot.subRequests,
    ];
    if (subs.length < 2) return false;
    final recipe = recipeFor(recipeId);
    if (recipe == null) return true;
    return subs.any(
      (s) =>
          (!s.isUnconstrained && MenuService.matchesConstraint(recipe, s)) ||
          (s.cheap && (recipe.tagResult?.tags.contains(_cheapTag) ?? false)),
    );
  }

  static const _cheapTag = 'budgetvänlig';

  /// [after] with its leftover evenings as the edit of [before] leaves them.
  /// [opened] are those the edit took the middag from. An evening that opens
  /// gets a safe dish from the library, or stays empty when there is none.
  WeeklyMenuPlan settle({
    required WeeklyMenuPlan before,
    required WeeklyMenuPlan after,
    Map<DayOfWeek, Lunchbox> opened = const {},
  }) {
    if (opened.isEmpty && !concern(before) && !concern(after)) return after;
    final rules = _rules();
    final judged = LeftoverDinnerFollow.apply(
      before: before,
      after: _broughtBack(after, rules),
      rules: rules,
      hasPassed: (day) => _hasPassed(after, day),
    );
    var next = judged.plan;
    final all = {...opened, ...judged.opened};
    for (final day
        in all.keys.toList()..sort((a, b) => a.index.compareTo(b.index))) {
      if (next.isOccupied(day, MealSlot.middag)) continue;
      final box = all[day]!;
      final filled = _filled(before, next, day);
      final source = before.entryAt(box.fromDay!, MealSlot.middag);
      if (source != null) {
        _opened
          ..removeWhere((o) => o.weekId == after.id && o.day == day)
          ..add(
            _Opened(
              weekId: after.id,
              day: day,
              box: box,
              sourceRecipeId: source.recipeId,
              filler: filled.entryAt(day, MealSlot.middag),
            ),
          );
      }
      next = filled;
    }
    return next;
  }

  WeeklyMenuPlan _filled(
    WeeklyMenuPlan before,
    WeeklyMenuPlan week,
    DayOfWeek day,
  ) {
    final wish = _wish;
    if (wish == null || wish.weekId != week.id) return week;
    if (_hasPassed(week, day) || _nobodyEats(week, day)) return week;
    final used = {
      for (final e in [...before.entries, ...week.entries]) e.recipeId,
    };
    final pool = [
      for (final r in library(week))
        if (!used.contains(r.id) &&
            mapMealTypeToSlot(r.mealType) == MealSlot.middag &&
            wish.wish.fits(r, MealSlot.middag) &&
            _isSafe(r, week, day, dislikesFor))
          r,
    ];
    if (pool.isEmpty) return week;
    return addMiddag(week, day, pool[_random.nextInt(pool.length)]);
  }

  static bool _hasPassed(WeeklyMenuPlan week, DayOfWeek day) {
    final start = week.weekStartDate;
    final now = clock.now();
    return DateTime(
      start.year,
      start.month,
      start.day + day.index,
    ).isBefore(DateTime(now.year, now.month, now.day));
  }

  bool _nobodyEats(WeeklyMenuPlan week, DayOfWeek day) {
    final seen = overlaid(week);
    final count = seen.eaterCountFor(day, MealSlot.middag);
    if (count != null) return count <= 0;
    return seen.presentMemberIdsFor(day, MealSlot.middag)?.isEmpty ?? false;
  }

  /// [after] with each evening an earlier edit opened back in its place, when
  /// the same dish is cooked for it again and nobody has changed the dish
  /// that was put there.
  WeeklyMenuPlan _broughtBack(
    WeeklyMenuPlan after,
    LeftoverDinnerRules rules,
  ) {
    var next = after;
    for (final o in [..._opened]) {
      if (o.weekId != after.id) continue;
      final filler = o.filler;
      final there = next.entryAt(o.day, MealSlot.middag);
      final untouched = filler == null
          ? !next.isOccupied(o.day, MealSlot.middag)
          : there?.id == filler.id &&
                there?.recipeId == filler.recipeId &&
                there!.variants.every((v) => v.isChoice) &&
                !next.lunchboxes.values.any(
                  (b) => b.followsMiddag && b.fromDay == o.day,
                );
      if (!untouched) {
        _opened.remove(o);
        continue;
      }
      final from = o.box.fromDay!;
      if (next.entryAt(from, MealSlot.middag)?.recipeId != o.sourceRecipeId) {
        continue;
      }
      final portions = rules.portionsFor(
        next,
        from: from,
        to: o.day,
        asked: o.box.dinner == LeftoverDinner.asked,
      );
      if (portions == null) continue;
      _opened.remove(o);
      next = next.withBox((
        day: o.day,
        slot: MealSlot.middag,
      ), o.box.withLeftovers(portions: portions));
    }
    return next;
  }
}

/// An evening that stopped being leftovers, for Ångra.
class _Opened {
  const _Opened({
    required this.weekId,
    required this.day,
    required this.box,
    required this.sourceRecipeId,
    required this.filler,
  });

  final String weekId;
  final DayOfWeek day;
  final Lunchbox box;
  final String sourceRecipeId;

  /// The dish put there instead, null when there was no safe one.
  final WeeklyMenuPlanEntry? filler;
}
