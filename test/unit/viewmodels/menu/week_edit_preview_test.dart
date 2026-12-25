// What "Vad vill du ändra?" shows before anything changes (V-53): which
// dishes a swap offers and in what order, the allergen line per dish, the
// strict suggestions, and the "utan X" lists.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_edit_preview.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/week_wish_fixtures.dart';

Recipe _recipe(
  String id, {
  String? title,
  Set<String> tags = const {},
  Map<String, TriState> allergens = const {},
  String mealType = 'Middag',
}) => RecipeFactory.build(id: id, title: title ?? id, mealType: mealType)
    .copyWith(
      tagResult: TagResult(
        tags: tags,
        allergenStatus: allergens,
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    );

const _free = TriState.free;
const _contains = TriState.contains;

final _monday = DateTime(2026, 4, 13);

WeeklyMenuPlanEntry _dish(
  String id,
  DayOfWeek day,
  String recipeId, {
  MealSlot slot = MealSlot.middag,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: recipeId,
);

WeeklyMenuPlan _week(List<WeeklyMenuPlanEntry> entries) => WeeklyMenuPlan(
  id: 'w',
  userId: 'u1',
  weekStartDate: _monday,
  entries: entries,
  eaterCounts: const {
    DayOfWeek.sat: {MealSlot.middag: 4},
  },
  createdAt: _monday,
  updatedAt: _monday,
);

const _milk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

void main() {
  final lasagne = _recipe(
    'lasagne',
    title: 'Lasagne',
    allergens: {'mjölk': _contains},
  );
  final onWed = _recipe(
    'wed-pasta',
    tags: {'pasta-dish'},
    allergens: {'mjölk': _free},
  );
  final week = _week([
    _dish('e-tue', DayOfWeek.tue, 'lasagne'),
    _dish('e-wed', DayOfWeek.wed, 'wed-pasta'),
    _dish('e-fri', DayOfWeek.fri, 'missing'),
  ]);

  WeekEditPreview build(
    WeekEditRequest request,
    List<Recipe> recipes, {
    MealAllergenScope? scope,
    WeeklyMenuPlan? plan,
    WeekWish wish = WeekWish.none,
  }) {
    final byId = {
      for (final r in [...recipes, lasagne, onWed]) r.id: r,
    };
    return WeekEditPreviewer.build(
      request: request,
      plan: plan ?? week,
      recipes: recipes,
      recipeFor: (id) => byId[id],
      scope: scope,
      now: _monday,
      wish: wish,
      random: Random(1),
    );
  }

  const tuesdayPasta = SwapRequest(
    day: DayOfWeek.tue,
    slot: MealSlot.middag,
    want: RecipeConstraint(count: 1, requiredTags: {'pasta-dish'}),
    dishText: 'pasta',
  );

  group('a named dish', () {
    test('"pasta utan lök" offers no pasta with onion in it (BUT-2666)', () {
      Recipe pasta(String id, String row) =>
          wishRecipe(id, tags: {'pasta-dish'}, ingredients: [row]);
      final preview = build(
        const SwapRequest(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          want: RecipeConstraint(
            count: 1,
            requiredTags: {'pasta-dish'},
            excludedTags: {'lök'},
          ),
          dishText: 'pasta utan lök',
        ),
        [pasta('onion', '1 lök'), pasta('plain', '1 paprika')],
      );
      expect(
        (preview as SwapPreview).candidates.map((c) => c.recipe.id),
        ['plain'],
      );
    });

    test('offers at most three, safe ones first, never a dish already in '
        'the week, each with the verdict of that meal', () {
      final milky = _recipe(
        'milky',
        tags: {'pasta-dish'},
        allergens: {'mjölk': _contains},
      );
      final safe1 = _recipe(
        'safe1',
        tags: {'pasta-dish'},
        allergens: {'mjölk': _free},
      );
      final safe2 = _recipe(
        'safe2',
        tags: {'pasta-dish'},
        allergens: {'mjölk': _free},
      );
      final soup = _recipe('soup', tags: {'soppa'});

      final preview = build(
        tuesdayPasta,
        [milky, safe1, onWed, soup, safe2],
        scope: MealAllergenScope(household: _milk),
      );

      expect(preview, isA<SwapPreview>());
      final swap = preview as SwapPreview;
      expect(swap.entry.id, 'e-tue');
      expect(swap.currentTitle, 'Lasagne');
      expect(swap.suggested, isFalse);
      expect(swap.candidates.map((c) => c.recipe.id), [
        'safe1',
        'safe2',
        'milky',
      ]);
      expect(swap.candidates.last.containsAllergens, ['mjölk']);
      expect(swap.candidates.last.warns, isTrue);
      expect(swap.candidates.every((c) => c.judged), isTrue);
    });

    test('the allergen line follows who eats that meal', () {
      final milky = _recipe(
        'milky',
        tags: {'pasta-dish'},
        allergens: {'mjölk': _contains},
      );
      // The person who avoids milk is away on Tuesday's middag.
      final scope = MealAllergenScope(
        household: _milk,
        byMeal: {
          (DayOfWeek.tue, MealSlot.middag): UserAllergenPreferences.none,
        },
      );

      final tuesday = build(tuesdayPasta, [milky], scope: scope);
      final wednesday = build(
        const SwapRequest(
          day: DayOfWeek.wed,
          slot: MealSlot.middag,
          want: RecipeConstraint(count: 1, requiredTags: {'pasta-dish'}),
        ),
        [milky],
        scope: scope,
      );

      expect((tuesday as SwapPreview).candidates.single.warns, isFalse);
      expect((wednesday as SwapPreview).candidates.single.warns, isTrue);
    });

    test('a dish demand like "nötfri" needs a trusted FREE', () {
      final unknownNuts = _recipe('unknown', tags: {'pasta-dish'});
      final nutFree = _recipe(
        'nutfree',
        tags: {'pasta-dish'},
        allergens: {'nötter': _free},
      );

      final preview = build(
        const SwapRequest(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          want: RecipeConstraint(
            count: 1,
            requiredTags: {'pasta-dish'},
            allergenFree: {'nötter'},
          ),
        ),
        [unknownNuts, nutFree],
        scope: MealAllergenScope(household: _milk),
      );

      expect((preview as SwapPreview).candidates.map((c) => c.recipe.id), [
        'nutfree',
      ]);
    });

    test('"något billigare" offers cheap dishes only, and says so when none '
        'is left', () {
      final read =
          WeekEditReader.read(
                'byt tisdagen mot något billigare',
                CodeLexiconProvider.lexicon,
              )!
              as SwapRequest;
      final dear = _recipe('dear');
      final cheap = _recipe('cheap', tags: {'budgetvänlig'});
      final scope = MealAllergenScope(household: _milk);

      expect(
        (build(read, [dear, cheap], scope: scope) as SwapPreview).candidates
            .map((c) => c.recipe.id),
        ['cheap'],
      );
      final none = build(read, [dear], scope: scope) as NoMatchPreview;
      expect(none.dishText, 'något billigare');
    });

    test('an unread word is looked up at the start of the words of the '
        'user\'s own recipe titles', () {
      final stew = _recipe('stew', title: 'Krämig kycklinggryta');
      final soup = _recipe('soup', title: 'Kycklingsoppa');

      final preview = build(
        const SwapRequest(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          unreadWords: ['kycklinggryta'],
          dishText: 'kycklinggryta',
        ),
        [soup, stew],
        scope: MealAllergenScope(household: _milk),
      );

      expect((preview as SwapPreview).candidates.map((c) => c.recipe.id), [
        'stew',
      ]);
    });

    test('without the allergen state in memory the dishes carry no '
        'verdict', () {
      final milky = _recipe(
        'milky',
        tags: {'pasta-dish'},
        allergens: {'mjölk': _contains},
      );

      final preview = build(tuesdayPasta, [milky]);

      final candidate = (preview as SwapPreview).candidates.single;
      expect(candidate.judged, isFalse);
      expect(candidate.warns, isFalse);
    });
  });

  group('no own recipe matches', () {
    test('says so with the dish as typed and suggests at most three, each '
        'judged safe with nothing unchecked', () {
      final recipes = [
        for (var i = 0; i < 5; i++)
          _recipe('safe$i', allergens: {'mjölk': _free}),
        _recipe('unknown'),
        _recipe('milky', allergens: {'mjölk': _contains}),
        _recipe('lunch', mealType: 'Lunch', allergens: {'mjölk': _free}),
      ];

      final preview = build(
        const SwapRequest(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          unreadWords: ['sushi'],
          dishText: 'sushi',
        ),
        recipes,
        scope: MealAllergenScope(household: _milk),
      );

      expect(preview, isA<NoMatchPreview>());
      final none = preview as NoMatchPreview;
      expect(none.dishText, 'sushi');
      expect(none.suggestions, hasLength(3));
      expect(
        none.suggestions.map((c) => c.recipe.id),
        everyElement(startsWith('safe')),
      );
    });

    test('a suggestion keeps the allergen the user asked the dish to be '
        'free of', () {
      final preview = build(
        const SwapRequest(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          want: RecipeConstraint(count: 1, allergenFree: {'nötter'}),
          unreadWords: ['sushi'],
          dishText: 'nötfri sushi',
        ),
        [
          _recipe('nutty', allergens: {'mjölk': _free, 'nötter': _contains}),
          _recipe('plain', allergens: {'mjölk': _free}),
          _recipe('nutfree', allergens: {'mjölk': _free, 'nötter': _free}),
        ],
        scope: MealAllergenScope(household: _milk),
      );

      expect(
        (preview as NoMatchPreview).suggestions.map((c) => c.recipe.id),
        ['nutfree'],
      );
    });
  });

  group('the week\'s wish binds the suggestions (BUT-2628)', () {
    late WeekWish nutFree;
    setUpAll(() async {
      final lexicon = await const CodeLexiconProvider().load();
      nutFree = WeekWish([MenuConstraintParser.parse('utan nötter', lexicon)]);
    });

    test('a dish asked for by kind is not offered with nuts', () {
      final nutty = wishRecipe(
        'nutty',
        title: 'Pasta med cashewnötter',
        nuts: TriState.contains,
        tags: {'pasta-dish'},
      );
      final plain = wishRecipe('plain', tags: {'pasta-dish'});
      final ids = [
        for (final c
            in (build(tuesdayPasta, [nutty, plain], wish: nutFree)
                    as SwapPreview)
                .candidates)
          c.recipe.id,
      ];
      expect(ids, ['plain']);
      expect(
        build(tuesdayPasta, [nutty], wish: nutFree),
        isA<NoMatchPreview>(),
      );
    });

    List<String> suggested(WeekEditPreview preview) => switch (preview) {
      SwapPreview(:final candidates) => [
        for (final c in candidates) c.recipe.id,
      ],
      NoMatchPreview(:final suggestions) => [
        for (final c in suggestions) c.recipe.id,
      ],
      _ => fail('no suggestions: $preview'),
    };

    for (final (name, request) in const [
      ('no dish named', SwapRequest(day: DayOfWeek.tue, slot: MealSlot.middag)),
      (
        'no own recipe matches',
        SwapRequest(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          unreadWords: ['sushi'],
          dishText: 'sushi',
        ),
      ),
    ]) {
      test('$name: the cashew wok is not suggested', () {
        final scope = MealAllergenScope(
          household: UserAllergenPreferences.none,
        );
        final pool = [cashewWok(), safeVeg()];

        expect(
          suggested(build(request, pool, scope: scope)),
          contains('cashew'),
          reason: 'without the wish it is one of the suggestions',
        );
        expect(
          suggested(build(request, pool, scope: scope, wish: nutFree)),
          ['safe'],
        );
      });
    }
  });

  test('a food taken away from the week binds a dish asked for by kind, and '
      'the title counts (BUT-2674)', () {
    const noSalmon = WeekWish([], foods: {'laxen'});
    final salmon = wishRecipe(
      'salmon',
      title: 'Laxpasta',
      tags: {'pasta-dish'},
    );
    final plain = wishRecipe('plain', tags: {'pasta-dish'});

    final swap = build(tuesdayPasta, [salmon, plain], wish: noSalmon);
    expect(
      (swap as SwapPreview).candidates.map((c) => c.recipe.id),
      ['plain'],
    );
    expect(
      build(tuesdayPasta, [salmon], wish: noSalmon),
      isA<NoMatchPreview>(),
    );
  });

  group('no dish named', () {
    test('"byt tisdag" offers the strict suggestions: an unchecked dish '
        'stays out even when the user lets unknown dishes into menus', () {
      final preview = build(
        const SwapRequest(day: DayOfWeek.tue, slot: MealSlot.middag),
        [
          _recipe('safe', allergens: {'mjölk': _free}),
          _recipe('unknown'),
        ],
        scope: MealAllergenScope(
          household: _milk.copyWith(includeUnknownInMenu: true),
        ),
      );

      final swap = preview as SwapPreview;
      expect(swap.suggested, isTrue);
      expect(swap.candidates.map((c) => c.recipe.id), ['safe']);
    });

    test('without the allergen state nothing is suggested', () {
      final preview = build(
        const SwapRequest(day: DayOfWeek.tue, slot: MealSlot.middag),
        [
          _recipe('safe', allergens: {'mjölk': _free}),
        ],
      );

      expect(preview, isA<NoMatchPreview>());
      expect((preview as NoMatchPreview).dishText, isNull);
      expect(preview.suggestions, isEmpty);
    });

    test('a swap the app starts names its dish exactly', () {
      final plan = _week([
        _dish('o1', DayOfWeek.mon, 'lasagne', slot: MealSlot.ovrigt),
        _dish('o2', DayOfWeek.mon, 'wed-pasta', slot: MealSlot.ovrigt),
      ]);

      final preview = build(
        const SwapRequest(
          day: DayOfWeek.mon,
          slot: MealSlot.ovrigt,
          entryId: 'o2',
        ),
        [
          _recipe('safe', allergens: {'mjölk': _free}),
        ],
        scope: MealAllergenScope(household: _milk),
        plan: plan,
      );

      expect((preview as SwapPreview).entry.id, 'o2');
    });
  });

  test('a day without a dish is said so, for a swap and a removal', () {
    for (final request in [
      const SwapRequest(day: DayOfWeek.thu, slot: MealSlot.middag),
      const RemoveRequest(day: DayOfWeek.thu, slot: MealSlot.middag),
    ]) {
      final preview = build(request, const []);
      expect(preview, isA<EmptyDayPreview>());
      expect((preview as EmptyDayPreview).day, DayOfWeek.thu);
    }
  });

  test('a removal names the dish it takes away', () {
    final preview = build(
      const RemoveRequest(day: DayOfWeek.tue, slot: MealSlot.middag),
      const [],
    );

    expect((preview as RemovePreview).entry.id, 'e-tue');
    expect(preview.title, 'Lasagne');
  });

  test('a count shows the stored count before and the new one', () {
    final saturday = build(
      const CountRequest(day: DayOfWeek.sat, slot: MealSlot.middag, count: 6),
      const [],
    );
    final sunday = build(
      const CountRequest(day: DayOfWeek.sun, slot: MealSlot.lunch, count: 3),
      const [],
    );

    expect((saturday as CountPreview).before, 4);
    expect(saturday.after, 6);
    expect(saturday.unchanged, isFalse);
    expect((sunday as CountPreview).before, isNull);
  });

  group('"utan nötter"', () {
    test('lists the dishes that contain it and, apart, those not read as '
        'free of it; a dish whose recipe is not loaded is unchecked', () {
      final nutty = _recipe('nutty', allergens: {'nötter': _contains});
      final unknown = _recipe('unknown');
      final nutFree = _recipe('nutfree', allergens: {'nötter': _free});
      final plan = _week([
        _dish('e-sun', DayOfWeek.sun, 'nutty'),
        _dish('e-mon', DayOfWeek.mon, 'unknown'),
        _dish('e-tue', DayOfWeek.tue, 'nutfree'),
        _dish('e-wed', DayOfWeek.wed, 'gone'),
      ]);

      final preview = build(
        const AvoidRequest({'nötter'}),
        [nutty, unknown, nutFree],
        plan: plan,
      );

      final avoid = preview as AvoidPreview;
      expect(avoid.containing.map((e) => e.id), ['e-sun']);
      expect(avoid.unchecked.map((e) => e.id), ['e-mon', 'e-wed']);
      expect(avoid.allFree, isFalse);
    });

    test('"inga rätter innehåller" only when every dish reads free', () {
      final plan = _week([_dish('e-tue', DayOfWeek.tue, 'nutfree')]);

      final preview = build(
        const AvoidRequest({'nötter'}),
        [
          _recipe('nutfree', allergens: {'nötter': _free}),
        ],
        plan: plan,
      );

      expect((preview as AvoidPreview).allFree, isTrue);
    });

    test('a free dish is unchecked while a swap on it is not read', () {
      final nutFree = _recipe('nutfree', allergens: {'nötter': _free});
      final dish = _dish('e-tue', DayOfWeek.tue, 'nutfree').copyWith(
        variants: [
          EntryVariant(
            kind: EntryVariantKind.swap,
            ingredientIndex: 0,
            lineHash: LineChoices.hashOf(nutFree.core.ingredients.first),
            chosen: 'mandelmjölk',
          ),
        ],
      );
      final avoid =
          build(
                const AvoidRequest({'nötter'}),
                [nutFree],
                plan: _week([dish]),
              )
              as AvoidPreview;
      expect(avoid.unchecked.map((e) => e.id), ['e-tue']);
      expect(avoid.allFree, isFalse);
    });
  });

  group('a food that is no allergen, or one day (BUT-2666)', () {
    final onion = wishRecipe('onion', ingredients: ['2 gula lökar']);
    final titled = wishRecipe('titled', title: 'Tomatsoppa');
    final garlic = wishRecipe('garlic', ingredients: ['1 vitlök']);
    final bare = wishRecipe('bare', ingredients: const []);
    final plan = _week([
      _dish('e-mon', DayOfWeek.mon, 'onion'),
      _dish('e-tue', DayOfWeek.tue, 'titled'),
      _dish('e-wed', DayOfWeek.wed, 'garlic'),
      _dish('e-thu', DayOfWeek.thu, 'bare'),
      _dish('e-fri', DayOfWeek.fri, 'gone'),
      _dish('e-fri-lunch', DayOfWeek.fri, 'onion', slot: MealSlot.lunch),
    ]);
    AvoidPreview avoid(AvoidRequest request) =>
        build(request, [onion, titled, garlic, bare], plan: plan)
            as AvoidPreview;

    test('"ta bort löken" finds the onion in rows and titles, in any form; a '
        'dish with nothing to look in is unchecked', () {
      final all = avoid(const AvoidRequest({}, words: {'löken'}));
      expect(all.containing.map((e) => e.id), [
        'e-mon',
        'e-fri-lunch',
      ]);
      expect(all.unchecked.map((e) => e.id), ['e-thu', 'e-fri']);
      final soup = avoid(const AvoidRequest({}, words: {'soppan'}));
      expect(soup.containing.map((e) => e.id), ['e-tue']);
    });

    test('a named day or meal leaves the rest of the week alone', () {
      final friday = avoid(
        const AvoidRequest({}, words: {'lök'}, day: DayOfWeek.fri),
      );
      expect(friday.containing.map((e) => e.id), ['e-fri-lunch']);
      expect(friday.unchecked.map((e) => e.id), ['e-fri']);
      final lunch = avoid(
        const AvoidRequest(
          {},
          words: {'lök'},
          day: DayOfWeek.fri,
          meal: MealSlot.lunch,
        ),
      );
      expect(lunch.unchecked, isEmpty);
    });

    test('a dish is found by its tag, though no text in it says so', () {
      final tagged = wishRecipe('fredagsmys', tags: {'taco'});
      final list =
          build(
                const AvoidRequest({}, words: {'tacos'}, tags: {'taco'}),
                [tagged],
                plan: _week([_dish('e-mon', DayOfWeek.mon, 'fredagsmys')]),
              )
              as AvoidPreview;
      expect(list.containing.map((e) => e.id), ['e-mon']);
    });

    test('what takes its place holds nothing of what goes', () {
      final preview =
          build(
                SwapRequest(
                  day: DayOfWeek.mon,
                  slot: MealSlot.middag,
                  want: const AvoidRequest({}, words: {'löken'}).wantInstead,
                ),
                [
                  wishRecipe('more-onion', ingredients: ['1 gul lök']),
                  wishRecipe('plain'),
                ],
                plan: plan,
                scope: MealAllergenScope(
                  household: UserAllergenPreferences.none,
                ),
              )
              as SwapPreview;
      expect(preview.candidates.map((c) => c.recipe.id), ['plain']);
    });

    test('a day without a dish says so', () {
      expect(
        build(
          const AvoidRequest({}, words: {'lök'}, day: DayOfWeek.sun),
          [onion],
          plan: plan,
        ),
        isA<EmptyDayPreview>(),
      );
    });

    test('"byt tisdag till något utan lök" offers strict suggestions, since '
        'it names no dish', () {
      final preview = build(
        const SwapRequest(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          want: RecipeConstraint(count: 1, excludedTags: {'löken'}),
          dishText: 'något utan löken',
        ),
        [onion, wishRecipe('plain')],
        plan: plan,
        scope: MealAllergenScope(household: UserAllergenPreferences.none),
      );
      final swap = preview as SwapPreview;
      expect(swap.suggested, isTrue);
      expect(swap.candidates.map((c) => c.recipe.id), ['plain']);
    });
  });

  test('a question, one-at-a-time and not understood pass through', () {
    const doubt = AllergyDoubt(phrase: 'utan nötfritt', suggestedAllergen: 'x');
    expect(
      (build(const AllergyQuestion(doubt), const []) as QuestionPreview).doubt,
      same(doubt),
    );
    expect(build(const OneAtATime(), const []), isA<OneAtATimePreview>());
    expect(build(const NotUnderstood(), const []), isA<NotUnderstoodPreview>());
  });
}
