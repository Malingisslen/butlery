// BUT-2308: "Lägg i inköpslistan" on a recipe is one dialog and then the add
// itself. These tests drive the handler the way the button does and read what
// the user sees (snackbars, navigation) and what reaches the shopping service.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_shopping_handler.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockShoppingService extends Mock implements UnifiedShoppingService {}

typedef _Entry =
    Future<void> Function(
      BuildContext context, {
      required int currentPortions,
      double? batchFactor,
      List<PantryItem>? pantry,
    });

void main() {
  late _MockShoppingService service;
  late MockRecipeDetailViewModel viewModel;
  late UnifiedShoppingList weekList;
  String? pushedRoute;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    pushedRoute = null;
    await TestServiceLocator.initialize();
    service = _MockShoppingService();
    weekList = UnifiedShoppingList(
      id: 'week-1',
      name: 'Veckan',
      ownerId: 'test-user-123',
      ownerDisplayName: 'Malin',
    );
    when(() => service.isInitialized).thenReturn(true);
    when(() => service.lists).thenReturn([weekList]);
    when(() => service.activeListId).thenReturn(weekList.id);
    when(() => service.setActiveList(any())).thenAnswer((_) async => true);
    when(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedShoppingService>(service);
    production.ServiceLocator.initialize(DIContainer());

    viewModel = MockRecipeDetailViewModel()
      ..setRecipeDetailState(
        recipe: RecipeFactory.build(
          title: 'Köttbullar',
          portions: 4,
          ingredients: ['2 dl mjölk', '4 ägg', '200 g vetemjöl'],
        ),
      );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> press(
    WidgetTester tester, {
    _Entry entry = RecipeShoppingHandler.generateShoppingListFromRecipe,
    List<PantryItem>? pantry,
    int portions = 4,
    double? batchFactor,
  }) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        onGenerateRoute: (settings) {
          pushedRoute = settings.name;
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('shopping page')),
          );
        },
        child: ChangeNotifierProvider<RecipeDetailViewModel>.value(
          value: viewModel,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => entry(
                context,
                currentPortions: portions,
                batchFactor: batchFactor,
                pantry: pantry,
              ),
              child: const Text('press'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('press'));
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text('Lägg till'));
    await tester.pumpAndSettle();
  }

  List<UnifiedShoppingItem> addedItems(String listId) =>
      verify(
            () => service.addItemsBatchTo(
              listId,
              captureAny(),
              source: 'recipe',
            ),
          ).captured.single
          as List<UnifiedShoppingItem>;

  PantryItem milk(double dl) => PantryItem(
    id: 'p1',
    ingredientName: 'mjölk',
    quantity: dl,
    unit: 'dl',
    location: PantryLocation.pantry,
    // Bought yesterday, so fresh food still counts (BUT-2491).
    addedAt: clock.now().subtract(const Duration(days: 1)),
  );

  void useRecipeWithoutPortions() => viewModel.setRecipeDetailState(
    recipe: RecipeFactory.build(
      portions: null,
      ingredients: ['2 dl mjölk', '4 ägg'],
    ),
  );

  double amountOf(List<UnifiedShoppingItem> items, String name) =>
      items.singleWhere((item) => item.name.toLowerCase() == name).amount;

  for (final entry in <String, _Entry>{
    'generateShoppingListFromRecipe':
        RecipeShoppingHandler.generateShoppingListFromRecipe,
    'showAddToCartConfirmation':
        RecipeShoppingHandler.showAddToCartConfirmation,
  }.entries) {
    testWidgets('${entry.key}: an existing list gets every ingredient with '
        'source recipe, a snackbar says how many, and Visa opens the list', (
      tester,
    ) async {
      await press(tester, entry: entry.value);
      await confirm(tester);

      verify(() => service.setActiveList('week-1')).called(1);
      final added = addedItems('week-1');
      expect(added, hasLength(3));
      verifyNever(() => service.createPersonalList(any()));
      expect(find.text('3 varor tillagda i ”Veckan”'), findsOneWidget);
      expect(pushedRoute, isNull);

      await tester.tap(find.text('Visa'));
      await tester.pumpAndSettle();
      expect(pushedRoute, Routes.shoppingList);
    });
  }

  for (final entry in <String, _Entry>{
    'generateShoppingListFromRecipe':
        RecipeShoppingHandler.generateShoppingListFromRecipe,
    'showAddToCartConfirmation':
        RecipeShoppingHandler.showAddToCartConfirmation,
  }.entries) {
    testWidgets('R-87 ${entry.key}: a batch doubles what is shown and added '
        'when the pantry is not known', (tester) async {
      useRecipeWithoutPortions();

      await press(tester, entry: entry.value, portions: 1, batchFactor: 2);
      expect(find.textContaining('4 dl'), findsOneWidget);
      await confirm(tester);

      final added = addedItems('week-1');
      expect(amountOf(added, 'mjölk'), 4);
      expect(amountOf(added, 'ägg'), 8);
    });

    testWidgets('R-87 ${entry.key}: a batch doubles the need before the known '
        'pantry is taken off', (tester) async {
      useRecipeWithoutPortions();

      await press(
        tester,
        entry: entry.value,
        portions: 1,
        batchFactor: 2,
        pantry: [milk(1)],
      );
      expect(find.textContaining('3 dl'), findsOneWidget);
      await confirm(tester);

      final added = addedItems('week-1');
      expect(amountOf(added, 'mjölk'), 3);
      expect(amountOf(added, 'ägg'), 8);
    });
  }

  testWidgets('R-87: the batch chosen on RecipeDetailActions is what the '
      'button counts and adds', (tester) async {
    final recipe = RecipeFactory.build(
      portions: null,
      ingredients: ['2 dl mjölk'],
    );
    viewModel.setRecipeDetailState(recipe: recipe);
    // Enough for the recipe as written, short once it is doubled.
    final pantry = [milk(2)];
    final actions = RecipeDetailActions()..initializeScaling(recipe);
    expect(actions.pantryCoversAll(recipe, pantry), isTrue);

    actions.onBatchChanged(BatchSize.two, const ['4 dl mjölk']);

    expect(actions.countToBuy(recipe, pantry), 1);
    expect(actions.pantryCoversAll(recipe, pantry), isFalse);
    await press(
      tester,
      pantry: pantry,
      entry: (context, {required currentPortions, batchFactor, pantry}) =>
          actions.showAddToCartConfirmation(context, pantry: pantry),
    );
    await confirm(tester);
    expect(amountOf(addedItems('week-1'), 'mjölk'), 2);
  });

  testWidgets('R-87: the shopping list from the menu follows the batch chosen '
      'on RecipeDetailActions', (tester) async {
    final recipe = RecipeFactory.build(
      portions: null,
      ingredients: ['2 dl mjölk'],
    );
    viewModel.setRecipeDetailState(recipe: recipe);
    final actions = RecipeDetailActions()
      ..initializeScaling(recipe)
      ..onBatchChanged(BatchSize.two, const ['4 dl mjölk']);

    await press(
      tester,
      entry: (context, {required currentPortions, batchFactor, pantry}) =>
          actions.generateShoppingListFromRecipe(context),
    );
    await confirm(tester);
    expect(amountOf(addedItems('week-1'), 'mjölk'), 4);
  });

  testWidgets('a dish opened from the week puts its swapped rows on the '
      'list, not what the recipe says', (tester) async {
    viewModel.swappedRecipe = RecipeFactory.build(
      title: 'Köttbullar',
      portions: 4,
      ingredients: ['2 dl havredryck'],
    );

    await press(tester);
    await confirm(tester);

    expect(
      addedItems('week-1').map((i) => i.name.toLowerCase()),
      ['havredryck'],
    );
  });

  testWidgets('a new list is created first and the add targets its id', (
    tester,
  ) async {
    when(() => service.lists).thenReturn([]);
    when(() => service.activeListId).thenReturn(null);
    when(
      () => service.createPersonalList(any()),
    ).thenAnswer((_) async => 'created-1');

    await press(tester);
    await confirm(tester);

    verify(
      () => service.createPersonalList('Köttbullar – Ingredienser'),
    ).called(1);
    verify(() => service.setActiveList('created-1')).called(1);
    expect(addedItems('created-1'), hasLength(3));
    expect(
      find.text('3 varor tillagda i ”Köttbullar – Ingredienser”'),
      findsOneWidget,
    );
  });

  testWidgets('a list that cannot be created adds nothing and says so', (
    tester,
  ) async {
    when(() => service.lists).thenReturn([]);
    when(() => service.activeListId).thenReturn(null);
    when(() => service.createPersonalList(any())).thenAnswer((_) async => null);

    await press(tester);
    await confirm(tester);

    verifyNever(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
    expect(
      find.textContaining('Kunde inte skapa eller välja inköpslista'),
      findsOneWidget,
    );
  });

  testWidgets('Cancel adds nothing and creates nothing', (tester) async {
    when(() => service.lists).thenReturn([]);
    when(() => service.activeListId).thenReturn(null);

    await press(tester);
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    verifyNever(() => service.createPersonalList(any()));
    verifyNever(() => service.setActiveList(any()));
    verifyNever(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a refused batch add shows the failure, not the success '
      'snackbar', (tester) async {
    when(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    ).thenAnswer((_) async => false);

    await press(tester);
    await confirm(tester);

    expect(
      find.textContaining('Kunde inte lägga till ingredienser'),
      findsOneWidget,
    );
    expect(find.textContaining('varor tillagda'), findsNothing);
    expect(find.text('Visa'), findsNothing);
  });

  testWidgets('a permission error thrown by the add is reported as missing '
      'permission on the shared list', (tester) async {
    when(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    ).thenThrow(PermissionDeniedException('nope'));

    await press(tester);
    await confirm(tester);

    expect(
      find.textContaining('behörighet att redigera denna delade inköpslista'),
      findsOneWidget,
    );
  });

  testWidgets('no edit permission on the target list means no add', (
    tester,
  ) async {
    // A freshly created list the permission cache does not yet grant.
    when(() => service.lists).thenReturn([]);
    when(() => service.activeListId).thenReturn(null);
    when(
      () => service.createPersonalList(any()),
    ).thenAnswer((_) async => 'created-1');
    TestServiceLocator.registerMock<PermissionService>(
      MockFactory.createPermissionService()..setPermissionState(
        currentUserId: 'test-user-123',
        permissions: {
          'created-1': {ResourcePermission.editor: false},
        },
      ),
    );

    await press(tester);
    await confirm(tester);

    verifyNever(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
    expect(
      find.text('Du har inte behörighet att redigera denna inköpslista'),
      findsOneWidget,
    );
  });

  testWidgets('a pantry that covers everything adds nothing and says what is '
      'at home, with no dialog', (tester) async {
    viewModel.setRecipeDetailState(
      recipe: RecipeFactory.build(portions: 4, ingredients: ['2 dl mjölk']),
    );

    await press(
      tester,
      pantry: [
        PantryItem(
          id: 'p1',
          ingredientName: 'mjölk',
          quantity: 10,
          unit: 'dl',
          location: PantryLocation.pantry,
          // Bought yesterday, so fresh food still counts (BUT-2491).
          addedAt: clock.now().subtract(const Duration(days: 1)),
        ),
      ],
    );

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Allt finns hemma'), findsOneWidget);
    verifyNever(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
  });

  testWidgets('a recipe without ingredients warns and opens no dialog', (
    tester,
  ) async {
    viewModel.setRecipeDetailState(
      recipe: RecipeFactory.build(ingredients: []),
    );

    await press(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.text('Receptet har inga ingredienser att lägga till'),
      findsOneWidget,
    );
    verifyNever(
      () => service.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
  });
}
