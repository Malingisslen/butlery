// Intention (BUT-2490): on the personal calendar a dish placed by hand on a
// day whose active fixed day demands an allergen it is not trusted FREE of is
// marked; a dish that clears it, a day with no demand, a paused rule and a
// demand that is only taste are not. Marked, never blocked.
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/fixed_day_allergen_marks.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/fake_swap_reader.dart';

Recipe _dish(String id, {TriState? nuts}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'middag');
  if (nuts == null) return base;
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {'fisk'},
        allergenStatus: {'nötter': nuts},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 4, 1),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

WeeklyMenuPlanEntry _entry(String recipeId, {DayOfWeek day = DayOfWeek.mon}) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

RecurringDayRule _rule(String text, {bool paused = false}) => RecurringDayRule(
  day: DayOfWeek.mon,
  meal: MealSlot.middag,
  text: text,
  paused: paused,
);

void main() {
  late Lexicon lexicon;
  setUpAll(() async => lexicon = await const CodeLexiconProvider().load());

  Future<FixedDayAllergenMarks> marks(
    List<RecurringDayRule> rules,
    Map<String, Recipe> recipes, {
    Future<Lexicon> Function()? load,
  }) async {
    var changed = 0;
    final m = FixedDayAllergenMarks(
      rules: () => rules,
      loadLexicon: load ?? () async => lexicon,
      recipeFor: (id) => recipes[id],
      onChanged: () => changed++,
    );
    await Future<void>.delayed(Duration.zero);
    if (load == null) expect(changed, 1, reason: 'redraws once loaded');
    addTearDown(m.dispose);
    return m;
  }

  test('a dish not trusted free of the day allergen is marked', () async {
    final m = await marks(
      [_rule('Fisk, utan nötter')],
      {
        'contains': _dish('contains', nuts: TriState.contains),
        'unknown': _dish('unknown', nuts: TriState.unknown),
        'untagged': _dish('untagged'),
        'free': _dish('free', nuts: TriState.free),
      },
    );
    expect(m.isBroken(_entry('contains')), isTrue);
    expect(m.isBroken(_entry('unknown')), isTrue);
    expect(m.isBroken(_entry('untagged')), isTrue);
    expect(m.isBroken(_entry('free')), isFalse);
  });

  test('a party\'s dessert answers to the fixed day of its middag', () async {
    final m = await marks(
      [_rule('Fisk, utan nötter')],
      {'cake': _dish('cake', nuts: TriState.contains)},
    );
    WeeklyMenuPlanEntry cake({PartyCourse? course}) => WeeklyMenuPlanEntry(
      id: 'e',
      day: DayOfWeek.mon,
      slot: MealSlot.ovrigt,
      recipeId: 'cake',
      recipeTitle: 'cake',
      course: course,
    );
    expect(m.isBroken(cake(course: PartyCourse.dessert)), isTrue);
    expect(m.isBroken(cake()), isFalse, reason: 'an ordinary övrigt dish');
  });

  test('a free dish is marked while a swap on it is not read, and when the '
      'swap brought the allergen, but not when it did not', () async {
    final free = _dish('free', nuts: TriState.free);
    final m = await marks([_rule('utan nötter')], {'free': free});
    final swapped = _entry('free').copyWith(
      variants: [
        EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(free.core.ingredients.first),
          chosen: 'mandelmjölk',
        ),
      ],
    );
    expect(m.isBroken(swapped), isTrue);
    readSwapsAs(const {'nötter': TriState.contains});
    expect(m.isBroken(swapped), isTrue);
    readSwapsAs(const {'nötter': TriState.free});
    expect(m.isBroken(swapped), isFalse);
  });

  test('control: the same dishes on a day with no allergen demand are not '
      'marked, and neither is another day', () async {
    final recipes = {'contains': _dish('contains', nuts: TriState.contains)};
    final taste = await marks([_rule('Fisk')], recipes);
    expect(taste.isBroken(_entry('contains')), isFalse);
    final other = await marks([_rule('Fisk, utan nötter')], recipes);
    expect(other.isBroken(_entry('contains', day: DayOfWeek.tue)), isFalse);
  });

  test('a paused rule demands nothing', () async {
    final m = await marks(
      [_rule('utan nötter', paused: true)],
      {'contains': _dish('contains', nuts: TriState.contains)},
    );
    expect(m.isBroken(_entry('contains')), isFalse);
  });

  test('a dish that is not loaded is not judged', () async {
    final m = await marks([_rule('utan nötter')], {});
    expect(m.isBroken(_entry('gone')), isFalse);
  });

  test('nothing is marked while the lexicon is unread or fails', () async {
    final failing = await marks(
      [_rule('utan nötter')],
      {'contains': _dish('contains', nuts: TriState.contains)},
      load: () async => throw StateError('offline'),
    );
    expect(failing.isBroken(_entry('contains')), isFalse);
  });
}
