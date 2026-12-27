/// What the week itself shows of a party (BUT-2546): its dishes under the
/// middag instead of in Övrigt, and the worst of their verdicts, so a dish
/// that is not drawn on its own still warns.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

/// Whether the week draws [day]'s middag as a party. Not with the switch off,
/// and not under a box, which takes the middag's place: the dishes are then
/// listed in Övrigt, where they are stored.
bool partyShownOn(WeeklyMenuPlan plan, DayOfWeek day, {required bool on}) =>
    on && plan.isPartyOn(day) && !plan.hasBoxAt(day, MealSlot.middag);

/// Whether [entry] is drawn under its party's middag and nowhere else.
bool shownAsCourse(
  WeeklyMenuPlan plan,
  WeeklyMenuPlanEntry entry, {
  required bool on,
}) => entry.course != null && partyShownOn(plan, entry.day, on: on);

/// The dishes the week lists under Övrigt on [day].
List<WeeklyMenuPlanEntry> ovrigtShownOn(
  WeeklyMenuPlan plan,
  DayOfWeek day, {
  required bool on,
}) => [
  for (final e in plan.entriesAt(day, MealSlot.ovrigt))
    if (!shownAsCourse(plan, e, on: on)) e,
];

/// The worst any dish of the party on [day] is. A dish nobody could check is
/// never [PartyDishState.fine].
PartyDishState partyState(WeeklyMenuPlanViewModel vm, DayOfWeek day) {
  final plan = vm.plan;
  if (plan == null) return PartyDishState.unchecked;
  var worst = PartyDishState.fine;
  for (final e in partyDishesOn(plan, day)) {
    final state = partyDishVerdict(vm, e).state;
    if (state.index > worst.index) worst = state;
  }
  return worst;
}
