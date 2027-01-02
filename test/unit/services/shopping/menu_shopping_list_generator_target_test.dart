/// Meny till lista B (Malin 2026-12-07): the merge sheet may send the week's
/// rows to another personal list. Pins what `apply(targetListId:)` writes:
/// - the rows are only added; nothing already on the list is changed or
///   taken off, and the list is never marked as the week's list;
/// - the week's list and the cart's mark stay about the week's list;
/// - Ångra takes back exactly the added rows and never deletes the list;
/// - a list that is not personal, or follows another week, is refused.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'personal_merge_stub.dart';

const _userId = 'target-user';
const _weekKey = '2026-W24';
final _date = DateTime(2026, 6, 10);

Recipe _recipe(String id, List<RecipeIngredient> entries) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: entries.map((e) => e.raw).toList(),
    structuredIngredients: entries,
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

RecipeIngredient _ing(double amount, String unit, String name) =>
    RecipeIngredient(
      amount: amount,
      unit: unit,
      name: name,
      raw: '$amount $unit $name',
    );

/// Two dishes, three rows: gul lök (folded), mjölk, pasta.
MenuShoppingMergePreview _merge() => MenuShoppingListGenerator.preview(
  MenuShoppingListGenerator.sourceForMenu({
    'Middag': [
      _recipe('r1', [_ing(1, 'st', 'gul lök'), _ing(2, 'dl', 'mjölk')]),
      _recipe('r2', [_ing(1, 'st', 'gul lök'), _ing(500, 'g', 'pasta')]),
    ],
  }, _date),
  const MenuShoppingPantry.read([]),
  const MenuShoppingMergeOptions(),
);

UnifiedShoppingList _list(
  String id,
  String name, {
  String? week,
  List<UnifiedShoppingItem> items = const [],
  List<String>? menuItemIds,
}) => UnifiedShoppingList(
  id: id,
  name: name,
  ownerId: _userId,
  ownerDisplayName: 'Test',
  items: items,
  generatedForWeek: week,
  menuItemIds: menuItemIds,
);

void main() {
  late MockUnifiedShoppingService shopping;
  late MenuShoppingListGenerator generator;
  late List<UnifiedShoppingList> writes;
  late AuthRepository authRepo;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(
      UnifiedShoppingList(name: 'x', ownerId: 'x', ownerDisplayName: 'x'),
    );
    registerPersonalMergeFallbacks();
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    authRepo = MockFactory.createAuthRepository(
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
    generator = MenuShoppingListGenerator(
      links: MenuShoppingLinks(
        menuPlans: () => throw StateError('not used by the merge'),
        recipes: () => throw StateError('not used by the merge'),
        auth: () => authRepo,
        pantry: () => throw StateError('not used by the merge'),
        shopping: () => shopping,
        analytics: () => null,
      ),
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  void seed(List<UnifiedShoppingList> lists) =>
      shopping.setShoppingState(lists: lists, personalLists: lists);

  group('apply into a list the user picked', () {
    test(
      'adds the rows beside everything on it, changes and removes '
      'nothing, does not mark it as the week\'s list, and opens it',
      () async {
        final own = UnifiedShoppingItem(id: 'own', name: 'kaffe', amount: 1);
        // A row an earlier pick added, with the same ingredient as this week.
        final earlier = UnifiedShoppingItem(
          id: 'earlier',
          name: 'mjölk',
          unit: 'dl',
          amount: 5,
        );
        seed([
          _list(
            'coop',
            'Coop',
            items: [own, earlier],
            menuItemIds: const ['earlier'],
          ),
        ]);

        final receipt = await generator.apply(_merge(), targetListId: 'coop');

        expect(receipt, isNotNull);
        expect(receipt!.listId, 'coop');
        expect(receipt.listName, 'Coop');
        expect(receipt.itemCount, 3);
        expect(receipt.createdList, isFalse);
        expect(receipt.removedItems, isEmpty);
        expect(receipt.changedItems, isEmpty);
        expect(receipt.updatedList, isFalse, reason: 'the snackbar says added');
        expect(receipt.onChosenList, isTrue);
        expect(
          receipt.withUsedUp(null).onChosenList,
          isTrue,
          reason: 'also when "Slut" took something out of the pantry',
        );

        final written = writes.single;
        expect(written.id, 'coop');
        expect(written.generatedForWeek, isNull);
        expect(written.items, hasLength(5));
        expect(written.items.firstWhere((i) => i.id == 'own'), own);
        expect(written.items.firstWhere((i) => i.id == 'earlier'), earlier);
        final added = written.items.where(
          (i) => receipt.addedItemIds.contains(i.id),
        );
        expect(
          added.map((i) => i.generatedFrom),
          everyElement(isNull),
          reason: 'no sync keeps these rows in step, so none is stamped',
        );
        verify(() => shopping.setActiveList('coop')).called(1);
        verifyNever(
          () => shopping.createPersonalList(any(), items: any(named: 'items')),
        );
      },
    );

    test(
      'Ångra takes back exactly the added rows and keeps the list',
      () async {
        final own = UnifiedShoppingItem(id: 'own', name: 'kaffe', amount: 1);
        seed([
          _list('coop', 'Coop', items: [own]),
        ]);

        final receipt = await generator.apply(_merge(), targetListId: 'coop');
        final undone = await generator.undo(receipt!);

        expect(undone, isTrue);
        expect(writes.last.items.map((i) => i.id), ['own']);
        verifyNever(() => shopping.deleteList(any()));
      },
    );

    test('Ångra on a picked list that was empty keeps the list', () async {
      seed([_list('coop', 'Coop')]);

      final receipt = await generator.apply(_merge(), targetListId: 'coop');
      await generator.undo(receipt!);

      expect(writes.last.items, isEmpty);
      verifyNever(() => shopping.deleteList(any()));
    });

    test('the week\'s list is left alone, and the cart\'s mark and "Uppdatera '
        'listan" stay about the week\'s list', () async {
      final week = _list('week', 'Inköpslista v.24', week: _weekKey);
      seed([week, _list('coop', 'Coop')]);

      await generator.apply(_merge(), targetListId: 'coop');

      expect(writes.map((l) => l.id), ['coop']);
      expect(generator.weekHasList(_date), isTrue);
      expect(
        generator.weekListHasRowsFrom(_date, ShoppingRowOrigin.menu),
        isFalse,
      );
    });

    test('with no week list, picking another list creates none, and the '
        'week still has no list', () async {
      seed([_list('coop', 'Coop')]);

      await generator.apply(_merge(), targetListId: 'coop');

      expect(generator.weekHasList(_date), isFalse);
      verifyNever(
        () => shopping.createPersonalList(any(), items: any(named: 'items')),
      );
    });

    test('picking the week\'s own list is the week sync', () async {
      seed([
        _list('week', 'Inköpslista v.24', week: _weekKey),
        _list('coop', 'Coop'),
      ]);

      final receipt = await generator.apply(_merge(), targetListId: 'week');

      expect(receipt!.listId, 'week');
      expect(receipt.onChosenList, isFalse);
      expect(writes.single.generatedForWeek, _weekKey);
      expect(
        writes.single.items.map((i) => i.generatedFrom),
        everyElement(ShoppingRowOrigin.menu.name),
      );
    });

    test('a list that is not one of the personal lists is refused, and '
        'nothing is written', () async {
      final shared = _list('shared', 'Delad');
      // The week's list is there, so falling back to it would write.
      final week = _list('week', 'Inköpslista v.24', week: _weekKey);
      shopping.setShoppingState(lists: [week, shared], personalLists: [week]);

      final receipt = await generator.apply(_merge(), targetListId: 'shared');

      expect(receipt, isNull);
      expect(writes, isEmpty);
      verifyNever(() => shopping.setActiveList(any()));
    });

    test('a list generated for another week is refused: its own follow '
        'would take these rows off again', () async {
      seed([_list('last', 'Inköpslista v.23', week: '2026-W23')]);

      final receipt = await generator.apply(_merge(), targetListId: 'last');

      expect(receipt, isNull);
      expect(writes, isEmpty);
    });
  });

  group('listTargets', () {
    test('the week\'s list, the name a new one gets, and the other personal '
        'lists that follow no week', () {
      final week = _list('week', 'Inköpslista v.24', week: _weekKey);
      final last = _list('last', 'Inköpslista v.23', week: '2026-W23');
      final coop = _list('coop', 'Coop');
      final ica = _list('ica', 'ICA');
      seed([coop, week, last, ica]);

      final targets = generator.listTargets(_date);

      expect(targets.weekList, week);
      expect(
        targets.newWeekListName,
        AppLocale.current.menuGeneratedShoppingListName(24),
      );
      expect(targets.others.map((l) => l.id), ['coop', 'ica']);
    });

    test('without the week\'s list there is no week list to show', () {
      seed([_list('coop', 'Coop')]);

      final targets = generator.listTargets(_date);

      expect(targets.weekList, isNull);
      expect(targets.others.map((l) => l.id), ['coop']);
    });
  });
}
