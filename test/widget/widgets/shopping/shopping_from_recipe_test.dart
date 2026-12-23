// "Från ett recept" on an empty shopping list: the sheet lists the user's
// recipes A–Ö, and picking one puts its ingredients on the open list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/shopping/shopping_from_recipe.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements UnifiedShoppingService {}

class _MockVm extends Mock implements UnifiedShoppingViewModel {}

void main() {
  late _MockShopping shopping;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() async {
    await TestServiceLocator.initialize();
    shopping = _MockShopping();
    when(
      () =>
          shopping.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    final recipes = _MockRecipes();
    when(() => recipes.recipes).thenReturn([
      RecipeFactory.build(
        id: 'b',
        title: 'Ärtsoppa',
        ingredients: ['2 dl gula ärtor'],
      ),
      RecipeFactory.build(
        id: 'a',
        title: 'Bönchili',
        ingredients: ['1 burk bönor', '1 st lök'],
      ),
    ]);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  });

  tearDown(TestServiceLocator.reset);

  Future<void> open(WidgetTester tester, {bool canEdit = true}) async {
    final vm = _MockVm();
    when(
      () => vm.activeList,
    ).thenReturn(ShoppingListFactory.build(id: 'open', items: const []));
    when(() => vm.canEditActiveList).thenReturn(canEdit);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => addRecipeToEmptyShoppingList(context, vm),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the sheet lists the recipes A–Ö', (tester) async {
    await open(tester);

    expect(find.text('Välj recept'), findsOneWidget);
    final first = tester.getTopLeft(find.text('Bönchili')).dy;
    final second = tester.getTopLeft(find.text('Ärtsoppa')).dy;
    expect(first, lessThan(second));
  });

  testWidgets('picking a recipe adds its ingredients to the open list', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('shopping-from-recipe-a')));
    await tester.pumpAndSettle();

    final added = verify(
      () => shopping.addItemsBatchTo(
        'open',
        captureAny(),
        source: captureAny(named: 'source'),
      ),
    ).captured;
    expect(added[0], hasLength(2));
    expect(added[1], 'recipe');
  });

  testWidgets('a list the user cannot edit opens no sheet and says why', (
    tester,
  ) async {
    await open(tester, canEdit: false);

    expect(find.text('Välj recept'), findsNothing);
    expect(
      find.text('Du har inte behörighet att redigera denna inköpslista'),
      findsOneWidget,
    );
    verifyNever(
      () =>
          shopping.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
  });
}
