/// Meny-inkop step 5e-1: "Byt rätt" and "Ta bort" on a planned dish, each
/// with its Ångra. The service is mocked for its I/O only; the plan edits
/// run through the real `WeeklyMenuPlanService` so the saved week is the one
/// the app would save.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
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

class _MockFlags extends Mock implements FeatureFlagService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

WeeklyMenuPlan _week({
  List<WeeklyMenuPlanEntry> entries = const [],
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', _monday),
  userId: 'u1',
  weekStartDate: _monday,
  entries: entries,
  lunchboxes: lunchboxes,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
);

WeeklyMenuPlanEntry _dish(
  String id,
  DayOfWeek day,
  MealSlot slot, {
  String recipeId = 'r-old',
  String title = 'Gammal rätt',
  String? image = 'old.jpg',
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: title,
  recipeImageUrl: image,
);

void main() {
  // The plan edits are pure; neither collaborator is called.
  final real = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );

  late _MockService service;
  late _MockRecipes recipes;
  late List<WeeklyMenuPlan> saved;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(_dish('fallback', DayOfWeek.mon, MealSlot.lunch));
    registerFallbackValue(<BoxSlot, Lunchbox>{});
  });

  setUp(() {
    service = _MockService();
    recipes = _MockRecipes();
    saved = [];
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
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
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
  });

  tearDown(() => vm.dispose());

  Future<void> load(WeeklyMenuPlan week) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
    );
    await vm.loadWeek(_monday);
  }

  group('replaceEntryRecipe', () {
    test('gives the dish the new recipe in one save, keeping its id, day, '
        'meal and place in the week', () async {
      final lunch = _dish('e-lunch', DayOfWeek.tue, MealSlot.lunch);
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [lunch, middag]));
      when(() => recipes.getRecipeById('r-new')).thenReturn(
        RecipeFactory.build(
          id: 'r-new',
          title: 'Ny rätt',
          imageUrls: const ['new.jpg'],
        ),
      );

      final replaced = await vm.replaceEntryRecipe(
        entryId: middag.id,
        recipeId: 'r-new',
        recipeTitle: 'Ny rätt',
      );

      expect(replaced, isTrue);
      verify(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).called(1);
      final week = saved.single;
      expect(week.entries.map((e) => e.id), ['e-lunch', 'e-middag']);
      final dish = week.entries.last;
      expect(dish.day, DayOfWeek.tue);
      expect(dish.slot, MealSlot.middag);
      expect(dish.recipeId, 'r-new');
      expect(dish.recipeTitle, 'Ny rätt');
      expect(dish.recipeImageUrl, 'new.jpg');
      expect(week.entries.first.recipeId, 'r-old', reason: 'lunch untouched');
      expect(vm.plan!.entries.last.recipeId, 'r-new');
    });

    test('the recipe the dish already has returns false and saves '
        'nothing', () async {
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [middag]));

      final replaced = await vm.replaceEntryRecipe(
        entryId: middag.id,
        recipeId: middag.recipeId,
        recipeTitle: 'Annan titel',
      );

      expect(replaced, isFalse);
      expect(saved, isEmpty);
      expect(vm.plan!.entries.single.recipeTitle, 'Gammal rätt');
    });

    test('an unknown entry returns false, saves nothing and shows no '
        'error', () async {
      await load(
        _week(entries: [_dish('e-middag', DayOfWeek.tue, MealSlot.middag)]),
      );

      final replaced = await vm.replaceEntryRecipe(
        entryId: 'gone',
        recipeId: 'r-new',
        recipeTitle: 'Ny rätt',
      );

      expect(replaced, isFalse);
      expect(saved, isEmpty);
      expect(vm.hasError, isFalse);
    });

    test('no week returns false', () async {
      final replaced = await vm.replaceEntryRecipe(
        entryId: 'e-middag',
        recipeId: 'r-new',
        recipeTitle: 'Ny rätt',
      );

      expect(replaced, isFalse);
      expect(saved, isEmpty);
    });

    test('a refused save returns false and puts the old dish back on '
        'screen', () async {
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [middag]));
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(Exception('permission-denied'));

      final replaced = await vm.replaceEntryRecipe(
        entryId: middag.id,
        recipeId: 'r-new',
        recipeTitle: 'Ny rätt',
      );

      expect(replaced, isFalse);
      expect(vm.plan!.entries.single.recipeId, 'r-old');
      expect(vm.hasError, isTrue);
    });

    test('a conflicting save returns false', () async {
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [middag]));
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(WeekPlanConflictException(_week()));

      final replaced = await vm.replaceEntryRecipe(
        entryId: middag.id,
        recipeId: 'r-new',
        recipeTitle: 'Ny rätt',
      );

      expect(replaced, isFalse);
    });

    test('replacing back to the old recipe restores the dish as it '
        'was', () async {
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [middag]));

      expect(
        await vm.replaceEntryRecipe(
          entryId: middag.id,
          recipeId: 'r-new',
          recipeTitle: 'Ny rätt',
        ),
        isTrue,
      );
      expect(
        await vm.replaceEntryRecipe(
          entryId: middag.id,
          recipeId: middag.recipeId,
          recipeTitle: middag.recipeTitle,
          recipeImageUrl: middag.recipeImageUrl,
        ),
        isTrue,
      );

      expect(saved, hasLength(2));
      final dish = saved.last.entries.single;
      expect(dish.id, middag.id);
      expect(dish.day, middag.day);
      expect(dish.slot, middag.slot);
      expect(dish.recipeId, middag.recipeId);
      expect(dish.recipeTitle, middag.recipeTitle);
      expect(dish.recipeImageUrl, middag.recipeImageUrl);
    });

    test('a leftovers lunchbox stays on the middag whose dish was replaced '
        'and now holds the new dish', () async {
      final middag = _dish('e-middag', DayOfWeek.mon, MealSlot.middag);
      const box = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
        portions: 2,
      );
      await load(
        _week(
          entries: [middag],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): box},
        ),
      );

      final replaced = await vm.replaceEntryRecipe(
        entryId: middag.id,
        recipeId: 'r-new',
        recipeTitle: 'Ny rätt',
      );

      expect(replaced, isTrue);
      final week = saved.single;
      final kept = week.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!;
      expect(kept.fromDay, DayOfWeek.mon);
      expect(kept.portions, 2);
      expect(kept.recipeIdIn(week), 'r-new');
      expect(vm.lastLunchboxChange, isNull);
    });

    test('"Byt tillbaka" puts the previous dish back and clears the mark; '
        'its Ångra brings the swapped-in dish and the mark back', () async {
      const swapped = WeeklyMenuPlanEntry(
        id: 'e-middag',
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipeId: 'r-pasta',
        recipeTitle: 'Pasta',
        previousRecipeId: 'r-tacos',
        previousRecipeTitle: 'Tacos',
      );
      await load(_week(entries: [swapped]));

      expect(
        await vm.replaceEntryRecipe(
          entryId: swapped.id,
          recipeId: swapped.previousRecipeId!,
          recipeTitle: swapped.previousRecipeTitle!,
        ),
        isTrue,
      );
      final back = saved.last.entries.single;
      expect(back.recipeId, 'r-tacos');
      expect(back.previousRecipeId, isNull);
      expect(back.previousRecipeTitle, isNull);

      expect(
        await vm.replaceEntryRecipe(
          entryId: swapped.id,
          recipeId: swapped.recipeId,
          recipeTitle: swapped.recipeTitle,
          recipeImageUrl: swapped.recipeImageUrl,
        ),
        isTrue,
      );
      final undone = saved.last.entries.single;
      expect(saved, hasLength(2));
      expect(undone.recipeId, 'r-pasta');
      expect(undone.previousRecipeId, 'r-tacos');
      expect(undone.previousRecipeTitle, 'Tacos');
      expect(vm.plan!.entries.single.previousRecipeTitle, 'Tacos');
    });
  });

  group('removeEntry and restoreEntry', () {
    test('remove then restore puts back the exact entry, one save '
        'each', () async {
      final lunch = _dish('e-lunch', DayOfWeek.tue, MealSlot.lunch);
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [lunch, middag]));

      expect(await vm.removeEntry(middag.id), isTrue);
      expect(vm.plan!.entries.map((e) => e.id), ['e-lunch']);
      expect(await vm.restoreEntry(middag), isTrue);

      expect(saved, hasLength(2));
      final back = saved.last.entries.singleWhere((e) => e.id == middag.id);
      expect(back.day, middag.day);
      expect(back.slot, middag.slot);
      expect(back.recipeId, middag.recipeId);
      expect(back.recipeTitle, middag.recipeTitle);
      expect(back.recipeImageUrl, middag.recipeImageUrl);
      expect(vm.plan!.entries, hasLength(2));
    });

    test('removing an unknown entry returns false and saves '
        'nothing', () async {
      await load(
        _week(entries: [_dish('e-middag', DayOfWeek.tue, MealSlot.middag)]),
      );

      expect(await vm.removeEntry('gone'), isFalse);
      expect(saved, isEmpty);
    });

    test('a refused removal returns false and keeps the dish', () async {
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [middag]));
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(Exception('permission-denied'));

      expect(await vm.removeEntry(middag.id), isFalse);
      expect(vm.plan!.entries.single.id, middag.id);
    });

    test('restoring into a meal that now holds another dish returns false '
        'and keeps that dish', () async {
      final removed = _dish('e-old', DayOfWeek.tue, MealSlot.middag);
      final other = _dish(
        'e-other',
        DayOfWeek.tue,
        MealSlot.middag,
        recipeId: 'r-other',
      );
      await load(_week(entries: [other]));

      expect(await vm.restoreEntry(removed), isFalse);
      expect(saved, isEmpty);
      expect(vm.plan!.entries.single.id, 'e-other');
    });

    test('restoring into a meal that is now a box returns false', () async {
      final removed = _dish('e-old', DayOfWeek.wed, MealSlot.lunch);
      await load(
        _week(
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.wed): const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.mon,
              portions: 1,
            ),
          },
        ),
      );

      expect(await vm.restoreEntry(removed), isFalse);
      expect(saved, isEmpty);
    });

    test('restoring an entry that is still in the week returns '
        'false', () async {
      final middag = _dish('e-middag', DayOfWeek.tue, MealSlot.middag);
      await load(_week(entries: [middag]));

      expect(await vm.restoreEntry(middag), isFalse);
      expect(saved, isEmpty);
    });

    test('an övrigt dish comes back beside the övrigt dishes there', () async {
      final removed = _dish('e-snack', DayOfWeek.tue, MealSlot.ovrigt);
      final other = _dish(
        'e-fruit',
        DayOfWeek.tue,
        MealSlot.ovrigt,
        recipeId: 'r-fruit',
      );
      await load(_week(entries: [other]));

      expect(await vm.restoreEntry(removed), isTrue);
      expect(saved.single.entries.map((e) => e.id), ['e-fruit', 'e-snack']);
    });

    test('no week returns false', () async {
      expect(
        await vm.restoreEntry(
          _dish('e-middag', DayOfWeek.tue, MealSlot.middag),
        ),
        isFalse,
      );
      expect(await vm.removeEntry('e-middag'), isFalse);
      expect(saved, isEmpty);
    });
  });

  // BUT-2488: a dish's swaps decide what it is judged as.
  group('swaps on a dish', () {
    final sauce = RecipeFactory.build(
      id: 'r-old',
      ingredients: const ['2 dl grädde', '1 msk maizena'],
    );
    final swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf('2 dl grädde'),
      chosen: '2 dl havregrädde',
    );
    WeeklyMenuPlan planned([List<EntryVariant> variants = const []]) => _week(
      entries: [
        _dish(
          'e1',
          DayOfWeek.tue,
          MealSlot.middag,
        ).copyWith(variants: variants),
      ],
    );

    void flag(bool on) {
      final flags = _MockFlags();
      when(() => flags.isEnabled(FeatureFlags.enableDishSwaps)).thenReturn(on);
      prod.ServiceLocator.initialize(DIContainer());
      TestServiceLocator.registerSingleton<FeatureFlagService>(flags);
    }

    tearDown(() async {
      await TestServiceLocator.reset();
      prod.ServiceLocator.reset();
    });

    Future<DishSwapOutcome> swapRows(Map<int, String> swaps) =>
        vm.swapRows(entryId: 'e1', recipe: sauce, swaps: swaps);

    test('are refused and nothing saved while the flag is off', () async {
      flag(false);
      await load(planned());

      expect(
        await swapRows({0: '2 dl havregrädde'}),
        DishSwapOutcome.refused,
      );
      expect(saved, isEmpty);
      expect(vm.plan!.entries.single.variants, isEmpty);
    });

    test('are saved on the dish with the flag on', () async {
      flag(true);
      await load(planned());

      expect(await swapRows({0: '2 dl havregrädde'}), DishSwapOutcome.saved);
      expect(saved.single.entries.single.variants, [swap]);
    });

    test('give a row back in the same save, and that room counts', () async {
      flag(true);
      final starch = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 1,
        lineHash: LineChoices.hashOf('1 msk maizena'),
        chosen: '1 msk potatismjöl',
      );
      await load(
        planned([
          starch,
          for (var i = 2; i <= kMaxWeekVariants; i++)
            EntryVariant(
              ingredientIndex: i,
              lineHash: 'h$i',
              chosen: 'vara $i',
            ),
        ]),
      );

      expect(
        await vm.swapRows(
          entryId: 'e1',
          recipe: sauce,
          swaps: {0: '2 dl havregrädde'},
          back: {1},
        ),
        DishSwapOutcome.saved,
      );
      final kept = saved.single.entries.single.variants;
      expect(kept, contains(swap));
      expect(kept, isNot(contains(starch)));
      expect(kept, hasLength(kMaxWeekVariants));
    });

    test('report failed when the save fails', () async {
      flag(true);
      await load(planned());
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(Exception('offline'));

      expect(await swapRows({0: '2 dl havregrädde'}), DishSwapOutcome.failed);
    });

    test('are refused and nothing saved when the week has no room', () async {
      flag(true);
      await load(
        planned([
          for (var i = 1; i <= kMaxWeekVariants; i++)
            EntryVariant(
              ingredientIndex: i,
              lineHash: 'h$i',
              chosen: 'vara $i',
            ),
        ]),
      );

      expect(
        await swapRows({0: '2 dl havregrädde'}),
        DishSwapOutcome.refused,
      );
      expect(saved, isEmpty);
    });

    test('can be taken away with the flag off', () async {
      flag(false);
      await load(planned([swap]));

      expect(await vm.removeSwaps('e1'), isTrue);
      expect(saved.single.entries.single.variants, isEmpty);
    });

    test('are put back by Ångra with the flag off', () async {
      flag(false);
      await load(planned([swap]));
      await vm.removeSwaps('e1');

      expect(
        await vm.restoreSwaps('e1', rows: {0}, before: [swap]),
        isTrue,
      );
      expect(saved.last.entries.single.variants, [swap]);
    });

    test('Ångra of a new swap leaves the other rows alone', () async {
      const other = EntryVariant(
        ingredientIndex: 3,
        lineHash: 'h3',
        chosen: 'vara 3',
      );
      await load(planned([other, swap]));

      expect(
        await vm.restoreSwaps('e1', rows: {0}, before: [other]),
        isTrue,
      );
      expect(saved.last.entries.single.variants, [other]);
    });

    test('come back with Ångra after "Byt rätt"', () async {
      await load(planned([swap]));
      final before = vm.plan!.entries.single;

      await vm.replaceEntryRecipe(
        entryId: 'e1',
        recipeId: 'r-new',
        recipeTitle: 'Ny',
      );
      expect(saved.last.entries.single.variants, isEmpty, reason: 'premise');
      await vm.replaceEntryRecipe(
        entryId: 'e1',
        recipeId: before.recipeId,
        recipeTitle: before.recipeTitle,
        variants: before.variants,
      );

      expect(saved.last.entries.single.variants, [swap]);
    });

    group('of the week before, for a box of its leftovers', () {
      final lastMonday = DateTime(_monday.year, _monday.month, _monday.day - 7);

      Future<List<EntryVariant>> previous(
        List<List<EntryVariant>> ways, {
        bool readFailed = false,
      }) async {
        await load(planned());
        when(() => service.readWeek(lastMonday)).thenAnswer(
          (_) async => WeeklyMenuPlanRead(
            plan: _week(
              entries: [
                for (final (i, v) in ways.indexed)
                  _dish(
                    'p$i',
                    DayOfWeek.values[i],
                    MealSlot.middag,
                  ).copyWith(variants: v),
              ],
            ),
            readFailed: readFailed,
          ),
        );
        return vm.swapsOfPreviousWeek(sauce);
      }

      test('are what it was cooked with', () async {
        expect(
          await previous([
            [swap],
          ]),
          [swap],
        );
      });

      test('are unreadable when it was cooked two ways', () async {
        expect(
          await previous([
            [swap],
            const [],
          ]),
          [BoxSwaps.unreadable],
        );
      });

      test('are unreadable when that week cannot be read', () async {
        expect(
          await previous([
            [swap],
          ], readFailed: true),
          [BoxSwaps.unreadable],
        );
      });
    });
  });
}
