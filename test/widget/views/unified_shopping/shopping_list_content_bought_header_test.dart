// The bought section is one folded row "Köpt (N)" (Malin 2026-12-07, Bockning C):
// the rows show only after it is opened. Removing them lives in the root bar's menu.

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
    when(() => viewModel.canMarkAtHome(list)).thenReturn(true);
  });

  testWidgets('shows the folded "Köpt (2)" row and hides the bought rows', (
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

    expect(find.text('KÖPT (2)'), findsOneWidget);
    expect(find.textContaining('Mjölk'), findsNothing);
    expect(find.textContaining('Bröd'), findsNothing);
  });

  testWidgets('tapping the row opens the bought rows and again folds them', (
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
    final header = find.byKey(const ValueKey('shopping-bought-header'));
    await tester.ensureVisible(header);

    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.textContaining('Mjölk'), findsOneWidget);

    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.textContaining('Mjölk'), findsNothing);
  });

  testWidgets('the folded row carries no clear-bought action', (tester) async {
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

    expect(find.text('KÖPT (2)'), findsOneWidget);
    expect(find.text('Ta bort köpta varor'), findsNothing);
    expect(find.byKey(const ValueKey('shopping-clear-bought')), findsNothing);
  });
}
