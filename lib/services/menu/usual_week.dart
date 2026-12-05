/// Lays the usual week (meny-inkop 3d) over a parsed wish: which days get a
/// middag this week, and how many middagar the suggestion makes. Pure: no
/// I/O, no clock.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';

abstract final class UsualWeek {
  /// [parsed] with [ParsedMenuRequest.dinnerDays] set to [usualDinnerDays]
  /// minus the days the wish names off, and its middag count cut to the
  /// middag days left this week, today ([todayWeekday], ISO) included.
  ///
  /// With every day a middag day the request is returned as it was, so
  /// someone who never touches the usual week gets the suggestion they got
  /// before it existed.
  static ParsedMenuRequest apply(
    ParsedMenuRequest parsed,
    Set<int> usualDinnerDays, {
    required int todayWeekday,
  }) {
    final days = usualDinnerDays.difference(parsed.dinnerDaysOff);
    if (days.length >= 7) return parsed;
    final left = days.where((d) => d >= todayWeekday).length;
    return parsed.copyWith(
      dinnerDays: Set.unmodifiable(days),
      slotRequests: [
        for (final slot in parsed.slotRequests)
          if (menuMealKey(slot.mealType) != 'middag')
            slot
          else
            ?_capped(slot, left),
      ],
    );
  }

  /// One middag for each of [dinnerDays] left of the ISO week, today
  /// ([todayWeekday]) included; with none left, one for each day left.
  static int dinnersLeft(Set<int> dinnerDays, {required int todayWeekday}) {
    final daysLeft = DateTime.sunday + 1 - todayWeekday;
    final left = dinnerDays.where((d) => d >= todayWeekday).length;
    return left == 0 ? daysLeft : left;
  }

  /// [parsed] with the usual week's middagar when the wish only changes the
  /// week ("utan nötter", "vi blir 8 på lördag", "max 20 min") and names no
  /// dishes, so it gets that week rather than nothing; they keep the wish's
  /// week-wide time limit. Any other wish is returned as is.
  static ParsedMenuRequest withDinnersIfNoneAsked(
    ParsedMenuRequest parsed,
    Set<int> usualDinnerDays, {
    required int todayWeekday,
  }) {
    if (!parsed.onlyChangesTheWeek) return parsed;
    return parsed.copyWith(
      slotRequests: [
        SlotRequest(
          mealType: 'middag',
          subRequests: [
            RecipeConstraint(
              count: dinnersLeft(usualDinnerDays, todayWeekday: todayWeekday),
              maxTimeMinutes: parsed.weekMaxTimeMinutes,
            ),
          ],
        ),
      ],
    );
  }

  // Cut from the last sub-request back, so "5 middagar varav 2 vegetariska"
  // with three days keeps its two vegetarian dishes.
  static SlotRequest? _capped(SlotRequest slot, int max) {
    if (slot.totalCount <= max) return slot;
    var over = slot.totalCount - max;
    final subs = [...slot.subRequests];
    for (var i = subs.length - 1; i >= 0 && over > 0; i--) {
      final cut = over < subs[i].count ? over : subs[i].count;
      over -= cut;
      final count = subs[i].count - cut;
      if (count == 0) {
        subs.removeAt(i);
      } else {
        subs[i] = subs[i].withCount(count);
      }
    }
    if (subs.isEmpty) return null;
    return SlotRequest(mealType: slot.mealType, subRequests: subs);
  }
}
