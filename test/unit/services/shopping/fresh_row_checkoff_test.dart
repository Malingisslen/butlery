/// BUT-2545: the week's follow after one of a fresh food's two rows is ticked,
/// with "Lägg köpta varor i skafferiet" on and off, on the person's own list
/// and the household's. The tick runs through the real check-off service.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/fake_field_value_platform.dart';
import '../../../test_support/pantry_age_rows.dart';
import 'personal_merge_stub.dart';

class _MenuPlans extends Mock implements WeeklyMenuPlanService {}

class _Pantry extends Mock implements PantryService {}

class _Users extends Mock implements UserService {}

const _uid = 'u1';

String _line(double? grams) =>
    grams == null ? 'kycklingfilé' : '$grams g kycklingfilé';

Recipe _chicken(String id, double? grams) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: [_line(grams)],
    structuredIngredients: [
      RecipeIngredient(
        amount: grams,
        unit: 'g',
        name: 'kycklingfilé',
        raw: _line(grams),
      ),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

WeeklyMenuPlanEntry _on(DayOfWeek day, String recipeId) => WeeklyMenuPlanEntry(
  id: recipeId,
  day: day,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: recipeId,
);

void main() {
  late MockUnifiedShoppingService shopping;
  late _MenuPlans menus;
  late List<PantryItem> atHome;
  late MenuShoppingListGenerator generator;
  late List<UnifiedShoppingList> writes;
  late _Pantry pantry;

  setUpAll(() {
    installFakeFieldValuePlatform();
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(UnifiedShoppingItem(name: 'x', amount: 1));
    registerPersonalMergeFallbacks();
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    final auth = MockFactory.createAuthRepository(
      isAuthenticated: true,
      userId: _uid,
    );
    TestServiceLocator.registerMock<AuthRepository>(auth);
    shopping = MockUnifiedShoppingService();
    writes = [];
    stubPersonalMerge(shopping, writes);
    menus = _MenuPlans();
    final recipes = MockUnifiedRecipeService()
      ..setRecipeState(
        recipes: [
          _chicken('gryta', 600),
          _chicken('wok', 800),
          _chicken('sallad', null),
        ],
      );
    pantry = _Pantry();
    when(() => pantry.watchAll(_uid)).thenAnswer((_) => Stream.value(atHome));
    when(() => pantry.watchAllWithSource(_uid)).thenAnswer(
      (_) => Stream.value((items: atHome, fromCache: false)),
    );
    when(() => pantry.writeRows(any(), any())).thenAnswer((inv) async {
      final rows = inv.positionalArguments[1] as List<PantryRowChange>;
      final after = {for (final row in rows) row.itemId: row.after!};
      atHome = [for (final item in atHome) after[item.id] ?? item];
    });
    when(
      () => pantry.addFromShoppingItem(
        any(),
        any(),
        withAmount: any(named: 'withAmount'),
      ),
    ).thenAnswer((inv) async {
      final item = inv.positionalArguments[1] as UnifiedShoppingItem;
      final withAmount = inv.namedArguments[#withAmount] == true;
      final added = agedRow(
        item.name,
        quantity: withAmount ? item.amount : null,
        unit: item.unit,
        addedAt: clock.now(),
      );
      atHome = [...atHome, added];
      return added;
    });
    when(() => pantry.receiptFor(any(), any())).thenAnswer(
      (inv) async => PantryCheckoffReceipt(
        inv.positionalArguments[1] as List<PantryRowChange>,
      ),
    );
    generator = MenuShoppingListGenerator(
      links: MenuShoppingLinks(
        menuPlans: () => menus,
        recipes: () => recipes,
        auth: () => auth,
        pantry: () => pantry,
        shopping: () => shopping,
        analytics: () => null,
      ),
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  void plan(List<WeeklyMenuPlanEntry> entries) =>
      when(() => menus.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan(
            id: 'p',
            userId: _uid,
            weekStartDate: DateTime(2026, 12, 14),
            entries: entries,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
          readFailed: false,
        ),
      );

  void store(UnifiedShoppingList list) => shopping.setShoppingState(
    lists: [list],
    personalLists: [if (list.isPersonal) list],
  );

  ShoppingCheckoffPantryService checkoffService({required bool fillsPantry}) {
    final users = _Users();
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: _uid,
        displayName: 'T',
        email: 't@example.com',
        joinedAt: DateTime(2024),
        lastActiveAt: DateTime(2024),
        autoAddBoughtToPantry: fillsPantry,
        pantryAutoAddPrompted: true,
      ),
    );
    return ShoppingCheckoffPantryService(
      pantryService: pantry,
      userService: users,
    );
  }

  Future<void> tick(
    UnifiedShoppingItem row,
    UnifiedShoppingItem ticked, {
    required bool fillsPantry,
  }) async {
    final checkoff = checkoffService(fillsPantry: fillsPantry);
    await checkoff.onItemCheckedOff(_uid, ticked, wasBought: row.bought);
    await checkoff.dispose();
  }

  for (final type in [ListType.personal, ListType.household]) {
    for (final fillsPantry in [true, false]) {
      for (final home in [0.0, 600.0]) {
        test('${type.name} list, pantry filling ${fillsPantry ? 'on' : 'off'}, '
            '${home.toInt()} g at home: Sunday\'s 800 g ticked leaves '
            '${home == 0 ? 'Tuesday\'s 600 g' : 'nothing'} to buy', () async {
          await withClock(Clock.fixed(kPantryNow), () async {
            atHome = [
              if (home > 0)
                agedRow('kycklingfilé', quantity: home, unit: 'g', daysAgo: 1),
            ];
            final household = type == ListType.household;
            store(
              UnifiedShoppingList(
                id: household ? UnifiedShoppingList.householdListId : 'own',
                name: 'l',
                ownerId: _uid,
                ownerDisplayName: '',
                type: type,
                generatedForWeek: household ? null : '2026-W51',
              ),
            );
            final week = [
              _on(DayOfWeek.tue, 'gryta'),
              _on(DayOfWeek.sun, 'wok'),
            ];
            plan(week);
            await generator.generateForWeek(kPantryNow);
            final list = writes.last;
            final sunday = list.items.singleWhere((i) => i.origins!.part == 2);
            expect(sunday.amount, 800);

            final ticked = sunday.copyWith(bought: true);
            store(
              list.copyWith(
                items: [
                  for (final row in list.items)
                    if (row.id == sunday.id) ticked else row,
                ],
              ),
            );
            await tick(sunday, ticked, fillsPantry: fillsPantry);

            // Another change of the week sends it again.
            await generator.syncFollowedWeek(kPantryNow);

            final rows = shopping.lists.single.items;
            expect(
              [
                for (final row in rows)
                  (row.origins!.part, row.amount, row.bought),
              ],
              unorderedEquals([
                if (home == 0) (1, 600.0, false),
                (2, 800.0, true),
              ]),
            );
          });
        });
      }
    }
  }

  // The bought row stands first on the list, so a sync that lets any row of
  // the food answer for Sunday's part would take Sunday's row off.
  for (final type in [ListType.personal, ListType.household]) {
    for (final fillsPantry in [true, false]) {
      test('${type.name} list, pantry filling ${fillsPantry ? 'on' : 'off'}: '
          'Tuesday\'s ticked leaves Sunday\'s row on the list', () async {
        await withClock(Clock.fixed(kPantryNow), () async {
          atHome = [];
          final household = type == ListType.household;
          store(
            UnifiedShoppingList(
              id: household ? UnifiedShoppingList.householdListId : 'own',
              name: 'l',
              ownerId: _uid,
              ownerDisplayName: '',
              type: type,
              generatedForWeek: household ? null : '2026-W51',
            ),
          );
          plan([_on(DayOfWeek.tue, 'gryta'), _on(DayOfWeek.sun, 'wok')]);
          await generator.generateForWeek(kPantryNow);
          final list = writes.last;
          final tuesday = list.items.singleWhere((i) => i.origins!.part == 1);
          final sunday = list.items.singleWhere((i) => i.origins!.part == 2);

          final ticked = tuesday.copyWith(bought: true);
          store(list.copyWith(items: [ticked, sunday]));
          await tick(tuesday, ticked, fillsPantry: fillsPantry);

          await generator.syncFollowedWeek(kPantryNow);

          expect(
            [
              for (final row in shopping.lists.single.items)
                (row.id, row.origins!.part, row.amount, row.bought),
            ],
            unorderedEquals([
              (tuesday.id, 1, 600.0, true),
              (sunday.id, 2, 800.0, false),
            ]),
          );
        });
      });
    }
  }

  for (final (name, sundayDish, tuesdayBought) in [
    (
      'Tuesday\'s ticked with pantry filling off: Sunday stays off',
      'wok',
      true,
    ),
    ('Sunday\'s has no amount: Tuesday\'s open row stays', 'sallad', false),
  ]) {
    test('"Har hemma" on Sunday\'s row, $name', () async {
      await withClock(Clock.fixed(kPantryNow), () async {
        atHome = [];
        store(
          UnifiedShoppingList(
            id: 'own',
            name: 'l',
            ownerId: _uid,
            ownerDisplayName: '',
            type: ListType.personal,
            generatedForWeek: '2026-W51',
          ),
        );
        plan([_on(DayOfWeek.tue, 'gryta'), _on(DayOfWeek.sun, sundayDish)]);
        await generator.generateForWeek(kPantryNow);
        final list = writes.last;
        final sunday = list.items.singleWhere((i) => i.origins!.part == 2);
        final tuesday = list.items
            .singleWhere((i) => i.origins!.part == 1)
            .copyWith(bought: tuesdayBought);

        final checkoff = checkoffService(fillsPantry: false);
        await checkoff.haveAtHome(_uid, sunday, rows: [tuesday, sunday]);
        await checkoff.dispose();
        store(list.copyWith(items: [tuesday]));

        await generator.syncFollowedWeek(kPantryNow);

        expect(
          [
            for (final row in shopping.lists.single.items)
              (row.origins!.part, row.amount, row.bought),
          ],
          [(1, 600.0, tuesdayBought)],
        );
      });
    });
  }
}
