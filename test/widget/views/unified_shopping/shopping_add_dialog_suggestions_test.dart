// V-141: "Lägg till vara" reads the pantry and the ingredient registry when
// it opens, and a failing or missing source costs only the suggestions.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/shopping_item_dialog_harness.dart';

class _MockPantry extends Mock implements PantryService {}

class _MockRegistry extends Mock implements IngredientRegistryService {}

PantryItem _pantryItem(String name) => PantryItem(
  id: name,
  ingredientName: name,
  quantity: 1,
  unit: 'st',
  location: PantryLocation.pantry,
  addedAt: DateTime(2026, 12, 1),
);

void main() {
  late MockUnifiedShoppingViewModel viewModel;
  late _MockPantry pantry;
  late _MockRegistry registry;

  void register<T extends Object>(T service) {
    if (GetIt.instance.isRegistered<T>()) GetIt.instance.unregister<T>();
    GetIt.instance.registerSingleton<T>(service);
  }

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() {
    viewModel = MockUnifiedShoppingViewModel();
    pantry = _MockPantry();
    registry = _MockRegistry();
    when(() => viewModel.currentUserId).thenReturn('u1');
    when(() => viewModel.savedCategoryFor(any())).thenReturn(null);
    when(() => viewModel.lists).thenReturn(const []);
    when(() => registry.allIngredients).thenReturn({'mjöl'});
    register<PantryService>(pantry);
    register<IngredientRegistryService>(registry);
  });

  tearDown(() {
    GetIt.instance.unregister<PantryService>();
    GetIt.instance.unregister<IngredientRegistryService>();
  });

  const suggestions = ValueKey('shopping-add-suggestions');

  testWidgets('offers the pantry\'s and the registry\'s names', (tester) async {
    when(
      () => pantry.getAll('u1'),
    ).thenAnswer((_) async => [_pantryItem('Mjölk')]);

    await openAddDialog(tester, viewModel);
    await tester.enterText(fieldLabelled('Varunamn'), 'mj');
    await tester.pump();

    expect(find.byKey(suggestions), findsOneWidget);
    expect(find.text('Mjölk'), findsOneWidget);
    expect(find.text('Mjöl'), findsOneWidget);
    verify(() => pantry.getAll('u1')).called(1);
  });

  testWidgets('offers what has been ticked off on the lists, not what is '
      'still to buy', (tester) async {
    when(() => pantry.getAll('u1')).thenAnswer((_) async => const []);
    when(() => viewModel.lists).thenReturn([
      ShoppingListFactory.build(
        items: [
          ShoppingListFactory.buildItem(name: 'Mjukost', bought: true),
          ShoppingListFactory.buildItem(name: 'Mjukbröd'),
        ],
      ),
    ]);

    await openAddDialog(tester, viewModel);
    await tester.enterText(fieldLabelled('Varunamn'), 'mj');
    await tester.pump();

    expect(find.text('Mjukost'), findsOneWidget);
    expect(find.text('Mjukbröd'), findsNothing);
  });

  testWidgets('a pantry that cannot be read leaves the registry names', (
    tester,
  ) async {
    when(() => pantry.getAll('u1')).thenThrow(Exception('offline'));

    await openAddDialog(tester, viewModel);
    await tester.enterText(fieldLabelled('Varunamn'), 'mj');
    await tester.pump();

    expect(find.text('Mjöl'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with nobody signed in the pantry is not read', (tester) async {
    when(() => viewModel.currentUserId).thenReturn(null);

    await openAddDialog(tester, viewModel);
    await tester.enterText(fieldLabelled('Varunamn'), 'mj');
    await tester.pump();

    expect(find.text('Mjöl'), findsOneWidget);
    verifyNever(() => pantry.getAll(any()));
  });
}
