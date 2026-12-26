/// Fyll i resten av veckan and Börja planera om (BUT-2530): what state the
/// week on screen is in, what a suggestion may fill, and how Ångra puts the
/// week back. Pure: no I/O, no clock.
library;

import 'dart:math' as math;

import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';

/// [suggest] fills an empty week, [fillRest] only its open meals, and
/// [replan] replaces the dishes from the anchor day on.
enum WeekAction { suggest, fillRest, replan }

/// [unknown] is a week that has not been read, [past] one that has ended.
enum WeekFillState { unknown, past, empty, partial, full }

abstract final class WeekFillRest {
  /// [plan] judged from its anchor day (today in this week, Monday in a
  /// later one): [WeekFillState.partial] when it has a dish and an open
  /// middag on one of [dinnerDays] or an open lunch on one of
  /// [lunchboxDays]. A dish or a box fills a meal.
  static WeekFillState stateOf(
    WeeklyMenuPlan? plan, {
    required DateTime now,
    required Set<DayOfWeek> dinnerDays,
    Set<DayOfWeek> lunchboxDays = const {},
  }) {
    if (plan == null) return WeekFillState.unknown;
    final from = _anchorIndex(plan.weekStartDate, now);
    if (from > DayOfWeek.sun.index) return WeekFillState.past;
    if (plan.isEmpty) return WeekFillState.empty;
    for (final day in DayOfWeek.values.skip(from)) {
      if (dinnerDays.contains(day) && !plan.isOccupied(day, MealSlot.middag)) {
        return WeekFillState.partial;
      }
      if (lunchboxDays.contains(day) && !plan.isOccupied(day, MealSlot.lunch)) {
        return WeekFillState.partial;
      }
    }
    return WeekFillState.full;
  }

  /// The week a suggestion goes into: [visible] unless it has ended, then
  /// this week.
  static DateTime targetWeek(DateTime visible, DateTime now) {
    final thisWeek = IsoWeekUtils.weekStartOf(now);
    final shown = IsoWeekUtils.weekStartOf(visible);
    return shown.isBefore(thisWeek) ? thisWeek : shown;
  }

  /// The week [action] builds its suggestion on: [plan] itself for
  /// [WeekAction.fillRest], else [plan] without its dishes from today on.
  static WeeklyMenuPlan baseFor(
    WeekAction action,
    WeeklyMenuPlan plan,
    DateTime now,
  ) => action == WeekAction.fillRest ? plan : plan.withoutEntriesFromToday(now);

  /// What [action] may fill: the [dinnerDays] from the anchor day on whose
  /// middag is open on [baseFor]'s week, counted from that day, with every
  /// dish left on that week kept out of the pool.
  ///
  /// Dishes asked for next week go into a suggestion for a later week, or for
  /// this one when it holds no dish, never into the rest of a week.
  static MenuWeekScope scopeFor(
    WeekAction action,
    WeeklyMenuPlan plan, {
    required DateTime now,
    required Set<DayOfWeek> dinnerDays,
  }) {
    final base = baseFor(action, plan, now);
    final from = _anchorIndex(plan.weekStartDate, now);
    return MenuWeekScope(
      dinnerDays: {
        for (final day in dinnerDays)
          if (day.index >= from && !base.isOccupied(day, MealSlot.middag))
            day.isoWeekday,
      },
      fromWeekday: math.min(from + 1, DateTime.sunday),
      excludeRecipeIds: {for (final e in base.entries) e.recipeId},
      variantsById: {
        for (final e in base.entries)
          if (e.variants.isNotEmpty) e.recipeId: e.variants,
      },
      takesWishes:
          action != WeekAction.fillRest &&
          (plan.isEmpty ||
              IsoWeekUtils.weekStartOf(
                plan.weekStartDate,
              ).isAfter(IsoWeekUtils.weekStartOf(now))),
    );
  }

  /// [parsed] without the day pins and eater counts that name a day before
  /// [scope]'s first day or a lunch or middag [plan] already fills, so the
  /// wish only reaches open meals. [plan] is [baseFor]'s week.
  static ParsedMenuRequest narrow(
    ParsedMenuRequest parsed,
    WeeklyMenuPlan plan,
    MenuWeekScope scope,
  ) {
    bool open(int weekday, String mealType) {
      if (weekday < scope.fromWeekday || weekday > DateTime.sunday) {
        return false;
      }
      final slot = mapMealTypeToSlot(mealType);
      return slot.isMulti ||
          !plan.isOccupied(DayOfWeek.values[weekday - 1], slot);
    }

    return ParsedMenuRequest(
      slotRequests: parsed.slotRequests,
      globalAllergenAvoid: parsed.globalAllergenAvoid,
      globalDietaryRequire: parsed.globalDietaryRequire,
      globalExcludedTags: parsed.globalExcludedTags,
      dayPins: [
        for (final pin in parsed.dayPins)
          if (open(pin.weekdayIndex, pin.mealType)) pin,
      ],
      eaterCounts: [
        for (final count in parsed.eaterCounts)
          // A dish that stands there already is the party's main one.
          if (count.isParty
              ? count.weekdayIndex >= scope.fromWeekday
              : open(count.weekdayIndex, count.mealType))
            count,
      ],
      dinnerDaysOff: parsed.dinnerDaysOff,
      lunchboxDayChange: parsed.lunchboxDayChange,
      dinnerDays: parsed.dinnerDays,
      weekMaxTimeMinutes: parsed.weekMaxTimeMinutes,
      fillsWeek: parsed.fillsWeek,
      novelty: parsed.novelty,
      cheapWeek: parsed.cheapWeek,
      leftovers: parsed.leftovers,
      trace: parsed.trace,
      rawPrompt: parsed.rawPrompt,
    );
  }

  /// The wish an empty field stands for: the parser's input, as the quick
  /// picks write it, not text shown to the user.
  static String defaultWish(int dinners) =>
      dinners == 1 ? '1 middag' : '$dinners middagar';

  /// [dinners] cheap middagar, the ready-made "Storsparvecka".
  static String cheapWish(int dinners) =>
      dinners == 1 ? '1 billig middag' : '$dinners billiga middagar';

  /// The wish for the rest of a week that follows [week] when nothing is
  /// typed: as many cheap dishes as the week still wants, [dishes] being the
  /// ones it holds.
  static String restWish(
    int dinners,
    ThriftWish week,
    Iterable<Recipe> dishes,
  ) {
    final left = week.dishes - dishes.where(MenuDraw.isCheap).length;
    if (week.wholeWeek || left >= dinners) return cheapWish(dinners);
    if (left <= 0) return defaultWish(dinners);
    return '${defaultWish(dinners)} varav $left billiga';
  }

  /// Index of the first day a suggestion may touch: today's in this week, 0
  /// in a later one, past Sunday in one that has ended.
  static int _anchorIndex(DateTime weekStart, DateTime now) {
    final thisWeek = IsoWeekUtils.weekStartOf(now);
    final week = IsoWeekUtils.weekStartOf(weekStart);
    if (week.isBefore(thisWeek)) return DayOfWeek.values.length;
    return week == thisWeek ? DayOfWeek.fromDateTime(now).index : 0;
  }
}

/// Ångra for a suggestion: the week as it was before it, while the week on
/// screen is still the revision the suggestion published.
class WeekRewind {
  const WeekRewind({
    required this.before,
    required this.publishedRevId,
    this.ofOneDish = false,
  });

  /// Ångra for an edit of one dish: the overflow tray and the marks of the
  /// latest suggestion are not that edit's, so they stay.
  final bool ofOneDish;

  final WeeklyMenuPlan before;
  final String? publishedRevId;

  /// False once [plan] is another week or a later revision: an edit here,
  /// a save from another device or a conflict.
  bool armedOn(WeeklyMenuPlan? plan) =>
      plan != null && plan.id == before.id && plan.revId == publishedRevId;

  WeeklyMenuPlan restoredOn(WeeklyMenuPlan current) =>
      current.withContentOf(before);
}

/// What a suggestion added to the week, for its receipt.
class ReceiptCounts {
  const ReceiptCounts({
    required this.dishes,
    required this.boxes,
    this.leftoverEvenings = 0,
  });

  /// Dishes, boxes and evenings of leftovers in [published] that [before]
  /// did not have.
  factory ReceiptCounts.between(
    WeeklyMenuPlan before,
    WeeklyMenuPlan published,
  ) {
    final oldIds = {for (final e in before.entries) e.id};
    final oldEvenings = before.leftoverEvenings.keys.toSet();
    final evenings = published.leftoverEvenings.keys;
    return ReceiptCounts(
      dishes: published.entries.where((e) => !oldIds.contains(e.id)).length,
      boxes: published.lunchboxes.keys
          .where(
            (at) =>
                !before.lunchboxes.containsKey(at) &&
                !(at.slot == MealSlot.middag && evenings.contains(at.day)),
          )
          .length,
      leftoverEvenings: evenings.where((d) => !oldEvenings.contains(d)).length,
    );
  }

  final int dishes;

  /// Lunchboxes, the evenings of leftovers left out.
  final int boxes;
  final int leftoverEvenings;
}
