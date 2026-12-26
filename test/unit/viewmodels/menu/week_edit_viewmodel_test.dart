// claude:large-file-ok — one suite for WeekEditViewModel: every group shares the mocked week set up in main().
/// The "Vad vill du ändra?" field's state (V-53): a sentence becomes a
/// preview and nothing is written until apply; apply and Ångra go through
/// the week view model's own writes. The service is mocked for its I/O
/// only; the plan edits run through the real `WeeklyMenuPlanService`.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

Recipe _recipe(
  String id, {
  Set<String> tags = const {},
  Map<String, TriState> allergens = const {},
  Map<String, TriState> diets = const {},
}) => RecipeFactory.build(id: id, title: id, mealType: 'Middag').copyWith(
  tagResult: TagResult(
    tags: tags,
    allergenStatus: allergens,
    dietaryStatus: diets,
    coverage: 1.0,
    generatedAt: DateTime(2026),
    generatorVersion: kTagGeneratorVersion,
  ),
);

WeeklyMenuPlanEntry _dish(String id, DayOfWeek day, String recipeId) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

WeeklyMenuPlan _week(
  List<WeeklyMenuPlanEntry> entries, {
  DateTime? start,
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', start ?? _monday),
  userId: 'u1',
  weekStartDate: start ?? _monday,
  entries: entries,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
);

class _Reads implements SwapReader {
  const _Reads(this.result);

  final TagResult result;

  @override
  Future<void> ready(Recipe recipe, Map<int, String> swaps) async {}

  @override
  SwapReading? readingFor(Recipe recipe, Map<int, String> swaps) => SwapReading(
    rows: recipe.core.ingredients,
    result: result,
    settled: true,
  );
}

void main() {
  final real = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );
  final nutty = _recipe('Lasagne', allergens: {'nötter': TriState.contains});
  final unchecked = _recipe('Tacos');
  final pasta = _recipe(
    'Laxpasta',
    tags: {'pasta-dish'},
    allergens: {'nötter': TriState.free},
  );
  final nutFree1 = _recipe('Soppa', allergens: {'nötter': TriState.free});
  final nutFree2 = _recipe('Gryta', allergens: {'nötter': TriState.free});
  late List<Recipe> library;

  late _MockService service;
  late _MockShopping shopping;
  late List<WeeklyMenuPlan> saved;
  late WeeklyMenuPlanViewModel week;
  late WeekEditViewModel field;
  late WeekWishes wishes;
  MealAllergenScope? scope;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(_dish('fallback', DayOfWeek.mon, 'x'));
    registerFallbackValue(<BoxSlot, Lunchbox>{});
    registerFallbackValue(DateTime(2026));
  });

  setUp(() {
    library = [nutty, unchecked, pasta, nutFree1, nutFree2];
    SharedPreferences.setMockInitialValues({});
    wishes = WeekWishes(
      currentUserId: () => 'u1',
      loadLexicon: () => const CodeLexiconProvider().load(),
    );
    service = _MockService();
    shopping = _MockShopping();
    final recipes = _MockRecipes();
    saved = [];
    scope = MealAllergenScope(household: UserAllergenPreferences.none);
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(() => shopping.weekHasList(any())).thenReturn(false);
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer((inv) {
      final id = inv.positionalArguments.first as String;
      return library.where((r) => r.id == id).firstOrNull;
    });
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    when(
      () => service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
        variants: any(named: 'variants'),
      ),
    ).thenAnswer(
      (inv) => real.replaceEntryRecipe(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: inv.namedArguments[#entryId] as String,
        recipeId: inv.namedArguments[#recipeId] as String,
        recipeTitle: inv.namedArguments[#recipeTitle] as String,
        recipeImageUrl: inv.namedArguments[#recipeImageUrl] as String?,
        variants: inv.namedArguments[#variants] as List<EntryVariant>,
      ),
    );
    when(
      () => service.removeEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer(
      (inv) => real.removeEntry(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: inv.namedArguments[#entryId] as String,
      ),
    );
    when(
      () => service.restoreEntry(
        plan: any(named: 'plan'),
        entry: any(named: 'entry'),
        lunchboxes: any(named: 'lunchboxes'),
      ),
    ).thenAnswer(
      (inv) => real.restoreEntry(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        entry: inv.namedArguments[#entry] as WeeklyMenuPlanEntry,
        lunchboxes: inv.namedArguments[#lunchboxes] as Map<BoxSlot, Lunchbox>,
      ),
    );
    week = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: shopping,
    );
    field = WeekEditViewModel(
      week: week,
      loadLexicon: () => const CodeLexiconProvider().load(),
      recipes: () => library,
      scope: () => scope,
      random: Random.new,
      wishes: wishes,
    );
  });

  tearDown(() {
    field.dispose();
    week.dispose();
  });

  Future<void> load(WeeklyMenuPlan plan) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    await week.loadWeek(_monday);
  }

  final standard = _week([
    _dish('e-tue', DayOfWeek.tue, 'Lasagne'),
    _dish('e-wed', DayOfWeek.wed, 'Tacos'),
  ]);

  test('a swap is shown first and written only on apply; Ångra puts the '
      'old dish back', () async {
    await load(standard);

    await field.submit('byt tisdag till pasta');

    final preview = field.preview as SwapPreview;
    expect(preview.entry.id, 'e-tue');
    expect(field.selectedCandidate!.recipe.id, 'Laxpasta');
    expect(field.needsManualAddCheck, isFalse);
    expect(saved, isEmpty, reason: 'nothing changes before the tap');

    final applied = await field.apply();

    expect(applied, isA<SwapApplied>());
    expect(saved.single.entries.first.recipeId, 'Laxpasta');
    expect(field.preview, isNull);
    expect(applied!.leftAsIs(week.plan!), isTrue);

    expect(await field.undo(applied), isTrue);
    expect(saved.last.entries.first.recipeId, 'Lasagne');
  });

  test(
    'Ångra of a swap brings the old dish back with its swapped rows',
    () async {
      const swap = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: 'h',
        chosen: '2 dl havregrädde',
      );
      await load(
        _week([
          _dish(
            'e-tue',
            DayOfWeek.tue,
            'Lasagne',
          ).copyWith(variants: const [swap]),
        ]),
      );
      await field.submit('byt tisdag till pasta');

      final applied = await field.apply();
      expect(saved.last.entries.single.variants, isEmpty, reason: 'premise');
      await field.undo(applied!);

      expect(saved.last.entries.single.variants, const [swap]);
    },
  );

  test(
    'without the allergen state a swap needs the manual-add check',
    () async {
      scope = null;
      await load(standard);

      await field.submit('byt tisdag till pasta');

      expect(field.needsManualAddCheck, isTrue);
    },
  );

  test('a removal and its Ångra', () async {
    await load(standard);
    await field.submit('ta bort onsdag');
    expect(field.preview, isA<RemovePreview>());

    final applied = await field.apply();

    expect(applied, isA<RemoveApplied>());
    expect(saved.single.entries.map((e) => e.id), ['e-tue']);
    expect(await field.undo(applied!), isTrue);
    expect(
      saved.last.entries.map((e) => e.id),
      containsAll(['e-tue', 'e-wed']),
    );
  });

  test('a count and its Ångra back to following the ticked members', () async {
    await load(standard);
    await field.submit('vi blir 6 på lördag');
    expect((field.preview as CountPreview).before, isNull);

    final applied = await field.apply() as CountApplied;

    expect(applied.before, isNull);
    expect(saved.single.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 6);
    expect(applied.old, isNull);
    expect(await field.undo(applied), isTrue);
    expect(saved.last.eaterCountFor(DayOfWeek.sat, MealSlot.middag), isNull);
  });

  group('"utan nötfritt"', () {
    test('asks first; "Ja" swaps the dish with nuts, then the unchecked '
        'one, one at a time', () async {
      await load(standard);

      await field.submit('utan nötfritt');
      expect(
        (field.preview as QuestionPreview).doubt.suggestedAllergen,
        'nötter',
      );
      expect(saved, isEmpty);

      field.answerQuestion(yes: true);
      var swap = field.preview as SwapPreview;
      expect(swap.entry.id, 'e-tue');
      expect(swap.suggested, isTrue);
      expect(field.avoidQueue!.position, 1);
      expect(field.avoidQueue!.total, 2);
      expect(field.avoidQueue!.list.containing.map((e) => e.id), ['e-tue']);
      expect(field.avoidQueue!.list.unchecked.map((e) => e.id), ['e-wed']);
      final picked = field.selectedCandidate!.recipe.id;
      expect(['Laxpasta', 'Soppa', 'Gryta'], contains(picked));

      expect(await field.apply(), isA<SwapApplied>());
      swap = field.preview as SwapPreview;
      expect(swap.entry.id, 'e-wed');
      expect(field.avoidQueue!.position, 2);
      expect(
        swap.candidates.map((c) => c.recipe.id),
        isNot(contains(picked)),
        reason: 'a dish already in the week is not offered again',
      );

      field.skipQueued();
      final done = field.preview as AvoidPreview;
      expect(done.containing, isEmpty);
      expect(done.unchecked.map((e) => e.id), ['e-wed']);
      expect(field.avoidQueue, isNull);
    });

    test('"Nej" says the app did not understand', () async {
      await load(standard);
      await field.submit('utan nötfritt');

      field.answerQuestion(yes: false);

      expect(field.preview, isA<NotUnderstoodPreview>());
    });
  });

  group('"byt tisdag till vegna"', () {
    setUp(() async {
      library.addAll([
        _recipe('Köttgryta', diets: const {'vegansk': TriState.contains}),
        _recipe('Linsgryta', diets: const {'vegansk': TriState.free}),
      ]);
      await load(standard);
      await field.submit('byt tisdag till vegna');
    });

    test('asks about the diet and writes nothing', () {
      expect(
        (field.preview as QuestionPreview).doubt.suggestedDiet,
        'veganskt',
      );
      expect(saved, isEmpty);
    });

    test('"Ja" offers only dishes known to be vegan', () async {
      field.answerQuestion(yes: true);
      await pumpEventQueue();

      final swap = field.preview as SwapPreview;
      expect(swap.entry.id, 'e-tue');
      expect(swap.candidates.map((c) => c.recipe.id), ['Linsgryta']);
      expect(saved, isEmpty);
    });

    test('"Nej" says the app did not understand', () {
      field.answerQuestion(yes: false);
      expect(field.preview, isA<NotUnderstoodPreview>());
    });
  });

  group('a food taken away (BUT-2666)', () {
    test('"ta bort nötterna" swaps the dish with nuts first', () async {
      await load(standard);
      await field.submit('ta bort nötterna');

      expect((field.preview as SwapPreview).entry.id, 'e-tue');
      expect(field.avoidQueue!.total, 2);
      expect(saved, isEmpty, reason: 'nothing changes before the tap');
    });

    test(
      '"byt ut nötterna mot pasta" offers pasta, and none with nuts',
      () async {
        await load(standard);
        await field.submit('byt ut nötterna mot pasta');

        final swap = field.preview as SwapPreview;
        expect(swap.entry.id, 'e-tue');
        expect(swap.candidates.map((c) => c.recipe.id), ['Laxpasta']);
      },
    );

    for (final text in [
      'inga nötter på onsdag',
      'utan nötter på onsdag',
      'ta bort nötterna på onsdag',
    ]) {
      test('"$text" shows every dish with nuts, whatever its day, and holds '
          'for later swaps', () async {
        await load(standard);
        await field.submit(text);

        expect((field.preview as SwapPreview).entry.id, 'e-tue');
        expect(field.avoidQueue!.total, 2);
        expect((await wishes.of(_monday)).keepsOut(nutty), isFalse);
      });
    }

    test('a day without a dish says so', () async {
      await load(standard);
      await field.submit('ta bort löken på söndag');

      expect(field.preview, isA<EmptyDayPreview>());
      expect(field.avoidQueue, isNull);
    });

    test('only an allergen becomes a wish for the week', () async {
      await load(standard);
      await field.submit('ta bort nötterna och löken');

      final onion = _recipe(
        'Lökpaj',
        allergens: {'nötter': TriState.free},
      ).copyWith(ingredients: ['1 gul lök']);
      final wish = await wishes.of(_monday);
      expect(wish.keepsOut(nutty), isFalse);
      expect(wish.keepsOut(onion), isTrue);
    });

    test('foods that are no allergen never push "utan nötter" out', () async {
      await load(standard);
      await field.submit('utan nötter');
      for (final food in [
        'löken', 'pastan', 'riset', 'korven', 'svampen', 'potatisen', //
        'kycklingen', 'tacos',
      ]) {
        await field.submit('ta bort $food');
        expect(field.preview, isNot(isA<NotUnderstoodPreview>()), reason: food);
      }

      final wish = await wishes.of(_monday);
      expect(wish.requests, hasLength(1));
      expect(wish.keepsOut(nutty), isFalse);
    });
  });

  group('a swap that also says something of the week (BUT-2674)', () {
    const both = 'byt tisdag till pasta, vi tål inte nötter';

    test('the dishes with nuts come first, the day named last and once, and '
        'the week remembers', () async {
      await load(
        _week([
          _dish('e-tue', DayOfWeek.tue, 'Lasagne'),
          _dish('e-wed', DayOfWeek.wed, 'Tacos'),
          _dish('e-thu', DayOfWeek.thu, 'Lasagne'),
        ]),
      );
      await field.submit(both);

      final shown = <String>[];
      for (var i = 1; i <= 3; i++) {
        shown.add((field.preview as SwapPreview).entry.id);
        expect(field.avoidQueue!.position, i);
        expect(field.avoidQueue!.total, 3);
        if (i < 3) field.skipQueued();
      }

      expect(shown, ['e-thu', 'e-wed', 'e-tue']);
      final pastas = (field.preview as SwapPreview).candidates;
      expect(pastas.map((c) => c.recipe.id), ['Laxpasta']);
      expect(saved, isEmpty, reason: 'nothing changes before the tap');
      expect((await wishes.of(_monday)).keepsOut(nutty), isFalse);

      await field.apply();
      expect(saved.single.entries.first.recipeId, 'Laxpasta');
    });

    test('a food with no allergen of its own is kept out of the pasta and '
        'remembered', () async {
      final tomato = _recipe('Tomatpasta', tags: {'pasta-dish'});
      library.add(tomato);
      addTearDown(() => library.remove(tomato));
      await load(_week([_dish('e-tue', DayOfWeek.tue, 'Lasagne')]));

      await field.submit('byt tisdag till pasta, vi tål inte lax');
      while (field.avoidQueue!.position < field.avoidQueue!.total) {
        field.skipQueued();
      }

      final pastas = (field.preview as SwapPreview).candidates;
      expect(pastas.map((c) => c.recipe.id), ['Tomatpasta']);
      expect((await wishes.of(_monday)).foods, {'lax'});
    });

    test('passing the day named by says its dish still has nuts', () async {
      await load(standard);
      await field.submit(both);
      field
        ..skipQueued()
        ..skipQueued();

      final done = field.preview as AvoidPreview;
      expect(done.containing.map((e) => e.id), ['e-tue']);
      expect(field.avoidQueue, isNull);
    });

    test('a day without a dish is said after the list', () async {
      await load(_week([_dish('e-wed', DayOfWeek.wed, 'Lasagne')]));
      await field.submit(both);
      expect((field.preview as SwapPreview).entry.id, 'e-wed');

      field.skipQueued();

      expect(field.preview, isA<EmptyDayPreview>());
      expect(field.avoidQueue, isNull);
    });

    test('the name of an own recipe is one dish, and nothing is '
        'remembered', () async {
      final named = _recipe(
        'Pasta, nötfri',
        allergens: {'nötter': TriState.free},
      );
      library.add(named);
      addTearDown(() => library.remove(named));
      await load(standard);

      await field.submit('byt tisdag till pasta, nötfri');

      expect((field.preview as SwapPreview).entry.id, 'e-tue');
      expect(field.avoidQueue, isNull);
      expect((await wishes.of(_monday)).keepsOut(nutty), isTrue);
    });
  });

  group('what the week remembers of a food taken away (BUT-2674)', () {
    Future<Set<String>> remembered() async => (await wishes.of(_monday)).foods;

    List<String> offered() => switch (field.preview) {
      SwapPreview(:final candidates) => [
        for (final c in candidates) c.recipe.id,
      ],
      NoMatchPreview(:final suggestions) => [
        for (final c in suggestions) c.recipe.id,
      ],
      final other => fail('no dish offered: $other'),
    };

    test('salmon is not suggested again', () async {
      await load(standard);
      await field.submit('ta bort laxen');
      expect(await remembered(), {'laxen'});

      for (var i = 0; i < 8; i++) {
        await field.submit('byt tisdag');
        expect(offered(), isNotEmpty);
        expect(offered(), isNot(contains('Laxpasta')));
      }
    });

    for (final said in ['ta bort laxen', 'vi tål inte lax']) {
      test('after "$said" a named salmon dish is not offered', () async {
        await load(
          _week([
            _dish('e-tue', DayOfWeek.tue, 'Lasagne'),
            _dish('e-fri', DayOfWeek.fri, 'Soppa'),
          ]),
        );
        await field.submit('byt fredag till laxpasta');
        expect(offered(), ['Laxpasta'], reason: 'premise');

        await field.submit(said);
        await field.submit('byt fredag till laxpasta');

        expect(offered(), isNot(contains('Laxpasta')));
      });
    }

    test('"byt fredagens tacos" leaves tacos for Saturday', () async {
      final more = _recipe('Fisktacos', tags: {'taco'});
      library.add(more);
      addTearDown(() => library.remove(more));
      await load(
        _week([
          _dish('e-fri', DayOfWeek.fri, 'Tacos'),
          _dish('e-sat', DayOfWeek.sat, 'Soppa'),
        ]),
      );
      await field.submit('byt fredagens tacos');
      expect((field.preview as SwapPreview).entry.id, 'e-fri');

      await field.submit('byt lördag till tacos');

      expect(offered(), contains('Fisktacos'));
    });

    test('onion, tacos and pasta are not remembered, unless someone cannot '
        'eat them', () async {
      await load(standard);
      for (final food in ['löken', 'tacos', 'pastan']) {
        await field.submit('ta bort $food');
      }
      expect(await remembered(), isEmpty);

      await field.submit('vi tål inte lök');
      expect(await remembered(), {'lök'});
    });
  });

  group('the week\'s wish (BUT-2628)', () {
    Future<bool> nutsKeptOut() async =>
        !(await wishes.of(_monday)).keepsOut(nutty);

    test('a suggestion follows it', () async {
      await wishes.record(_monday, 'utan nötter', adds: false);
      await load(_week([_dish('e-tue', DayOfWeek.tue, 'Soppa')]));

      for (var i = 0; i < 6; i++) {
        await field.submit('byt tisdag');
        final swap = field.preview as SwapPreview;
        expect(
          swap.candidates.map((c) => c.recipe.id),
          isNot(anyOf(contains('Lasagne'), contains('Tacos'))),
          reason: 'contains nuts, or unchecked for them',
        );
      }
    });

    test(
      'the "utan nötter" list follows a swap that is read anew (BUT-2488)',
      () async {
        addTearDown(() => SwappedDish.readAs(null));
        final swap = EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(nutFree1.core.ingredients.first),
          chosen: 'mandelmjölk',
        );
        await load(
          _week([
            _dish('e-tue', DayOfWeek.tue, 'Soppa').copyWith(variants: [swap]),
          ]),
        );
        SwappedDish.readAs(_Reads(nutFree1.core.tagResult!));
        await field.submit('utan nötter');
        expect((field.preview as AvoidPreview).allFree, isTrue);

        SwappedDish.readAs(_Reads(nutty.core.tagResult!));

        final read = field.preview as AvoidPreview;
        expect(read.containing.map((e) => e.id), ['e-tue']);
        expect(read.unchecked, isEmpty);
      },
    );

    test('"utan nötter" typed here holds for later swaps', () async {
      await load(standard);
      await field.submit('utan nötter');

      expect(await nutsKeptOut(), isTrue);
    });

    test('"utan nötter" stays when the placement is taken back', () async {
      await wishes.record(_monday, 'vegetariskt', adds: false);
      await load(_week([_dish('e-tue', DayOfWeek.tue, 'Soppa')]));
      await field.submit('utan nötter');

      await wishes.undo(_monday);

      expect(await nutsKeptOut(), isTrue);
    });

    test('"utan nötter" holds for later swaps also when no dish in the week '
        'had to be changed', () async {
      await load(_week([_dish('e-tue', DayOfWeek.tue, 'Soppa')]));

      await field.submit('utan nötter');
      expect((field.preview as AvoidPreview).containing, isEmpty);

      expect(await nutsKeptOut(), isTrue);
    });
  });

  test('on another week the open card follows that week\'s wish', () async {
    final next = _monday.add(const Duration(days: 7));
    await wishes.record(next, 'utan nötter', adds: false);
    await load(standard);
    await field.submit('byt tisdag');

    week.adoptPlan(
      _week([
        _dish('e-next', DayOfWeek.tue, 'Soppa'),
      ], start: next),
    );
    expect(field.preview, isNull, reason: 'no card before the wish is read');
    await wishes.of(next);
    await pumpEventQueue();

    final swap = field.preview as SwapPreview;
    expect(swap.entry.id, 'e-next');
    expect(
      swap.candidates.map((c) => c.recipe.id),
      isNot(anyOf(contains('Lasagne'), contains('Tacos'))),
    );
  });

  test('the card follows a change to the week made elsewhere', () async {
    await load(standard);
    await field.submit('ta bort tisdag');
    expect((field.preview as RemovePreview).title, 'Lasagne');

    week.adoptPlan(_week([_dish('e-tue2', DayOfWeek.tue, 'Tacos')]));

    expect((field.preview as RemovePreview).entry.id, 'e-tue2');
  });

  test('the shopping-list band shows after a change only when the week is '
      'on a list, and hides on request', () async {
    await load(standard);
    when(() => shopping.weekHasList(any())).thenReturn(true);
    await field.submit('ta bort onsdag');

    await field.apply();

    expect(field.showsListBand, isTrue);
    field.hideListBand();
    expect(field.showsListBand, isFalse);
  });

  test('empty text shows nothing and dismiss closes the card', () async {
    await load(standard);
    await field.submit('   ');
    expect(field.preview, isNull);

    await field.submit('gör det lite godare');
    expect(field.preview, isA<NotUnderstoodPreview>());
    field.dismiss();
    expect(field.preview, isNull);
  });

  test('the field is offered on a week with dishes that has not passed', () {
    final now = _monday.add(const Duration(days: 2));
    expect(WeekEditViewModel.offersField(standard, now), isTrue);
    expect(WeekEditViewModel.offersField(_week(const []), now), isFalse);
    expect(WeekEditViewModel.offersField(null, now), isFalse);
    expect(
      WeekEditViewModel.offersField(
        standard,
        _monday.add(const Duration(days: 7)),
      ),
      isFalse,
    );
  });
}
