/// Weeks with a party (BUT-2546) for the party tests.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';

import 'week_wish_fixtures.dart';

/// A Monday far ahead: a need ends when its day has passed, so a test on a
/// week near today would change its answer with the calendar.
final partyMonday = DateTime(2099, 1, 5);

const nutFree = {'nötter'};

WeeklyMenuPlanEntry partyDish(
  String id,
  DayOfWeek day, {
  MealSlot slot = MealSlot.middag,
  String? recipeId,
  PartyCourse? course,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: course == null ? slot : MealSlot.ovrigt,
  recipeId: recipeId ?? id,
  recipeTitle: recipeId ?? id,
  course: course,
);

WeeklyMenuPlan partyWeek({
  List<WeeklyMenuPlanEntry> entries = const [],
  WeekParties? parties,
  Map<DayOfWeek, int> counts = const {},
  DateTime? monday,
  String? householdId,
  String? revId,
}) => WeeklyMenuPlan(
  id: 'u_2099-W02',
  userId: householdId ?? 'u',
  weekStartDate: monday ?? partyMonday,
  entries: entries,
  parties: parties,
  eaterCounts: {
    for (final e in counts.entries) e.key: {MealSlot.middag: e.value},
  },
  householdId: householdId,
  revId: revId,
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

/// Saturday: a party for eight with a starter, a main dish and a dessert.
WeeklyMenuPlan saturdayParty({
  Set<String> needs = const {},
  String starter = 'soup',
  String main = 'roast',
  String dessert = 'cake',
}) => partyWeek(
  entries: [
    partyDish('e-main', DayOfWeek.sat, recipeId: main),
    partyDish(
      'e-starter',
      DayOfWeek.sat,
      recipeId: starter,
      course: PartyCourse.starter,
    ),
    partyDish(
      'e-dessert',
      DayOfWeek.sat,
      recipeId: dessert,
      course: PartyCourse.dessert,
    ),
  ],
  parties: {DayOfWeek.sat: needs},
  counts: {DayOfWeek.sat: 8},
);

/// Contains nuts; fine for a household that tracks nothing.
final nutDish = wishRecipe('nut', nuts: TriState.contains);

/// Nobody has read its nuts.
final unknownDish = wishRecipe('unknown', nuts: TriState.unknown);

final safeDish = wishRecipe('safe');
