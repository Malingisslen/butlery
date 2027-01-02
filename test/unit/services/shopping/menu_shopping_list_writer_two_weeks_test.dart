/// BUT-2548: two weeks sent to the list together, from the menu read to the
/// rows on the list and back with Ångra, on a person's own list and on the
/// household's. The week read, the recipes, the pantry and the lists are
/// stand-ins; everything between them is the app's.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/firebase/modules/household_list_merge.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import '../menu/entry_choice_fixtures.dart';
import 'personal_merge_stub.dart';

class _MockPlans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockPantry extends Mock implements PantryService {}

class _MockHousehold extends Mock
    implements FirebaseHouseholdShoppingRepository {}

const _userId = 'erik';
const _w53 = '2026-W53';
const _w01 = '2027-W01';
final _monday53 = DateTime(2026, 12, 28);
final _monday01 = DateTime(2027, 1, 4);
final _now = DateTime(2026, 12, 30, 12);

Recipe _dish(String name, double amount, String unit, {String? food}) => Recipe(
  core: RecipeCore(
    id: name,
    title: name,
    description: '',
    ingredients: ['$amount $unit ${food ?? name}'],
    structuredIngredients: [
      RecipeIngredient(
        amount: amount,
        unit: unit,
        name: food ?? name,
        raw: '$amount $unit ${food ?? name}',
      ),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

final _kaka = butterOrMargarine();

final _recipes = {
  for (final dish in [
    _kaka,
    _dish('gul lök', 3, 'st'),
    _dish('kycklingfilé', 500, 'g'),
    _dish('kycklinggryta', 600, 'g', food: 'kycklingfilé'),
    _dish('pasta', 500, 'g'),
  ])
    dish.id: dish,
};

void main() {
  late MockUnifiedShoppingService shopping;
  late _MockPlans plans;
  late _MockPantry pantry;
  late MenuShoppingListGenerator generator;
  late List<UnifiedShoppingList> writes;
  late bool twoWeeksOn;

  /// The dishes of each week, by week key: (day, recipe id).
  late Map<String, List<(DayOfWeek, String)>> menu;
  late Set<String> unreadable;

  /// Laid over a week as it is read, by week key.
  late Map<String, WeeklyMenuPlan Function(WeeklyMenuPlan week)> asStored;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(
      UnifiedShoppingList(name: 'x', ownerId: 'x', ownerDisplayName: 'x'),
    );
    registerPersonalMergeFallbacks();
  });

  void seed(List<UnifiedShoppingList> lists) => shopping.setShoppingState(
    lists: lists,
    personalLists: [
      for (final l in lists)
        if (l.isPersonal) l,
    ],
  );

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    final authRepo = MockFactory.createAuthRepository(
      isAuthenticated: true,
      userId: _userId,
    );
    TestServiceLocator.registerMock<AuthRepository>(authRepo);
    shopping = MockUnifiedShoppingService();
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    writes = [];
    stubPersonalMerge(shopping, writes);
    when(() => shopping.setActiveList(any())).thenAnswer((_) async => true);
    when(() => shopping.deleteList(any())).thenAnswer((_) async => true);
    when(
      () => shopping.createPersonalList(any(), items: any(named: 'items')),
    ).thenAnswer((invocation) async {
      final name = invocation.positionalArguments.first as String;
      seed([...shopping.lists, _list('created', null, name: name)]);
      return 'created';
    });

    unreadable = {};
    asStored = {};
    menu = {
      _w53: [(DayOfWeek.mon, 'gul lök'), (DayOfWeek.sun, 'kycklingfilé')],
      _w01: [(DayOfWeek.tue, 'gul lök'), (DayOfWeek.mon, 'kycklingfilé')],
    };
    plans = _MockPlans();
    when(() => plans.readWeek(any())).thenAnswer((invocation) async {
      final date = invocation.positionalArguments.first as DateTime;
      final key = IsoWeekUtils.weekKeyOf(date);
      final week = WeeklyMenuPlan.empty(userId: _userId, date: date).copyWith(
        entries: [
          for (final (i, (day, id)) in (menu[key] ?? const []).indexed)
            WeeklyMenuPlanEntry(
              id: '$key-$i',
              day: day,
              slot: MealSlot.middag,
              recipeId: id,
              recipeTitle: id,
            ),
        ],
      );
      return WeeklyMenuPlanRead(
        plan: asStored[key]?.call(week) ?? week,
        readFailed: unreadable.contains(key),
      );
    });
    final recipes = _MockRecipes();
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (invocation) => _recipes[invocation.positionalArguments.first],
    );
    pantry = _MockPantry();
    when(
      () => pantry.watchAll(any()),
    ).thenAnswer((_) => Stream.value(const <PantryItem>[]));
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    twoWeeksOn = true;
    generator = MenuShoppingListGenerator(
      links: MenuShoppingLinks(
        twoWeekMenu: () => twoWeeksOn,
        menuPlans: () => plans,
        recipes: () => recipes,
        auth: () => authRepo,
        pantry: () => pantry,
        shopping: () => shopping,
        analytics: () => null,
      ),
      preferences: preferences,
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  Future<T> at<T>(DateTime now, Future<T> Function() run) =>
      withClock(Clock.fixed(now), run);

  Future<MenuShoppingMergePreview> preview({
    DateTime? from,
    List<DateTime>? also,
    MenuShoppingMergeOptions options = const MenuShoppingMergeOptions(),
  }) async => MenuShoppingListGenerator.preview(
    (await generator.sourceForWeek(
      from ?? _monday53,
      alsoWeeks: also ?? [_monday01],
    ))!,
    const MenuShoppingPantry.read([]),
    options,
  );

  Future<MenuShoppingMergeReceipt> sendBoth() async =>
      (await generator.apply(await preview()))!;

  UnifiedShoppingList stored(String id) =>
      shopping.lists.singleWhere((l) => l.id == id);

  /// (food, first week .. last week, amount, ticked), without order.
  Set<(String, String, double, bool)> show(UnifiedShoppingList list) => {
    for (final row in list.items)
      (
        row.name,
        [?row.origins?.week, ?row.origins?.lastWeek].join('..'),
        row.amount,
        row.bought,
      ),
  };

  void replaceRow(
    String listId,
    bool Function(UnifiedShoppingItem row) which,
    UnifiedShoppingItem Function(UnifiedShoppingItem row) change,
  ) => seed([
    for (final list in shopping.lists)
      list.id != listId
          ? list
          : list.copyWith(
              items: [for (final r in list.items) which(r) ? change(r) : r],
            ),
  ]);

  /// As after a restart: the service knows no list until it is opened.
  void restart() {
    final kept = shopping.lists;
    shopping.setShoppingState(isInitialized: false);
    when(() => shopping.initialize()).thenAnswer((_) async => seed(kept));
  }

  group('after a restart the lists are read before the week is', () {
    test('the sheet offers both weeks and their one list', () {
      return at(_now, () async {
        await sendBoth();
        restart();

        final source = await generator.sourceForWeek(_monday53);

        expect(source!.sent!.weeks, [_w53, _w01]);
        expect(generator.listTargets(_monday53).weekList!.id, 'created');
      });
    });

    test('the follow of a save reaches the list', () {
      return at(_now, () async {
        await sendBoth();
        restart();
        menu[_w01] = [(DayOfWeek.tue, 'pasta')];

        expect(await generator.syncFollowedWeek(_monday01), isNotNull);
      });
    });

    // A live menu's sheet reads no week before it writes.
    test('a write with nothing read first goes to the week\'s list', () {
      return at(_now, () async {
        await sendBoth();
        final merge = await preview();
        restart();

        final receipt = await generator.apply(merge);

        expect(receipt!.listId, 'created');
        expect(receipt.createdList, isFalse);
      });
    });

    test('lists that cannot be read get no second list', () {
      return at(_now, () async {
        await sendBoth();
        final merge = await preview();
        restart();
        when(() => shopping.initialize()).thenAnswer((_) async {});
        clearInteractions(shopping);

        expect(await generator.apply(merge), isNull);

        verifyNever(
          () => shopping.createPersonalList(any(), items: any(named: 'items')),
        );
        verifyNever(() => shopping.applyPersonalMerge(any(), any()));
      });
    });

    test('the week menu\'s marks read the lists once', () {
      return at(_now, () async {
        await sendBoth();
        restart();

        expect(await generator.loadListsForWeekMarks(), isTrue);
        expect(generator.weekSentWith(_monday53), _monday01);
        expect(await generator.loadListsForWeekMarks(), isFalse);
      });
    });

    test('with the switch off the send and the follow open nothing', () {
      return at(_now, () async {
        await sendBoth();
        final kept = shopping.lists;
        twoWeeksOn = false;
        // As on main: the lists are whatever is in memory, opened or not.
        shopping.setShoppingState(isInitialized: false);
        when(() => shopping.initialize()).thenThrow(StateError('opened'));
        clearInteractions(shopping);

        final source = await generator.sourceForWeek(_monday53);
        final receipt = await generator.apply(
          MenuShoppingListGenerator.preview(
            source!,
            const MenuShoppingPantry.read([]),
            const MenuShoppingMergeOptions(),
          ),
        );
        await generator.syncFollowedWeek(_monday53);

        expect(receipt!.listId, kept.single.id);
        verifyNever(() => shopping.initialize());
      });
    });

    test('with the switch off the marks read nothing', () {
      return at(_now, () async {
        restart();
        twoWeeksOn = false;

        expect(await generator.loadListsForWeekMarks(), isFalse);

        verifyNever(() => shopping.initialize());
      });
    });
  });

  group('own list', () {
    test('a new list is named after both weeks and marked with the first', () {
      return at(_now, () async {
        final receipt = await sendBoth();

        expect(receipt.listName, 'Inköpslista vecka 53 och 1');
        expect(receipt.createdList, isTrue);
        final list = stored('created');
        expect(list.generatedForWeek, _w53);
        expect(show(list), {
          ('gul lök', '$_w53..$_w01', 6.0, false),
          ('kycklingfilé', _w53, 500.0, false),
          ('kycklingfilé', _w01, 500.0, false),
        });
        expect(
          generator.listTargets(_monday01).weekList!.id,
          'created',
          reason: 'the second week is on the same list',
        );
      });
    });

    test('an edit in either week keeps both on the list', () {
      return at(_now, () async {
        await sendBoth();
        menu[_w01] = [(DayOfWeek.tue, 'pasta')];

        final receipt = await generator.syncFollowedWeek(_monday01);

        expect(receipt, isNotNull);
        expect(show(stored('created')), {
          ('gul lök', _w53, 3.0, false),
          ('kycklingfilé', _w53, 500.0, false),
          ('pasta', _w01, 500.0, false),
        });
        expect(await generator.syncFollowedWeek(_monday53), isNotNull);
        expect(show(stored('created')), hasLength(3));
      });
    });

    test('a week nobody sent is not taken along by the follow', () {
      return at(_now, () async {
        await generator.apply(await preview(also: const []));
        final before = show(stored('created'));

        expect(await generator.syncFollowedWeek(_monday01), isNull);
        await generator.syncFollowedWeek(_monday53);

        expect(show(stored('created')), before);
        verifyNever(() => plans.readWeek(_monday01));
      });
    });

    test('a save in each week at once is one sync of both', () async {
      await at(_now, sendBoth);
      writes.clear();
      menu[_w01] = [(DayOfWeek.tue, 'pasta')];

      fakeAsync((async) {
        final saves = StreamController<DateTime>();
        generator.followMenuSaves(saves.stream);
        saves
          ..add(_monday53)
          ..add(_monday01);
        async.elapse(const Duration(seconds: 3));

        expect(writes, hasLength(1));
        expect(
          show(stored('created')),
          contains(('pasta', _w01, 500.0, false)),
        );
      }, initialTime: _now);
    });

    test('nothing is written when one of the weeks cannot be read', () {
      return at(_now, () async {
        await sendBoth();
        writes.clear();
        unreadable = {_w53};
        menu[_w01] = const [];

        expect(await generator.syncFollowedWeek(_monday01), isNull);
        expect(writes, isEmpty);
      });
    });

    test('a tick between the sheet and the button is not bought again', () {
      return at(_now, () async {
        await generator.apply(await preview(also: const []));
        final merge = await preview();
        // Premise: the sheet was opened before the tick.
        expect(
          merge.lines.singleWhere((l) => l.name == 'gul lök').amount,
          6,
        );
        replaceRow(
          'created',
          (r) => r.name == 'gul lök',
          (r) => r.copyWith(bought: true),
        );

        await generator.apply(merge);

        expect(
          show(stored('created')).where((r) => r.$1 == 'gul lök').toSet(),
          {('gul lök', '', 3.0, true), ('gul lök', _w01, 3.0, false)},
        );
      });
    });

    test('nor does it take another purchase off a week on its own', () {
      return at(_now, () async {
        menu[_w53] = [
          (DayOfWeek.mon, 'kycklingfilé'),
          (DayOfWeek.sun, 'kycklingfilé'),
        ];
        await generator.apply(await preview(also: const []));
        // Sunday's chicken was bought and put in the pantry, but the sheet
        // was opened before its row showed the tick.
        final merge = MenuShoppingListGenerator.preview(
          (await generator.sourceForWeek(_monday53))!,
          MenuShoppingPantry.read([
            PantryItem(
              id: 'p',
              ingredientName: 'kycklingfilé',
              quantity: 500,
              unit: 'g',
              location: PantryLocation.fridge,
              addedAt: _now,
              addedAtKnown: true,
            ),
          ]),
          const MenuShoppingMergeOptions(),
        );
        replaceRow(
          'created',
          (r) => r.origins!.part == 2,
          (r) => r.copyWith(bought: true),
        );

        await generator.apply(merge);

        expect(
          [
            for (final r in stored('created').items)
              (r.origins!.part, r.bought),
          ],
          [(1, false), (2, true)],
        );
      });
    });

    test('once week 53 has ended, week 1 still finds the list and buys only '
        'its own', () async {
      await at(_now, sendBoth);
      await at(DateTime(2027, 1, 5, 12), () async {
        menu[_w01] = [(DayOfWeek.sat, 'kycklingfilé'), ...menu[_w01]!];
        final receipt = await generator.syncFollowedWeek(_monday01);

        expect(receipt!.listId, 'created');
        expect(stored('created').generatedForWeek, _w53);
        expect(show(stored('created')), {
          ('gul lök', _w01, 3.0, false),
          ('kycklingfilé', _w53, 500.0, false),
          ('kycklingfilé', _w01, 500.0, false),
        });
        expect(
          stored('created').items.where((r) => r.name == 'kycklingfilé'),
          hasLength(3),
          reason: 'Monday and Saturday of week 1 are two purchases',
        );
        verifyNever(() => shopping.createPersonalList('Inköpslista vecka 1'));
      });
    });

    group('when only week 1 has a list', () {
      setUp(
        () => at(_now, () async {
          seed([_list('own01', _w01, name: 'Inköpslista vecka 1')]);
          await generator.apply(await preview(from: _monday01, also: const []));
          replaceRow(
            'own01',
            (r) => r.name == 'kycklingfilé',
            (r) => r.copyWith(bought: true),
          );
        }),
      );

      test('both weeks get a new list named after them, and week 1\'s keeps '
          'what is ticked, which is not bought again', () {
        return at(_now, () async {
          final targets = generator.listTargets(
            _monday53,
            alsoWeeks: [_monday01],
          );
          expect(targets.weekList, isNull);
          expect(targets.newWeekListName, 'Inköpslista vecka 53 och 1');
          final merge = await preview();
          expect(
            merge.lines.where((l) => l.name == 'kycklingfilé'),
            hasLength(1),
            reason: 'the sheet knows what is ticked before anything is written',
          );

          final receipt = await generator.apply(merge);

          expect(receipt!.listId, 'created');
          expect(receipt.others.map((o) => o.listId), ['own01']);
          expect(stored('created').generatedForWeek, _w53);
          expect(show(stored('created')), {
            ('gul lök', '$_w53..$_w01', 6.0, false),
            ('kycklingfilé', _w53, 500.0, false),
          });
          expect(show(stored('own01')), {('kycklingfilé', '', 500.0, true)});
        });
      });

      test('with nobody home either week its rows come off, and no empty '
          'list is made', () {
        return at(_now, () async {
          for (final (week, days) in [
            (_w53, [DayOfWeek.mon, DayOfWeek.sun]),
            (_w01, [DayOfWeek.tue, DayOfWeek.mon]),
          ]) {
            asStored[week] = (plan) => plan.copyWith(
              presenceBySlot: {
                for (final day in days) day: {MealSlot.middag: const []},
              },
            );
          }
          final merge = await preview();
          expect(merge.source.isEmpty, isTrue, reason: 'premise');
          expect(
            generator.weekListHasRowsFrom(
              _monday53,
              ShoppingRowOrigin.plan,
              alsoWeeks: [_monday01],
              nothingToBuy: true,
            ),
            isTrue,
            reason: 'the sheet opens, so the rows can come off',
          );

          final receipt = await generator.apply(merge);

          expect(receipt!.listId, 'own01');
          expect(shopping.lists, hasLength(1));
          expect(show(stored('own01')), {('kycklingfilé', '', 500.0, true)});
        });
      });

      test('Ångra deletes the new list and gives week 1 its rows back', () {
        return at(_now, () async {
          final before = show(stored('own01'));
          final receipt = await sendBoth();
          expect(show(stored('own01')), isNot(before));

          expect(await generator.undo(receipt), isTrue);

          verify(() => shopping.deleteList('created')).called(1);
          expect(show(stored('own01')), before);
        });
      });
    });

    group('week 1 is read by the same rules as week 53:', () {
      test('nothing is bought for a meal nobody is home for', () {
        return at(_now, () async {
          asStored[_w01] = (week) => week.copyWith(
            presenceBySlot: {
              DayOfWeek.tue: {MealSlot.middag: const <String>[]},
            },
          );
          await sendBoth();
          expect(show(stored('created')), {
            ('gul lök', _w53, 3.0, false),
            ('kycklingfilé', _w53, 500.0, false),
            ('kycklingfilé', _w01, 500.0, false),
          });

          // The follow reads it the same way.
          asStored[_w53] = (week) => week.copyWith(
            presenceBySlot: {
              DayOfWeek.mon: {MealSlot.middag: const <String>[]},
            },
          );
          await generator.syncFollowedWeek(_monday01);
          expect(show(stored('created')), {
            ('kycklingfilé', _w53, 500.0, false),
            ('kycklingfilé', _w01, 500.0, false),
          });
        });
      });

      test('a chosen alternative is bought in its own week only', () {
        return at(_now, () async {
          menu = {
            _w53: [(DayOfWeek.mon, 'kaka')],
            _w01: [(DayOfWeek.tue, 'kaka')],
          };
          asStored[_w01] = (week) => week.copyWith(
            entries: [
              for (final dish in week.entries)
                dish.copyWith(
                  variants: [
                    EntryVariant(
                      ingredientIndex: 0,
                      lineHash: LineChoices.hashOf(smorEllerMargarin),
                      chosen: 'margarin',
                      reasonKey: 'mjölk',
                    ),
                  ],
                ),
            ],
          );

          await sendBoth();

          expect(
            show(stored('created')),
            containsAll([
              ('smör', _w53, 50.0, false),
              ('margarin', _w01, 50.0, false),
            ]),
          );
          expect(
            [for (final row in stored('created').items) row.name],
            isNot(contains('smör eller margarin')),
          );
        });
      });
    });

    group('when each week already has a list', () {
      setUp(
        () => at(_now, () async {
          await generator.apply(await preview(also: const []));
          seed([
            stored('created').copyWith(name: 'Vecka 53'),
            _list('own01', _w01),
          ]);
          final alone = await preview(from: _monday01, also: const []);
          await generator.apply(alone);
          replaceRow(
            'own01',
            (r) => r.name == 'kycklingfilé',
            (r) => r.copyWith(bought: true),
          );
          seed([
            for (final list in shopping.lists)
              list.id == 'own01'
                  ? list.copyWith(
                      items: [
                        ...list.items,
                        UnifiedShoppingItem(
                          id: 'mine',
                          name: 'ljus',
                          amount: 1,
                        ),
                      ],
                    )
                  : list,
          ]);
        }),
      );

      test('the food moves to the first list, ticked food is not bought '
          'again, and the person\'s own rows stay', () {
        return at(_now, () async {
          await sendBoth();

          expect(show(stored('created')), {
            ('gul lök', '$_w53..$_w01', 6.0, false),
            ('kycklingfilé', _w53, 500.0, false),
          });
          expect(show(stored('own01')), {
            ('kycklingfilé', '', 500.0, true),
            ('ljus', '', 1.0, false),
          });
        });
      });

      test('Ångra puts both lists back', () {
        return at(_now, () async {
          final before = (show(stored('created')), show(stored('own01')));
          final receipt = await sendBoth();
          expect(show(stored('own01')), isNot(before.$2));

          expect(await generator.undo(receipt), isTrue);

          expect(show(stored('created')), before.$1);
          expect(show(stored('own01')), before.$2);
        });
      });

      test('a list that could not be emptied does not lose the receipt', () {
        return at(_now, () async {
          when(
            () => shopping.applyPersonalMerge('own01', any()),
          ).thenThrow(StateError('offline'));

          final receipt = await generator.apply(await preview());

          expect(receipt!.listId, 'created');
          expect(receipt.others, isEmpty);
        });
      });
    });

    group('with a row for each dish, on a list of its own for week 1', () {
      const apart = MenuShoppingMergeOptions(
        mergeDuplicates: false,
        subtractPantry: false,
      );

      /// Sends [dishes] for week 1 to its own list, ticks its row number
      /// [ticked], and then sends both weeks.
      Future<Set<(String, String, double, bool)>> sentAfterTick(
        List<(DayOfWeek, String)> dishes,
        int ticked,
      ) async {
        menu = {
          _w53: [(DayOfWeek.mon, 'pasta')],
          _w01: dishes,
        };
        seed([_list('created', _w53), _list('own01', _w01)]);
        await generator.apply(
          await preview(from: _monday01, also: const [], options: apart),
        );
        final id = stored('own01').items[ticked].id;
        replaceRow(
          'own01',
          (r) => r.id == id,
          (r) => r.copyWith(bought: true),
        );

        await generator.apply(await preview(options: apart));

        expect(
          stored('own01').items.map((r) => r.id),
          [id],
          reason: 'only the ticked row stays on the old list',
        );
        return show(stored('created'));
      }

      for (final (ticked, left) in [(0, 500.0), (1, 600.0)]) {
        test('the dish whose food was not bought is still bought, row '
            '$ticked ticked', () {
          return at(_now, () async {
            expect(
              await sentAfterTick([
                (DayOfWeek.mon, 'kycklinggryta'),
                (DayOfWeek.tue, 'kycklingfilé'),
              ], ticked),
              {
                ('pasta', _w53, 500.0, false),
                ('kycklingfilé', _w01, left, false),
              },
            );
          });
        });
      }

      for (final (food, amount) in [
        ('kycklingfilé', 500.0),
        ('gul lök', 3.0),
      ]) {
        test('one dish on two days, bought for one of them: $food', () {
          return at(_now, () async {
            expect(
              await sentAfterTick([
                (DayOfWeek.mon, food),
                (DayOfWeek.tue, food),
              ], 0),
              {
                ('pasta', _w53, 500.0, false),
                (food, _w01, amount, false),
              },
            );
          });
        });
      }
    });

    group('the list for week 1 changes after the first list is written, '
        'before its own write', () {
      /// Lets [bought] or [amount] land on the rows [which] names just before
      /// own01 is written, as a tick or an edit on another phone does.
      void landing(
        bool Function(UnifiedShoppingItem row) which, {
        bool? bought,
        double? amount,
      }) {
        when(() => shopping.applyPersonalMerge('own01', any())).thenAnswer((
          invocation,
        ) async {
          replaceRow(
            'own01',
            which,
            (r) => r.copyWith(bought: bought, amount: amount),
          );
          final list = stored('own01');
          final write =
              (invocation.positionalArguments[1] as PersonalMergeRequest).sync(
                list.items,
              );
          final gone = {for (final row in write.remove) row.id};
          final next = list.copyWith(
            items: [
              for (final row in list.items)
                if (!gone.contains(row.id)) row,
            ],
          );
          seed([
            for (final l in shopping.lists) l.id == next.id ? next : l,
          ]);
          return PersonalMergeResult(
            list: next,
            added: write.add,
            removed: write.remove,
            concurrentChange: true,
          );
        });
      }

      int syncsOf(String listId) => verify(
        () => shopping.applyPersonalMerge(listId, any()),
      ).callCount;

      setUp(
        () => at(_now, () async {
          seed([_list('created', _w53), _list('own01', _w01)]);
          await generator.apply(await preview(from: _monday01, also: const []));
        }),
      );

      test('a tick there is counted at once, and Ångra takes back both '
          'writes', () {
        return at(_now, () async {
          landing((r) => true, bought: true);
          clearInteractions(shopping);

          final receipt = await sendBoth();

          expect(show(stored('created')), {
            ('gul lök', _w53, 3.0, false),
            ('kycklingfilé', _w53, 500.0, false),
          });
          expect(syncsOf('created'), 2);
          expect(show(stored('own01')), {
            ('gul lök', '', 3.0, true),
            ('kycklingfilé', '', 500.0, true),
          });
          expect(
            {for (final row in stored('created').items) row.id},
            receipt.addedItemIds.toSet(),
          );
          expect(receipt.removedItems, isEmpty);
          expect(receipt.changedItems, isEmpty);

          expect(await generator.undo(receipt), isTrue);
          expect(show(stored('created')), isEmpty);
        });
      });

      test('a row changed by hand there, not ticked, is counted too, and Ångra '
          'keeps the change', () {
        return at(_now, () async {
          landing((r) => r.name == 'kycklingfilé', amount: 200);
          clearInteractions(shopping);

          final receipt = await sendBoth();

          expect(syncsOf('created'), 2);
          expect(show(stored('created')), {
            ('gul lök', '$_w53..$_w01', 6.0, false),
            ('kycklingfilé', _w53, 500.0, false),
          });
          expect(show(stored('own01')), {('kycklingfilé', '', 200.0, false)});

          expect(await generator.undo(receipt), isTrue);
          expect(show(stored('created')), isEmpty);
          expect(show(stored('own01')), {
            ('gul lök', '', 3.0, false),
            ('kycklingfilé', '', 200.0, false),
          });
        });
      });

      test('nothing ticked is one write to the first list', () {
        return at(_now, () async {
          landing((r) => false, bought: true);
          clearInteractions(shopping);

          await sendBoth();

          expect(syncsOf('created'), 1);
        });
      });

      test('when the second try fails the food is on both lists, and the '
          'receipt is kept', () {
        return at(_now, () async {
          landing((r) {
            when(
              () => shopping.applyPersonalMerge('created', any()),
            ).thenThrow(StateError('offline'));
            return true;
          }, bought: true);

          final receipt = await sendBoth();

          expect(receipt.listId, 'created');
          expect(
            show(stored('created')),
            contains(('kycklingfilé', _w01, 500.0, false)),
          );
        });
      });

      test('food whose tick is taken back there is never on neither list', () {
        return at(_now, () async {
          bool isChicken(UnifiedShoppingItem r) => r.name == 'kycklingfilé';
          replaceRow('own01', isChicken, (r) => r.copyWith(bought: true));
          landing(isChicken, bought: false);

          await sendBoth();

          expect(
            show(stored('own01')),
            {('kycklingfilé', '', 500.0, false)},
            reason: 'the first list was written as if it was bought',
          );

          stubPersonalMerge(shopping, writes);
          await generator.syncFollowedWeek(_monday53);
          expect(
            show(stored('created')),
            contains(('kycklingfilé', _w01, 500.0, false)),
          );
          expect(show(stored('own01')), isEmpty);
        });
      });
    });

    test('a follow that empties the other list is undone on both', () {
      return at(_now, () async {
        seed([_list('created', _w53), _list('own01', _w01)]);
        await generator.apply(
          await preview(from: _monday01, also: const []),
        );
        replaceRow('own01', (r) => true, (r) => r.copyWith(bought: true));
        await sendBoth();
        // Not bought after all: the next follow moves the chicken.
        replaceRow(
          'own01',
          (r) => r.name == 'kycklingfilé',
          (r) => r.copyWith(bought: false),
        );
        final before = (show(stored('created')), show(stored('own01')));

        await generator.syncFollowedWeek(_monday01);
        expect(show(stored('own01')), {('gul lök', '', 3.0, true)});
        expect(show(stored('created')), isNot(before.$1));

        final notice = await generator.takeFollowNotice('created');
        expect(await generator.undoFollow(notice!), isTrue);
        expect(show(stored('created')), before.$1);
        expect(show(stored('own01')), before.$2);
      });
    });

    test('rows put on another list of the person\'s name no week', () {
      return at(_now, () async {
        seed([_list('other', null)]);

        await generator.apply(await preview(), targetListId: 'other');

        for (final row in stored('other').items) {
          expect(row.origins!.toMap().keys, isNot(contains('week')));
          expect(row.origins!.sent, isNull);
          expect(row.origins!.entries.map((e) => e.week), everyElement(isNull));
        }
      });
    });
  });

  group('household list', () {
    late _MockHousehold repository;
    late UnifiedShoppingList household;

    setUp(() {
      repository = _MockHousehold();
      when(() => repository.householdId).thenReturn('hh1');
      when(
        () => repository.writeSync(
          add: any(named: 'add'),
          update: any(named: 'update'),
          remove: any(named: 'remove'),
        ),
      ).thenAnswer((_) async {});
      household = UnifiedShoppingList(
        id: UnifiedShoppingList.householdListId,
        name: 'Hushållet',
        ownerId: 'hh1',
        ownerDisplayName: '',
        items: [UnifiedShoppingItem(id: 'typed', name: 'ljus', amount: 1)],
        type: ListType.household,
      );
      seed([household]);
      // The household's own merge, on the rows the app shows at that moment.
      when(() => shopping.applyPersonalMerge(any(), any())).thenAnswer((
        invocation,
      ) async {
        final result = await HouseholdListMerge.apply(
          repository,
          stored(UnifiedShoppingList.householdListId),
          invocation.positionalArguments[1] as PersonalMergeRequest,
        );
        seed([result.list]);
        return result;
      });
    });

    UnifiedShoppingList now() => stored(UnifiedShoppingList.householdListId);

    test('each row keeps its own week, and a new send writes nothing', () {
      return at(_now, () async {
        await sendBoth();
        expect(show(now()), {
          ('ljus', '', 1.0, false),
          ('gul lök', '$_w53..$_w01', 6.0, false),
          ('kycklingfilé', _w53, 500.0, false),
          ('kycklingfilé', _w01, 500.0, false),
        });

        clearInteractions(repository);
        await generator.syncFollowedWeek(_monday01);
        final sync = verify(
          () => repository.writeSync(
            add: captureAny(named: 'add'),
            update: captureAny(named: 'update'),
            remove: captureAny(named: 'remove'),
          ),
        ).captured;
        expect(sync, everyElement(isEmpty));
      });
    });

    test('two phones give the same rows the same ids', () {
      return at(_now, () async {
        await sendBoth();
        final first = {for (final r in now().items) r.id};
        seed([household]);
        await sendBoth();
        expect({for (final r in now().items) r.id}, first);
        expect(first, hasLength(4));
      });
    });

    test('a tick between the sheet and the button is not bought again', () {
      return at(_now, () async {
        await generator.apply(await preview(also: const []));
        final merge = await preview();
        replaceRow(
          household.id,
          (r) => r.name == 'gul lök',
          (r) => r.copyWith(bought: true),
        );

        await generator.apply(merge);

        expect(show(now()).where((r) => r.$1 == 'gul lök').toSet(), {
          ('gul lök', _w53, 3.0, true),
          ('gul lök', _w01, 3.0, false),
        });
      });
    });

    test('trips read for one of the weeks are laid over both, and over the '
        'follow', () {
      return at(_now, () async {
        final laidOver = <DateTime>[];
        WeeklyMenuPlan overlay(WeeklyMenuPlan plan) {
          laidOver.add(plan.weekStartDate);
          return plan;
        }

        await generator.apply(await preview());
        await generator.sourceForWeek(_monday01, overlay: overlay);
        expect(laidOver, [_monday53, _monday01]);

        laidOver.clear();
        await generator.syncFollowedWeek(_monday53);
        expect(laidOver, [_monday53, _monday01]);
      });
    });
  });
}

UnifiedShoppingList _list(String id, String? week, {String name = 'Lista'}) =>
    UnifiedShoppingList(
      id: id,
      name: name,
      ownerId: _userId,
      ownerDisplayName: 'E',
      generatedForWeek: week,
    );
