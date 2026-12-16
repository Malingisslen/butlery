/// Del 4: in a household the week menu's rows go to the household's shared
/// list. Pins what the merge sheet
/// and the week's follow see of it, and what `apply` writes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'personal_merge_stub.dart';

const _userId = 'household-user';
const _weekKey = '2026-W24';
const _householdId = UnifiedShoppingList.householdListId;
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

MenuShoppingMergePreview _merge() => MenuShoppingListGenerator.preview(
  MenuShoppingListGenerator.sourceForMenu({
    'Middag': [
      _recipe('r1', [_ing(2, 'dl', 'mjölk'), _ing(500, 'g', 'pasta')]),
    ],
  }, _date),
  const MenuShoppingPantry.read([]),
  const MenuShoppingMergeOptions(),
);

UnifiedShoppingItem _row(String id, {String? week}) => UnifiedShoppingItem(
  id: id,
  name: 'rad $id',
  amount: 1,
  origins: week == null
      ? null
      : ShoppingItemOrigins.of(const []).withWeek(week),
);

UnifiedShoppingList _household(List<UnifiedShoppingItem> items) =>
    UnifiedShoppingList(
      id: _householdId,
      name: 'Hushållet',
      ownerId: 'hh1',
      ownerDisplayName: '',
      items: items,
      type: ListType.household,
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
    when(
      () => shopping.createPersonalList(any(), items: any(named: 'items')),
    ).thenAnswer((_) async => 'created');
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

  void seed(List<UnifiedShoppingList> lists) => shopping.setShoppingState(
    lists: lists,
    personalLists: [
      for (final l in lists)
        if (l.isPersonal) l,
    ],
  );

  group('the week\'s list in a household', () {
    test('has no list for a week none of the rows were written for', () {
      seed([
        _household([_row('typed'), _row('old', week: '2026-W23')]),
      ]);

      expect(generator.weekHasList(_date), isFalse);
    });

    test('is the household list showing only that week\'s rows as the '
        'week\'s own', () {
      seed([
        _household([
          _row('typed'),
          _row('old', week: '2026-W23'),
          _row('mine', week: _weekKey),
        ]),
      ]);

      expect(generator.weekHasList(_date), isTrue);
      final targets = generator.listTargets(_date);
      expect(targets.weekList!.id, _householdId);
      expect(targets.weekList!.menuItemIds, ['mine']);
    });

    test('is always offered as the target, also before the week has a '
        'row', () {
      seed([
        _household([_row('typed')]),
      ]);

      final targets = generator.listTargets(_date);

      expect(targets.weekList!.id, _householdId);
      expect(targets.weekList!.menuItemIds, isEmpty);
    });
  });

  group('apply in a household', () {
    test('writes the week into the household list with the week key and '
        'creates no list', () async {
      final typed = _row('typed');
      seed([
        _household([typed]),
      ]);

      final receipt = await generator.apply(_merge());

      final captured =
          verify(
                () => shopping.applyPersonalMerge(_householdId, captureAny()),
              ).captured.single
              as PersonalMergeRequest;
      expect(captured.generatedForWeek, _weekKey);
      verifyNever(
        () => shopping.createPersonalList(any(), items: any(named: 'items')),
      );
      expect(receipt!.listId, _householdId);
      expect(receipt.createdList, isFalse);
      final added = writes.single.items.where(
        (i) => receipt.addedItemIds.contains(i.id),
      );
      expect(added, isNotEmpty);
      expect(added.map((i) => i.origins?.week), everyElement(_weekKey));
      expect(writes.single.items.firstWhere((i) => i.id == 'typed'), typed);
      verify(() => shopping.setActiveList(_householdId)).called(1);
    });

    test('a personal list the user picked gets the rows, and the household '
        'list is not written', () async {
      seed([
        _household([_row('typed')]),
        UnifiedShoppingList(
          id: 'coop',
          name: 'Coop',
          ownerId: _userId,
          ownerDisplayName: 'T',
        ),
      ]);

      final receipt = await generator.apply(_merge(), targetListId: 'coop');

      verify(() => shopping.applyPersonalMerge('coop', any())).called(1);
      verifyNever(() => shopping.applyPersonalMerge(_householdId, any()));
      expect(receipt!.listId, 'coop');
      expect(receipt.createdList, isFalse);
      expect(writes.single.id, 'coop');
      expect(writes.single.generatedForWeek, isNull);
      expect(receipt.addedItemIds, isNotEmpty);
      verify(() => shopping.setActiveList('coop')).called(1);
    });

    test('the household list named as the target gets the week with its key '
        'while a personal list exists', () async {
      seed([
        _household([_row('typed')]),
        UnifiedShoppingList(
          id: 'coop',
          name: 'Coop',
          ownerId: _userId,
          ownerDisplayName: 'T',
        ),
      ]);

      final receipt = await generator.apply(
        _merge(),
        targetListId: _householdId,
      );

      verify(() => shopping.applyPersonalMerge(_householdId, any())).called(1);
      verifyNever(() => shopping.applyPersonalMerge('coop', any()));
      expect(receipt!.listId, _householdId);
      expect(writes.single.id, _householdId);
      expect(writes.single.generatedForWeek, _weekKey);
    });

    test('a person\'s own week list is still created when there is no '
        'household list', () async {
      seed([
        UnifiedShoppingList(
          id: 'created',
          name: 'Vecka 24',
          ownerId: _userId,
          ownerDisplayName: 'T',
        ),
      ]);

      await generator.apply(_merge());

      verifyNever(() => shopping.applyPersonalMerge(_householdId, any()));
      verify(
        () => shopping.applyPersonalMerge('created', any()),
      ).called(1);
    });
  });
}
