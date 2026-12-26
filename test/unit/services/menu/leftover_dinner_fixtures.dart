/// Weeks and dishes for the leftover evening tests (BUT-2540).
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';

/// A Monday.
final leftoverMonday = DateTime(2026, 4, 6);

Recipe leftoverRecipe(String id, String title, {int? portions = 4}) => Recipe(
  core: RecipeCore(
    id: id,
    title: title,
    description: '',
    ingredients: const [],
    instructions: const ['x'],
    mealType: 'Middag',
    portions: portions,
  ),
  type: RecipeType.personal,
);

const oneVariant = EntryVariant(
  ingredientIndex: 0,
  lineHash: 'h',
  chosen: 'margarin',
);

WeeklyMenuPlanEntry middagOf(
  DayOfWeek day,
  String recipeId, {
  List<EntryVariant> variants = const [],
}) => WeeklyMenuPlanEntry(
  id: 'e-${day.name}',
  day: day,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: recipeId,
  variants: variants,
);

BoxSlot middagAt(DayOfWeek day) => (day: day, slot: MealSlot.middag);

Lunchbox eveningFrom(
  DayOfWeek from, {
  int portions = 2,
  LeftoverDinner? dinner = LeftoverDinner.suggested,
}) => Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: from,
  portions: portions,
  dinner: dinner,
);

WeeklyMenuPlan leftoverWeek({
  Map<DayOfWeek, String> middagar = const {},
  List<WeeklyMenuPlanEntry>? entries,
  Map<BoxSlot, Lunchbox> boxes = const {},
  Map<DayOfWeek, int> counts = const {},
  Map<DayOfWeek, List<String>> presence = const {},
  Map<DayOfWeek, List<String>> away = const {},
}) => WeeklyMenuPlan(
  id: 'u_2026-W15',
  userId: 'u',
  weekStartDate: leftoverMonday,
  entries:
      entries ??
      [
        for (final MapEntry(key: day, value: id) in middagar.entries)
          middagOf(day, id),
      ],
  lunchboxes: boxes,
  eaterCounts: {
    for (final e in counts.entries) e.key: {MealSlot.middag: e.value},
  },
  presenceBySlot: {
    for (final e in presence.entries) e.key: {MealSlot.middag: e.value},
  },
  awayBySlot: {
    for (final e in away.entries) e.key: {MealSlot.middag: e.value},
  },
  createdAt: leftoverMonday,
  updatedAt: leftoverMonday,
);

/// Rules over [recipes] with [householdSize] eating where the day says
/// nothing.
LeftoverDinnerRules leftoverRules(
  Map<String, Recipe> recipes, {
  int? householdSize = 2,
  bool Function(Recipe recipe, DayOfWeek day)? safe,
}) => LeftoverDinnerRules(
  recipeFor: (id) => recipes[id],
  eatersAt: (week, day) =>
      LeftoverEaters.at(week, day, householdSize: householdSize),
  isSafeAt: (recipe, _, day) => safe?.call(recipe, day) ?? true,
);
