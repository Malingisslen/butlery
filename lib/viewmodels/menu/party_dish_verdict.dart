/// What a dish of a party (BUT-2546) is to the household and the guests. A
/// dish nobody could check is never [PartyDishState.fine].
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

enum PartyDishState { fine, unchecked, unsafe }

typedef PartyDishVerdict = ({PartyDishState state, Set<String> broken});

/// The guests' needs of [entry]'s meal beside the household's marks, which
/// the week already shows. [PartyDishVerdict.broken] are the needs the dish
/// is known to break; it is empty when only the household's check says no.
PartyDishVerdict partyDishVerdict(
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  final plan = vm.plan;
  if (plan == null) {
    return (state: PartyDishState.unchecked, broken: const {});
  }
  final needs = PartyNeedsVerdict.needsAt(plan, entry.day, entry.meal);
  final recipe = needs.isEmpty ? null : vm.resolveForNavigation(entry.recipeId);
  final states = needs.isEmpty
      ? const <String, PartyNeedState>{}
      : recipe == null
      ? {for (final need in needs) need: PartyNeedState.unchecked}
      : PartyNeedsVerdict.of(plan, entry, recipe);
  final broken = {
    for (final MapEntry(key: need, value: state) in states.entries)
      if (state == PartyNeedState.contains) need,
  };
  if (broken.isNotEmpty || vm.isAllergenUnsafe(entry.id)) {
    return (state: PartyDishState.unsafe, broken: broken);
  }
  if (states.values.contains(PartyNeedState.unchecked) ||
      vm.isAllergenUnchecked(entry.id)) {
    return (state: PartyDishState.unchecked, broken: broken);
  }
  return (state: PartyDishState.fine, broken: broken);
}

/// The main dish and the other dishes of the party on [day], as served.
List<WeeklyMenuPlanEntry> partyDishesOn(WeeklyMenuPlan plan, DayOfWeek day) {
  final extras = plan.partyExtrasOn(day);
  final main = plan.entryAt(day, MealSlot.middag);
  return [
    ...extras.where((e) => e.course == PartyCourse.starter),
    ?main,
    ...extras.where((e) => e.course != PartyCourse.starter),
  ];
}

/// The day's lunch and övrigt, which are no dishes of the party but must be
/// what its guests need too (V-250).
List<WeeklyMenuPlanEntry> otherDishesOn(WeeklyMenuPlan plan, DayOfWeek day) => [
  for (final e in plan.entries)
    if (e.day == day && e.meal != MealSlot.middag) e,
]..sort((a, b) => a.meal.index.compareTo(b.meal.index));

/// Whether "… enligt ingredienslistorna" may be said: there are needs, the
/// party has dishes, and every dish of the day is checked and passes.
bool partyVerifiedFree(WeeklyMenuPlanViewModel vm, DayOfWeek day) {
  final plan = vm.plan;
  if (plan == null || plan.needsOn(day).isEmpty) return false;
  // A box is food this check does not read.
  if (plan.lunchboxes.keys.any((at) => at.day == day)) return false;
  final dishes = partyDishesOn(plan, day);
  return dishes.isNotEmpty &&
      [...dishes, ...otherDishesOn(plan, day)].every(
        (e) => partyDishVerdict(vm, e).state == PartyDishState.fine,
      );
}
