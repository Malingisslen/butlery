// BUT-2201: the shopping list's bought-section heading reads "Köpt (N)".
// Removing the bought items lives in the root bar's menu, so the heading is
// only a counter.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_content.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockUnifiedShoppingViewModel extends Mock
    implements UnifiedShoppingViewModel {}

void main() {
  late _MockUnifiedShoppingViewModel viewModel;

  setUp(() {
    viewModel = _MockUnifiedShoppingViewModel();

    final list = ShoppingListFactory.build(
      items: [
        ShoppingListFactory.buildItem(id: 'i1', name: 'Mjölk', bought: true),
        ShoppingListFactory.buildItem(id: 'i2', name: 'Bröd', bought: true),
        ShoppingListFactory.buildItem(id: 'i3', name: 'Ägg', bought: false),
      ],
    );

    when(() => viewModel.isLoading).thenReturn(false);
    when(() => viewModel.hasError).thenReturn(false);
    when(() => viewModel.error).thenReturn(null);
    when(() => viewModel.activeList).thenReturn(list);
    when(() => viewModel.items).thenReturn(list.items);
    when(() => viewModel.hasItems).thenReturn(true);
    when(() => viewModel.boughtItems).thenReturn(2);
    when(() => viewModel.totalItems).thenReturn(3);
    when(() => viewModel.categoryOrder).thenReturn(['Mejeri', 'Bageri']);
    when(() => viewModel.canEditActiveList).thenReturn(true);
  });

  testWidgets('shows the "Köpt (2)" heading over the bought section', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => ShoppingListContent.build(
            context,
            viewModel,
            (_) {},
            (_) {},
            (_) {},
            () {},
            () {},
          ),
        ),
      ),
    );

    expect(find.text('Köpt (2)'), findsOneWidget);
    expect(find.text('Köpta'), findsNothing);
  });

  testWidgets('the bought heading is a counter, not a button', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => ShoppingListContent.build(
            context,
            viewModel,
            (_) {},
            (_) {},
            (_) {},
            () {},
            () {},
          ),
        ),
      ),
    );

    expect(find.text('Köpt (2)'), findsOneWidget);
    expect(find.text('Ta bort köpta varor'), findsNothing);
    expect(find.byKey(const ValueKey('shopping-clear-bought')), findsNothing);
  });
}
