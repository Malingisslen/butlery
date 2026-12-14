/// BUT-2483 D3: the choices a path that holds no allergen scope ("Lägg i
/// menyn", the multi-select, copying a week) puts on a dish on the person's
/// own week: made against what the person's own profile avoids, never on a
/// household week, never past the week's cap.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/own_week_choices.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/factories/recipe_factory.dart';
import 'entry_choice_fixtures.dart';

const _sojaLine = '1 msk soja eller kokosaminos';

/// Soy is outside the common-allergen floor, so only the profile can make
/// the app choose on this line.
Recipe _sojaOrAminos() {
  final base = RecipeFactory.build(
    id: 'wok',
    title: 'wok',
    mealType: 'middag',
    ingredients: const [_sojaLine, '200 g ris'],
  );
  return base.copyWith(
    tagResult: TagResult(
      tags: const {},
      allergenStatus: const {'soja': TriState.contains},
      dietaryStatus: const {},
      coverage: 1.0,
      generatedAt: DateTime(2026, 12, 9),
      generatorVersion: kTagGeneratorVersion,
      lineChoices: LineChoices(
        lines: [
          ChoosableLine(
            index: 0,
            hash: LineChoices.hashOf(_sojaLine),
            alternatives: const [
              LineAlternative(
                name: 'soja',
                allergens: {'soja'},
                diets: {},
                known: true,
              ),
              LineAlternative(
                name: 'kokosaminos',
                allergens: {},
                diets: {},
                known: true,
              ),
            ],
          ),
        ],
        freeAllergens: const {'soja'},
        freeDiets: const {},
      ),
    ),
  );
}

UserProfile _profile({
  Set<String> allergens = const {},
  Set<String> diets = const {},
}) => UserProfile(
  uid: 'u',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
  allergenPreferences: UserAllergenPreferences(
    trackedAllergens: allergens,
    trackedDietary: diets,
  ),
  settingsMerged: true,
);

/// A profile whose settings were never read: what it avoids is unknown.
UserProfile _unreadProfile() => UserProfile(
  uid: 'u',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
);

WeeklyMenuPlanEntry _entry(
  String id,
  String recipeId, {
  List<EntryVariant> variants = const [],
}) => WeeklyMenuPlanEntry(
  id: id,
  day: DayOfWeek.mon,
  slot: MealSlot.ovrigt,
  recipeId: recipeId,
  recipeTitle: recipeId,
  variants: variants,
);

WeeklyMenuPlan _week(List<WeeklyMenuPlanEntry> entries, {String? household}) =>
    WeeklyMenuPlan(
      id: 'u_2026-W50',
      userId: 'u',
      weekStartDate: DateTime(2026, 12, 7),
      entries: entries,
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
      householdId: household,
    );

/// A dish already on the week holding all [kMaxWeekVariants] rows.
WeeklyMenuPlanEntry _fullDish() => _entry(
  'full',
  'other',
  variants: [
    for (var i = 0; i < kMaxWeekVariants; i++)
      EntryVariant(
        ingredientIndex: i,
        lineHash: LineChoices.hashOf(smorEllerMargarin),
        chosen: 'margarin',
        reasonKey: 'mjölk',
        auto: true,
      ),
  ],
);

void main() {
  final kaka = butterOrMargarine();
  final wok = _sojaOrAminos();

  WeeklyMenuPlan apply(
    WeeklyMenuPlan next, {
    WeeklyMenuPlan? previous,
    UserProfile? profile,
    List<Recipe> recipes = const [],
    Recipe? Function(String)? recipeById,
  }) => OwnWeekChoices.apply(
    next,
    previous: previous ?? _week(const []),
    profile: profile ?? _profile(allergens: {'mjölk'}),
    recipes: recipes,
    recipeById: recipeById,
  );

  test('a dish new on the own week gets the alternative free of what the '
      'profile avoids', () {
    final next = _week([_entry('e1', 'wok')]);

    final chosen = apply(
      next,
      profile: _profile(allergens: {'soja'}),
      recipes: [wok],
    );

    final variant = chosen.entries.single.variants.single;
    expect(variant.chosen, 'kokosaminos');
    expect(variant.reasonKey, 'soja');
  });

  test('the same dish gets no choice when the profile does not avoid soy, '
      'so the choice follows the profile', () {
    final chosen = apply(
      _week([_entry('e1', 'wok')]),
      profile: _profile(),
      recipes: [wok],
    );

    expect(chosen.entries.single.variants, isEmpty);
  });

  test('a profile that avoids nothing gets no choice, so the recipe is '
      'cooked as written', () {
    final chosen = apply(
      _week([_entry('e1', 'kaka')]),
      profile: _profile(),
      recipes: [kaka],
    );

    expect(chosen.entries.single.variants, isEmpty);
  });

  test('a diet the profile keeps is chosen for, with the diet as the '
      'reason', () {
    final chosen = apply(
      _week([_entry('e1', 'kaka')]),
      profile: _profile(diets: {'vegansk'}),
      recipes: [kaka],
    );

    final variant = chosen.entries.single.variants.single;
    expect(variant.chosen, 'margarin');
    expect(variant.reasonKey, 'vegansk');
  });

  test('a profile whose settings were not read is chosen for with the '
      'common-allergen floor', () {
    final chosen = apply(
      _week([_entry('e1', 'kaka')]),
      profile: _unreadProfile(),
      recipes: [kaka],
    );

    final variant = chosen.entries.single.variants.single;
    expect(variant.chosen, 'margarin');
    expect(variant.reasonKey, 'mjölk');
  });

  test('a household week gets no choice', () {
    final next = _week([_entry('e1', 'kaka')], household: 'h1');

    final chosen = apply(next, recipes: [kaka]);

    expect(identical(chosen, next), isTrue);
    expect(chosen.entries.single.variants, isEmpty);
  });

  test('a week whose cap is full gets no choice on the new dish', () {
    final full = _fullDish();
    final next = _week([full, _entry('e1', 'kaka')]);

    final chosen = apply(
      next,
      previous: _week([full]),
      recipes: [kaka],
    );

    expect(chosen.entries.last.variants, isEmpty);
    expect(chosen.entries.first.variants, hasLength(kMaxWeekVariants));
  });

  test('a dish that stood on the week before gets no new choice', () {
    final dish = _entry('e1', 'kaka');

    final chosen = apply(
      _week([dish]),
      previous: _week([dish]),
      recipes: [kaka],
    );

    expect(chosen.entries.single.variants, isEmpty);
  });

  test('a recipe not handed in is looked up from memory; one found nowhere '
      'gets no choice', () {
    final next = _week([_entry('e1', 'kaka'), _entry('e2', 'gone')]);

    final chosen = apply(
      next,
      recipeById: (id) => id == 'kaka' ? kaka : null,
    );

    expect(chosen.entries.first.variants.single.chosen, 'margarin');
    expect(chosen.entries.last.variants, isEmpty);
  });
}
