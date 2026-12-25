/// BUT-2491: "Slut". What has run out leaves the pantry when the list is
/// written, before it, and comes back when nothing was written or on Ångra.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/pantry_age_rows.dart';
import 'personal_merge_stub.dart';

const _userId = 'household-user';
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

final _pasta = agedRow('pasta', quantity: 2000, unit: 'g');

MenuShoppingMergePreview _merge({
  Set<String> ranOut = const {'pasta'},
  bool subtractPantry = true,
}) => MenuShoppingListGenerator.preview(
  MenuShoppingListGenerator.sourceForMenu({
    'Middag': [
      _recipe('r1', [_ing(2, 'dl', 'mjölk'), _ing(500, 'g', 'pasta')]),
    ],
  }, _date),
  MenuShoppingPantry.read([_pasta]),
  MenuShoppingMergeOptions(subtractPantry: subtractPantry),
  ranOut: ranOut,
);

class _Pantry extends Mock implements PantryService {}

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

  late _Pantry pantry;
  final taken = PantryCheckoffReceipt([PantryRowChange.removed(_pasta)]);

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(
      UnifiedShoppingList(name: 'x', ownerId: 'x', ownerDisplayName: 'x'),
    );
    registerPersonalMergeFallbacks();
    registerFallbackValue(const PantryCheckoffReceipt([]));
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
    pantry = _Pantry();
    when(
      () => pantry.removeUsedUp(any(), any()),
    ).thenAnswer((_) async => taken);
    when(
      () => pantry.takeBackCheckoff(any(), any()),
    ).thenAnswer((_) async {});
    shopping.setShoppingState(lists: [_household([])], personalLists: []);
    when(
      () => shopping.undoPersonalMerge(any(), any(), any()),
    ).thenAnswer((_) async {});
    generator = MenuShoppingListGenerator(
      links: MenuShoppingLinks(
        menuPlans: () => throw StateError('not used by the merge'),
        recipes: () => throw StateError('not used by the merge'),
        auth: () => authRepo,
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

  test('what ran out leaves the pantry before the list is written, and the '
      'list gets it in full', () async {
    final receipt = await generator.apply(_merge());

    verifyInOrder([
      () => pantry.removeUsedUp(_userId, [_pasta]),
      () => shopping.applyPersonalMerge(_householdId, any()),
    ]);
    expect(receipt!.usedUp, same(taken));
    expect(writes.single.items.map((i) => i.name), contains('pasta'));
    verifyNever(() => pantry.takeBackCheckoff(any(), any()));
  });

  test('what ran out still leaves the pantry with the pantry switch off', () {
    final merge = _merge(subtractPantry: false);

    expect(merge.usedUp.map((item) => item.id), [_pasta.id]);
    expect(merge.lines.map((line) => line.name), contains('pasta'));
    expect(merge.atHomeCount, 0);
  });

  test('with nothing run out the pantry is not touched', () async {
    final receipt = await generator.apply(_merge(ranOut: {}));

    expect(receipt!.usedUp, isNull);
    verifyNever(() => pantry.removeUsedUp(any(), any()));
  });

  test('a pantry that refuses leaves the list unwritten', () async {
    when(
      () => pantry.removeUsedUp(any(), any()),
    ).thenAnswer((_) async => throw StateError('refused'));

    expect(await generator.apply(_merge()), isNull);

    verifyNever(() => shopping.applyPersonalMerge(any(), any()));
  });

  test('a list that cannot be written puts the pantry rows back', () async {
    when(
      () => shopping.applyPersonalMerge(any(), any()),
    ).thenAnswer((_) async => throw StateError('write'));

    expect(await generator.apply(_merge()), isNull);

    verify(() => pantry.takeBackCheckoff(_userId, taken)).called(1);
  });

  test('Ångra puts the pantry rows back', () async {
    final receipt = await generator.apply(_merge());

    expect(await generator.undo(receipt!), isTrue);

    verify(() => pantry.takeBackCheckoff(_userId, taken)).called(1);
  });

  test('Ångra says no when the pantry rows could not be put back', () async {
    final receipt = await generator.apply(_merge());
    when(
      () => pantry.takeBackCheckoff(any(), any()),
    ).thenAnswer((_) async => throw StateError('refused'));

    expect(await generator.undo(receipt!), isFalse);
  });
}
