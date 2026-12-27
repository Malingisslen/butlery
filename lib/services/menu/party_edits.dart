// lib/services/menu/party_edits.dart

import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Making, filling and ending a party (BUT-2546). Pure, and each returns the
/// week itself when it changed nothing. What a move does to a party is in
/// [WeeklyMenuPlanParties], so that every way of moving a dish does the same.
abstract final class PartyEdits {
  /// [plan] with a party on [day] for [count], which is always stored: without
  /// it the portions would follow who is ticked. The middag already there is
  /// the main dish. Refused when the middag is a box or leftovers.
  static WeeklyMenuPlan make(
    WeeklyMenuPlan plan, {
    required DayOfWeek day,
    required int count,
  }) {
    if (plan.hasBoxAt(day, MealSlot.middag) || !isValidEaterCount(count)) {
      return plan;
    }
    if (plan.isPartyOn(day) &&
        plan.eaterCountFor(day, MealSlot.middag) == count) {
      return plan;
    }
    return plan.copyWith(
      parties: {...?plan.parties, day: plan.storedNeedsOn(day)},
      eaterCounts: withSlotCount(
        plan.eaterCounts,
        day,
        MealSlot.middag,
        count,
      ),
    );
  }

  /// [plan] where the food on [day] must be [needs]. A key the app does not
  /// know is neither added nor taken away.
  static WeeklyMenuPlan withNeeds(
    WeeklyMenuPlan plan, {
    required DayOfWeek day,
    required Set<String> needs,
  }) {
    if (!plan.isPartyOn(day)) return plan;
    return plan.copyWith(
      parties: {
        ...plan.parties!,
        day: {
          ...needs.intersection(PartyNeeds.keys),
          ...plan.storedNeedsOn(day).difference(PartyNeeds.keys),
        },
      },
    );
  }

  /// [dish], a new entry, as [course] of the party on [day]. There is one
  /// starter and one dessert, so a new one takes the place of the old; sides
  /// are added. Refused without a party, past [kMaxPartyExtras] and for a
  /// recipe the party already has.
  static WeeklyMenuPlan addCourse(
    WeeklyMenuPlan plan, {
    required DayOfWeek day,
    required PartyCourse course,
    required WeeklyMenuPlanEntry dish,
  }) {
    if (!plan.isPartyOn(day)) return plan;
    final extras = plan.partyExtrasOn(day);
    final replaced = {
      if (course != PartyCourse.side)
        for (final e in extras)
          if (e.course == course) e.id,
    };
    if (extras.length - replaced.length >= kMaxPartyExtras) return plan;
    final main = plan.entryAt(day, MealSlot.middag);
    if ([...extras, ?main].any((e) => e.recipeId == dish.recipeId)) return plan;
    return plan.copyWith(
      entries: [
        for (final e in plan.entries)
          if (!replaced.contains(e.id)) e,
        dish.copyWith(day: day, slot: MealSlot.ovrigt).withCourse(course),
      ],
    );
  }

  /// Ångra for a party that ended: the party on [day] as [before] had it, on
  /// [plan] as it is now. A dish that stands in the week again or since is
  /// left where it is. Refused when [day] is a party already or its middag is
  /// a box.
  static WeeklyMenuPlan restore(
    WeeklyMenuPlan plan, {
    required WeeklyMenuPlan before,
    required DayOfWeek day,
  }) {
    if (!before.isPartyOn(day) ||
        plan.isPartyOn(day) ||
        plan.hasBoxAt(day, MealSlot.middag)) {
      return plan;
    }
    final here = {for (final e in plan.entries) e.id};
    return plan.copyWith(
      entries: [
        ...plan.entries,
        for (final e in before.partyExtrasOn(day))
          if (!here.contains(e.id)) e,
      ],
      parties: {...?plan.parties, day: before.storedNeedsOn(day)},
      eaterCounts: withSlotCount(
        plan.eaterCounts,
        day,
        MealSlot.middag,
        before.eaterCountFor(day, MealSlot.middag) ??
            plan.eaterCountFor(day, MealSlot.middag),
      ),
    );
  }

  /// [entry] as it can go back into [plan]: an ordinary dish when the party it
  /// belonged to is gone or has another dish in its part.
  static WeeklyMenuPlanEntry fitted(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
  ) {
    final course = entry.course;
    if (course == null) return entry;
    final extras = plan.partyExtrasOn(entry.day);
    final fits =
        plan.isPartyOn(entry.day) &&
        extras.length < kMaxPartyExtras &&
        (course == PartyCourse.side || !extras.any((e) => e.course == course));
    return fits ? entry : entry.withCourse(null);
  }
}
