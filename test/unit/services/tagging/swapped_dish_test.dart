/// A week's dish judged with its swaps made (BUT-2488), through the real
/// registry, lookup and tagger. A swap can make a safe dish unsafe, so what
/// matters most here is that nothing reads free without cause.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_dish_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

const _cream = '2 dl grädde';

EntryVariant _swap(
  String chosen, {
  int at = 0,
  String line = _cream,
  bool auto = false,
  String? personId,
}) => EntryVariant(
  kind: EntryVariantKind.swap,
  ingredientIndex: at,
  lineHash: LineChoices.hashOf(line),
  chosen: chosen,
  auto: auto,
  personId: personId,
);

WeeklyMenuPlanEntry _entry(List<EntryVariant> variants) => WeeklyMenuPlanEntry(
  id: 'e1',
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: 'r1',
  recipeTitle: 'Sås',
  variants: variants,
);

WeeklyMenuPlan _week(
  List<EntryVariant> variants, {
  Map<BoxSlot, Lunchbox> boxes = const {},
}) => WeeklyMenuPlan(
  id: 'u_2026-W50',
  userId: 'u',
  weekStartDate: DateTime(2026, 12, 7),
  entries: [_entry(variants)],
  lunchboxes: boxes,
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

MealAllergenScope _avoiding(
  Set<String> allergens, {
  bool unknownPasses = false,
}) => MealAllergenScope(
  household: UserAllergenPreferences(
    trackedAllergens: allergens,
    trackedDietary: const {},
    includeUnknownInMenu: unknownPasses,
  ),
);

/// Answers what the real tagger would only answer when it fails.
class _StubTagging extends Fake implements TaggingService {
  _StubTagging(this.answer);
  final TagResult? Function(TagResult real) answer;
  late TaggingService real;

  @override
  Future<TagResult?> readTags(
    Recipe recipe, {
    List<String> swappedOut = const [],
  }) async => answer((await real.readTags(recipe, swappedOut: swappedOut))!);
}

/// Keeps what it was asked to read, and answers nothing.
class _AskedReader implements SwapReader {
  final List<Map<int, String>> asked = [];

  @override
  SwapReading? readingFor(Recipe recipe, Map<int, String> swaps) => null;

  @override
  Future<void> ready(Recipe recipe, Map<int, String> swaps) async =>
      asked.add(swaps);
}

void main() {
  late IngredientRepository registry;
  late TaggingService tagging;
  late IngredientLookupService lookup;
  late SwappedDishService service;
  late int signals;
  var uid = 'u1';
  void count() => signals++;

  setUpAll(() async => registry = await registrySnapshot());

  setUp(() async {
    uid = 'u1';
    lookup = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
    tagging = TaggingService(
      lookupService: lookup,
      permissionService: FakePermissionService(),
    );
    service = SwappedDishService(
      lookup: () => lookup,
      tagging: () => tagging,
      currentUserId: () => uid,
    );
    await service.initialize();
    signals = 0;
    CorrectionTrust.changes.addListener(count);
  });

  tearDown(() async {
    CorrectionTrust.changes.removeListener(count);
    await service.dispose();
  });

  Future<Recipe> tagged(List<String> rows, {TagOverrides? overrides}) async {
    final recipe = Recipe.personal(
      title: 'Sås',
      description: '',
      ingredients: rows,
      instructions: const ['Koka.'],
      mealType: 'middag',
      portions: 4,
      timeMinutes: 10,
    );
    return recipe.copyWith(
      tagResult: await tagging.readTags(recipe),
      tagOverrides: overrides,
    );
  }

  /// The dish as asked for the first time, and again once it has been read.
  Future<CookedDish> cooked(Recipe recipe, List<EntryVariant> variants) async {
    SwappedDish.asCooked(recipe, variants);
    for (var i = 0; i < 200 && signals == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return SwappedDish.asCooked(recipe, variants);
  }

  Map<String, TriState> allergens(CookedDish dish) =>
      dish.recipe.tagResult!.allergenStatus;

  test('oat cream brings gluten into a dish that was free of it', () async {
    final recipe = await tagged([_cream, '1 msk maizena']);
    expect(recipe.tagResult!.allergenStatus['gluten'], TriState.free);

    final dish = await cooked(recipe, [_swap('havregrädde')]);

    expect(dish.settled, isTrue);
    expect(allergens(dish)['gluten'], TriState.contains);
    expect(allergens(dish)['mjölk'], TriState.free);
    expect(recipe.core.ingredients.first, _cream);
  });

  // BUT-2609: the steps still name the food the swap replaced.
  test(
    'steps naming the swapped-out food keep the swap\'s free-from',
    () async {
      final base = await tagged([_cream, '1 msk maizena']);
      final recipe = base.copyWith(instructions: const ['Vispa grädden.']);

      final dish = await cooked(recipe, [_swap('havregrädde')]);

      expect(dish.settled, isTrue);
      expect(allergens(dish)['mjölk'], TriState.free);
      expect(allergens(dish)['gluten'], TriState.contains);
    },
  );

  test('a food the recipe never listed still holds back free-from after a '
      'swap', () async {
    final base = await tagged([_cream, '1 msk maizena']);
    final recipe = base.copyWith(
      instructions: const ['Vispa grädden.', 'Toppa med riven ost.'],
    );

    final dish = await cooked(recipe, [_swap('havregrädde')]);

    expect(allergens(dish)['mjölk'], isNot(TriState.free));
    expect(allergens(dish).values, isNot(contains(TriState.free)));
  });

  Iterable<TriState> diets(CookedDish dish) =>
      dish.recipe.tagResult!.dietaryStatus.values;

  test('a diet holds for the swapped dish only once the swap is read and '
      'known', () async {
    final recipe = await tagged(['2 dl havregrädde', '1 msk maizena']);
    expect(recipe.tagResult!.dietaryStatus['vegansk'], TriState.free);
    EntryVariant to(String name) => _swap(name, line: '2 dl havregrädde');

    final unread = SwappedDish.asCooked(recipe, [to('sojagrädde')]);
    expect(diets(unread), isNot(contains(TriState.free)));

    final soy = await cooked(recipe, [to('sojagrädde')]);
    expect(soy.recipe.tagResult!.dietaryStatus['vegansk'], TriState.free);

    signals = 0;
    final cream = await cooked(recipe, [to('grädde')]);
    expect(cream.recipe.tagResult!.dietaryStatus['vegansk'], TriState.contains);

    signals = 0;
    final unknown = await cooked(recipe, [to('zhoug')]);
    expect(diets(unknown), isNot(contains(TriState.free)));

    final doubted = await cooked(
      recipe.copyWith(
        tagOverrides: const TagOverrides(
          dietaryOverrides: {'vegansk': TriState.unknown},
        ),
      ),
      [to('sojagrädde')],
    );
    expect(doubted.settled, isTrue);
    expect(
      doubted.recipe.tagResult!.dietaryStatus['vegansk'],
      TriState.unknown,
    );
  });

  test('a reading that failed or was cut short is no reading', () async {
    final recipe = await tagged([_cream]);
    for (final (name, answer) in <(String, TagResult? Function(TagResult))>[
      ('failed', (_) => null),
      ('partial', (r) => r.copyWith(isPartial: true)),
      ('old', (r) => r.copyWith(generatorVersion: '0.0.1')),
    ]) {
      final stub = _StubTagging(answer)..real = tagging;
      final broken = SwappedDishService(
        lookup: () => lookup,
        tagging: () => stub,
        currentUserId: () => uid,
      );
      await broken.initialize();
      SwappedDish.asCooked(recipe, [_swap('havregrädde')]);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final dish = SwappedDish.asCooked(recipe, [_swap('havregrädde')]);
      await broken.dispose();

      expect(dish.settled, isFalse, reason: name);
      expect(allergens(dish)['mjölk'], TriState.contains, reason: name);
      expect(
        allergens(dish).values,
        isNot(contains(TriState.free)),
        reason: name,
      );
    }
  });

  test('a reading is dropped when the account changed while it ran', () async {
    final recipe = await tagged([_cream]);
    SwappedDish.asCooked(recipe, [_swap('havregrädde')]);
    uid = 'u2';
    await Future<void>.delayed(const Duration(milliseconds: 200));
    uid = 'u1';
    expect(
      SwappedDish.asCooked(recipe, [_swap('havregrädde')]).settled,
      isFalse,
    );
  });

  test('a dish with a baked-in part missing is free of nothing', () async {
    final recipe = (await tagged([_cream])).copyWith(
      embeddedParts: const [
        EmbeddedPart(
          heading: 'Fond',
          sourceTitle: 'Fond',
          status: EmbeddedPartStatus.missing,
        ),
      ],
    );
    final dish = await cooked(recipe, [_swap('havregrädde')]);
    expect(allergens(dish)['gluten'], TriState.contains);
    expect(allergens(dish).values, isNot(contains(TriState.free)));
    expect(diets(dish), isNot(contains(TriState.free)));
  });

  test('until the swap has been read the dish is free of nothing, and what '
      'the recipe contains still stands', () async {
    final recipe = await tagged([_cream]);
    final dish = SwappedDish.asCooked(recipe, [_swap('havregrädde')]);

    expect(dish.settled, isFalse);
    expect(allergens(dish).values, isNot(contains(TriState.free)));
    expect(allergens(dish)['mjölk'], TriState.contains);
    // Read out, so its signal does not land in the next test.
    await cooked(recipe, [_swap('havregrädde')]);
  });

  test('quorn brings egg', () async {
    const line = '500 g kycklingfilé';
    final recipe = await tagged([line]);
    final dish = await cooked(recipe, [_swap('quornbitar', line: line)]);
    expect(allergens(dish)['ägg'], TriState.contains);
    expect(allergens(dish)['kött'], TriState.free);
  });

  test('a substitute the registry does not know whole leaves the dish '
      'unsettled and free of nothing', () async {
    final recipe = await tagged([_cream]);
    for (final name in ['zhoug', 'blomkålsgrädde', 'havregrädde och ägg']) {
      signals = 0;
      final dish = await cooked(recipe, [_swap(name)]);
      expect(dish.settled, isFalse, reason: name);
      expect(
        allergens(dish).values,
        isNot(contains(TriState.free)),
        reason: name,
      );
    }
  });

  test('a swap on a line that was rewritten since is no swap', () async {
    final recipe = await tagged(['3 dl grädde']);
    final dish = SwappedDish.asCooked(recipe, [_swap('havregrädde')]);
    expect(identical(dish.recipe, recipe), isTrue);
    expect(dish.settled, isTrue);
  });

  test('a line of two foods keeps both, since the swap took one of them and '
      'the line does not say which', () async {
    const line = '2 dl grädde och 1 ägg';
    final recipe = await tagged([line]);
    final dish = await cooked(recipe, [_swap('sojagrädde', line: line)]);
    expect(allergens(dish)['ägg'], TriState.contains);
    expect(allergens(dish)['mjölk'], TriState.contains);
    expect(allergens(dish)['soja'], TriState.contains);
  });

  test('a swap the app made lapses with its table row, one a person made '
      'does not', () async {
    final recipe = await tagged([_cream]);
    final gone = SwappedDish.asCooked(recipe, [_swap('ris', auto: true)]);
    expect(identical(gone.recipe, recipe), isFalse, reason: 'ris is in it');
    final lapsed = SwappedDish.asCooked(recipe, [_swap('potatis', auto: true)]);
    expect(identical(lapsed.recipe, recipe), isTrue);
    final own = SwappedDish.asCooked(recipe, [_swap('potatis')]);
    expect(own.settled, isFalse);
  });

  test('a swap on a row the recipe no longer has is no swap', () async {
    final recipe = await tagged([_cream]);
    final dish = SwappedDish.asCooked(recipe, [_swap('havregrädde', at: 1)]);
    expect(identical(dish.recipe, recipe), isTrue);
    expect(dish.settled, isTrue);
  });

  test('a line that offers two foods is replaced whole', () async {
    const line = '50 g smör eller margarin';
    final recipe = await tagged([line]);
    final dish = await cooked(recipe, [_swap('olivolja', line: line)]);
    expect(dish.settled, isTrue);
    expect(dish.recipe.core.ingredients, ['olivolja']);
    expect(allergens(dish)['mjölk'], TriState.free);
  });

  test('one dish read alone gives its signal', () async {
    final recipe = await tagged([_cream]);
    final dish = await cooked(recipe, [_swap('havregrädde')]);
    expect(dish.settled, isTrue);
    expect(signals, 1);
  });

  test('one person’s swap, two swaps on a line and a row this app cannot '
      'read leave the dish free of nothing', () async {
    final recipe = await tagged([_cream]);
    final unreadable = EntryVariant.fromFirestore(const {
      'entryId': 'e1',
      'kind': 'portionSwap',
      'ingredientIndex': 0,
    })!.variant;
    for (final variants in [
      [_swap('havregrädde', personId: 'p1')],
      [_swap('havregrädde'), _swap('sojagrädde')],
      [unreadable],
    ]) {
      final dish = await cooked(recipe, variants);
      expect(dish.settled, isFalse);
      expect(allergens(dish).values, isNot(contains(TriState.free)));
    }
  });

  test(
    'a dish somebody waits on is read only for swaps that can be made',
    () async {
      final recipe = await tagged([_cream]);
      final unreadable = EntryVariant.fromFirestore(const {
        'entryId': 'e1',
        'kind': 'portionSwap',
        'ingredientIndex': 0,
      })!.variant;
      final reader = _AskedReader();
      SwappedDish.readAs(reader);

      final lapsed = await SwappedDish.whenRead(recipe, [
        _swap('havregrädde', at: 1),
      ]);
      expect(identical(lapsed.recipe, recipe), isTrue);
      final unread = await SwappedDish.whenRead(recipe, [
        _swap('havregrädde'),
        unreadable,
      ]);
      expect(unread.settled, isFalse);
      expect(reader.asked, isEmpty);

      await SwappedDish.whenRead(recipe, [_swap('havregrädde')]);
      expect(reader.asked, [
        {0: 'havregrädde'},
      ]);
    },
  );

  test('a portion that reads as the rest does leaves the dish settled, one '
      'that does not says so', () async {
    final recipe = await tagged([_cream]);
    for (final (food, settled) in [
      ('2 dl vispgrädde', true),
      ('2 dl havregrädde', false),
    ]) {
      final onPortion = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(_cream),
        chosen: food,
        kind: EntryVariantKind.portionSwap,
        reasonKey: 'mjölk',
      );
      final dish = await SwappedDish.whenRead(recipe, [onPortion]);
      expect(dish.settled, settled, reason: food);
    }
  });

  test('a correction to CONTAINS follows the dish, one to free does not, and '
      'one to unknown takes away a free', () async {
    final recipe = await tagged(
      [_cream],
      overrides: const TagOverrides(
        allergenOverrides: {
          'sesam': TriState.contains,
          'gluten': TriState.free,
          'soja': TriState.unknown,
        },
      ),
    );
    final onPortion = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(_cream),
      chosen: 'havregrädde',
      kind: EntryVariantKind.portionSwap,
      reasonKey: 'mjölk',
    );
    // The others eat the written dish then, and the correction is still not
    // of the portion.
    for (final variant in [_swap('havregrädde'), onPortion]) {
      final dish = await cooked(recipe, [variant]);
      expect(dish.recipe.tagOverrides!.allergenOverrides, {
        'sesam': TriState.contains,
      }, reason: '${variant.kind}');
      expect(allergens(dish)['gluten'], TriState.contains);
      expect(allergens(dish)['soja'], TriState.unknown);
    }

    signals = 0;
    final untagged = await cooked(recipe.copyWith(tagResult: null), [
      onPortion,
    ]);
    expect(untagged.settled, isFalse);
    expect(
      untagged.recipe.tagOverrides!.allergenOverrides.values,
      isNot(contains(TriState.free)),
    );
  });

  test('two dishes read at once give one signal, and the answers are kept '
      'per account', () async {
    final recipe = await tagged([_cream]);
    SwappedDish.asCooked(recipe, [_swap('havregrädde')]);
    await cooked(recipe, [_swap('sojagrädde')]);
    expect(signals, 1);
    expect(
      SwappedDish.asCooked(recipe, [_swap('havregrädde')]).settled,
      isTrue,
    );

    uid = 'u2';
    expect(
      SwappedDish.asCooked(recipe, [_swap('havregrädde')]).settled,
      isFalse,
    );
  });

  test('a settled answer stands while it is worked out again', () async {
    final recipe = await tagged([_cream]);
    await cooked(recipe, [_swap('havregrädde')]);
    withClock(
      Clock.fixed(clock.now().add(SwappedDishService.refreshAfter * 2)),
      () => expect(
        SwappedDish.asCooked(recipe, [_swap('havregrädde')]).settled,
        isTrue,
      ),
    );
  });

  test('a whole row as cooked, amount and all, is read as its food, chosen '
      'by a person or by the app', () async {
    final recipe = await tagged([_cream]);
    for (final auto in [false, true]) {
      signals = 0;
      final dish = await cooked(recipe, [
        _swap('2 dl havregrädde', auto: auto),
      ]);
      expect(dish.settled, isTrue, reason: 'auto $auto');
      expect(dish.recipe.core.ingredients, ['2 dl havregrädde']);
      expect(allergens(dish)['mjölk'], TriState.free, reason: 'auto $auto');
      expect(
        allergens(dish)['gluten'],
        TriState.contains,
        reason: 'auto $auto',
      );
    }
  });

  test('food already cooked with a swap whose row has since been rewritten '
      'is free of nothing, while a dish still to be cooked drops the '
      'swap', () async {
    final recipe = await tagged(['3 dl grädde']);
    final variants = [_swap('2 dl havregrädde')];

    final box = SwappedDish.asCooked(recipe, variants, alreadyCooked: true);
    expect(box.settled, isFalse);
    expect(allergens(box).values, isNot(contains(TriState.free)));

    final planned = SwappedDish.asCooked(recipe, variants);
    expect(planned.settled, isTrue);
    expect(identical(planned.recipe, recipe), isTrue);
  });

  group('the calendar', () {
    test('marks the dish for the gluten the swap brought, and no longer for '
        'the milk it took away', () async {
      final recipe = await tagged([_cream]);
      await cooked(recipe, [_swap('havregrädde')]);
      final plan = _week([_swap('havregrädde')]);

      expect(
        _avoiding({'gluten'}).entryVerdicts(plan, (_) => recipe).unsafe,
        {'e1'},
      );
      final milk = _avoiding({'mjölk'}).entryVerdicts(plan, (_) => recipe);
      expect(milk.unsafe, isEmpty);
      expect(milk.unchecked, isEmpty);
    });

    test('says not checked while the swap is unread, also to someone who '
        'lets unknown dishes through, and nothing where nobody avoids '
        'anything', () async {
      final recipe = await tagged([_cream]);
      final plan = _week([_swap('havregrädde')]);
      final lenient = _avoiding({'gluten'}, unknownPasses: true);
      expect(lenient.entryVerdicts(plan, (_) => recipe).unchecked, {'e1'});
      expect(
        lenient.entrySafeWith(
          recipe,
          plan.entries.single,
          const {},
          plan: plan,
        ),
        isFalse,
      );
      expect(
        _avoiding(const {}).entryVerdicts(plan, (_) => recipe).unchecked,
        isEmpty,
      );
      await cooked(recipe, [_swap('havregrädde')]);
    });

    test('judges leftovers of the middag as the middag was cooked', () async {
      final recipe = await tagged([_cream]);
      await cooked(recipe, [_swap('havregrädde')]);
      const at = (day: DayOfWeek.tue, slot: MealSlot.lunch);
      final plan = _week(
        [_swap('havregrädde')],
        boxes: {
          at: const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.mon,
          ),
        },
      );
      expect(
        _avoiding({'gluten'}).lunchboxVerdicts(plan, (_) => recipe).unsafe,
        {at},
      );
    });

    test('judges a box by the swaps stored on it, for leftovers of last week '
        'and food from the fridge alike', () async {
      final recipe = await tagged([_cream]);
      await cooked(recipe, [_swap('2 dl havregrädde')]);
      const lastWeek = (day: DayOfWeek.mon, slot: MealSlot.lunch);
      const stock = (day: DayOfWeek.tue, slot: MealSlot.lunch);
      final swaps = [_swap('2 dl havregrädde')];
      final plan = _week(
        const [],
        boxes: {
          lastWeek: Lunchbox(
            source: LunchboxSource.leftovers,
            recipeId: 'r1',
            fromPreviousWeek: true,
            swaps: swaps,
          ),
          stock: Lunchbox(
            source: LunchboxSource.leftovers,
            recipeId: 'r1',
            fromPreviousWeek: true,
            mealBoxId: 'b1',
            mealBoxStoredOn: DateTime(2026, 12, 4),
            swaps: swaps,
          ),
        },
      );

      expect(
        _avoiding({'gluten'}).lunchboxVerdicts(plan, (_) => recipe).unsafe,
        {lastWeek, stock},
      );
      final milk = _avoiding({'mjölk'}).lunchboxVerdicts(plan, (_) => recipe);
      expect(milk.unsafe, isEmpty);
      expect(milk.unjudged, isEmpty);
    });

    test('says not checked for a box whose swap cannot be read, also to '
        'someone who lets unknown dishes through', () async {
      final recipe = await tagged(['2 dl vatten']);
      const at = (day: DayOfWeek.mon, slot: MealSlot.lunch);
      WeeklyMenuPlan boxWith(List<EntryVariant> swaps) => _week(
        const [],
        boxes: {
          at: Lunchbox(
            source: LunchboxSource.leftovers,
            recipeId: 'r1',
            fromPreviousWeek: true,
            swaps: swaps,
          ),
        },
      );
      final lenient = _avoiding({'gluten'}, unknownPasses: true);

      final asWritten = lenient.lunchboxVerdicts(
        boxWith(const []),
        (_) => recipe,
      );
      expect(asWritten.unjudged, isEmpty, reason: 'premise');
      expect(asWritten.unsafe, isEmpty, reason: 'premise');
      expect(
        lenient
            .lunchboxVerdicts(boxWith([BoxSwaps.unreadable]), (_) => recipe)
            .unjudged,
        {at},
      );
    });
  });

  test('a recipe of its own holds the swapped row, is read anew and keeps '
      'only what makes it less safe', () async {
    final written = (await tagged([_cream, '400 g pasta'])).copyWith(
      nutritionInfo: const NutritionInfo(calories: 500),
      tagOverrides: TagOverrides(
        allergenOverrides: const {
          'mjölk': TriState.free,
          'sesam': TriState.contains,
          'soja': TriState.unknown,
        },
        allergenEditedAt: {
          'mjölk': DateTime(2026),
          'sesam': DateTime(2026),
          'soja': DateTime(2026),
        },
      ),
    );

    final own = SwappedDish.asOwnRecipe(written, [_swap('2 dl havregrädde')]);

    expect(own.core.ingredients, ['2 dl havregrädde', '400 g pasta']);
    expect(own.core.tagResult, isNull);
    expect(own.core.nutritionInfo, isNull);
    expect(own.tagOverrides!.allergenOverrides, {
      'sesam': TriState.contains,
      'soja': TriState.unknown,
    });
    // Undated, a doubt takes away a "free" and never hides soy the swap holds.
    expect(own.tagOverrides!.allergenEditedAt.keys, ['sesam']);
    expect(written.core.ingredients.first, _cream);
  });
}
