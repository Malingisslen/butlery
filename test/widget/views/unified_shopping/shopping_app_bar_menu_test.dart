// BUT-2201: the root bar's overflow menu carries the list's actions — "Sortera
// kategorier" (only with an active list), "Bocka ur alla" (only once
// something is bought), and the list's own rename, convert and delete rows.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_app_bar.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

class _MockUnifiedShoppingViewModel extends Mock
    implements UnifiedShoppingViewModel {}

Future<void> _pumpMenu(
  WidgetTester tester,
  UnifiedShoppingViewModel viewModel, {
  VoidCallback? onSortCategories,
  VoidCallback? onUncheckAll,
  VoidCallback? onRestoreItems,
  VoidCallback? onClearBought,
  VoidCallback? onRenameList,
  VoidCallback? onConvertList,
  VoidCallback? onDeleteList,
}) async {
  await tester.pumpWidget(
    createLocalizedTestApp(
      wrapInScaffold: false,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            actions: ShoppingAppBar.buildHeaderActions(
              context,
              viewModel,
              () {},
              () {},
              () {},
              () {},
              onSortCategories: onSortCategories,
              onUncheckAll: onUncheckAll,
              onRestoreItems: onRestoreItems,
              onClearBought: onClearBought,
              onRenameList: onRenameList,
              onConvertList: onConvertList,
              onDeleteList: onDeleteList,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('shopping-root-more')));
  await tester.pumpAndSettle();
}

void main() {
  late _MockUnifiedShoppingViewModel viewModel;

  setUp(() {
    viewModel = _MockUnifiedShoppingViewModel();
    when(() => viewModel.hasItems).thenReturn(false);
    when(() => viewModel.boughtItems).thenReturn(0);
    when(() => viewModel.activeList).thenReturn(null);
    when(() => viewModel.canEditActiveList).thenReturn(true);
  });

  testWidgets(
    'Sortera kategorier shows with an active list and calls onSortCategories',
    (tester) async {
      when(
        () => viewModel.activeList,
      ).thenReturn(ShoppingListFactory.build());
      var sorted = 0;

      await _pumpMenu(
        tester,
        viewModel,
        onSortCategories: () => sorted++,
      );

      expect(find.text('Sortera kategorier'), findsOneWidget);
      expect(find.text('Bocka ur alla'), findsNothing);

      await tester.tap(find.text('Sortera kategorier'));
      await tester.pumpAndSettle();

      expect(sorted, 1);
    },
  );

  testWidgets(
    'Sortera kategorier is absent without an active list, even with a callback',
    (tester) async {
      await _pumpMenu(tester, viewModel, onSortCategories: () {});

      expect(find.text('Sortera kategorier'), findsNothing);
    },
  );

  testWidgets(
    'Bocka ur alla shows once something is bought and calls onUncheckAll',
    (tester) async {
      when(
        () => viewModel.activeList,
      ).thenReturn(ShoppingListFactory.build());
      when(() => viewModel.boughtItems).thenReturn(3);
      var unchecked = 0;

      await _pumpMenu(
        tester,
        viewModel,
        onUncheckAll: () => unchecked++,
      );

      expect(find.text('Bocka ur alla'), findsOneWidget);

      await tester.tap(find.text('Bocka ur alla'));
      await tester.pumpAndSettle();

      expect(unchecked, 1);
    },
  );

  testWidgets(
    'Bocka ur alla is absent with nothing bought, even with a callback',
    (tester) async {
      when(
        () => viewModel.activeList,
      ).thenReturn(ShoppingListFactory.build());
      when(() => viewModel.boughtItems).thenReturn(0);

      await _pumpMenu(tester, viewModel, onUncheckAll: () {});

      expect(find.text('Bocka ur alla'), findsNothing);
    },
  );

  group('menu groups', () {
    ShoppingRowSnapshot removed() => ShoppingRowSnapshot(
      id: 'gone',
      name: 'Mjölk',
      amount: 1,
      unit: 'liter',
      category: 'Mejeri',
      at: DateTime.now(),
    );

    Future<void> pumpFullMenu(WidgetTester tester) async {
      when(() => viewModel.activeList).thenReturn(
        ShoppingListFactory.build().copyWith(recentlyRemoved: [removed()]),
      );
      when(() => viewModel.hasItems).thenReturn(true);
      when(() => viewModel.boughtItems).thenReturn(2);
      await _pumpMenu(
        tester,
        viewModel,
        onSortCategories: () {},
        onUncheckAll: () {},
        onRestoreItems: () {},
        onClearBought: () {},
        onRenameList: () {},
        onConvertList: () {},
        onDeleteList: () {},
      );
    }

    testWidgets('rows come in the order New list | Items | Sort | The list | '
        'Share, with dividers before Items, Sort and The list', (
      tester,
    ) async {
      await pumpFullMenu(tester);

      final labels = [
        'Ny lista',
        'Ta bort köpta varor',
        'Bocka ur alla',
        'Återställ varor',
        'Sortera kategorier',
        'Byt namn på lista',
        'Gör om till delad lista',
        'Radera listan',
        'Dela med vänner',
      ];
      double top(String t) => tester.getTopLeft(find.text(t)).dy;
      for (final t in labels) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      final ys = [for (final t in labels) top(t)];
      expect(ys, orderedEquals([...ys]..sort()), reason: 'menu order');

      final dividers = tester
          .widgetList<PopupMenuDivider>(find.byType(PopupMenuDivider))
          .length;
      expect(dividers, 3);
      double dividerY(int i) =>
          tester.getCenter(find.byType(PopupMenuDivider).at(i)).dy;
      expect(
        dividerY(0),
        allOf(
          greaterThan(top('Ny lista')),
          lessThan(top('Ta bort köpta varor')),
        ),
      );
      expect(
        dividerY(1),
        allOf(
          greaterThan(top('Återställ varor')),
          lessThan(top('Sortera kategorier')),
        ),
      );
      expect(
        dividerY(2),
        allOf(
          greaterThan(top('Sortera kategorier')),
          lessThan(top('Byt namn på lista')),
        ),
      );
    });

    testWidgets('Radera listan is the only danger row and is drawn in the '
        'theme error colour', (tester) async {
      await pumpFullMenu(tester);
      final cs = Theme.of(
        tester.element(find.text('Radera listan')),
      ).colorScheme;

      Color? colorOf(String t) =>
          tester.widget<Text>(find.text(t)).style?.color;
      expect(colorOf('Radera listan'), cs.error);
      expect(colorOf('Byt namn på lista'), isNot(cs.error));
      expect(colorOf('Ta bort köpta varor'), isNot(cs.error));
    });

    testWidgets('each list row calls back with its own callback only', (
      tester,
    ) async {
      final calls = <String>[];
      when(() => viewModel.activeList).thenReturn(ShoppingListFactory.build());
      when(() => viewModel.boughtItems).thenReturn(1);
      await _pumpMenu(
        tester,
        viewModel,
        onClearBought: () => calls.add('clear'),
        onRenameList: () => calls.add('rename'),
        onConvertList: () => calls.add('convert'),
        onDeleteList: () => calls.add('delete'),
      );
      final rows = {
        'Byt namn på lista': 'rename',
        'Gör om till delad lista': 'convert',
        'Radera listan': 'delete',
        'Ta bort köpta varor': 'clear',
      };
      var first = true;
      for (final row in rows.entries) {
        if (!first) {
          await tester.tap(find.byKey(const ValueKey('shopping-root-more')));
          await tester.pumpAndSettle();
        }
        first = false;
        calls.clear();
        await tester.tap(find.text(row.key));
        await tester.pumpAndSettle();
        expect(calls, [row.value], reason: row.key);
      }
    });

    testWidgets('list rows are absent without an active list, and without '
        'bought items there is no Ta bort köpta varor', (tester) async {
      await _pumpMenu(
        tester,
        viewModel,
        onClearBought: () {},
        onRenameList: () {},
        onConvertList: () {},
        onDeleteList: () {},
      );
      expect(find.text('Ta bort köpta varor'), findsNothing);
      expect(find.text('Byt namn på lista'), findsNothing);
      expect(find.text('Radera listan'), findsNothing);
      expect(find.text('Gör om till delad lista'), findsNothing);
    });

    testWidgets('a personal list offers rename, convert and delete, the '
        'household list none of them', (tester) async {
      Future<void> pumpFor(ListType type) async {
        when(() => viewModel.activeList).thenReturn(
          ShoppingListFactory.build(type: type),
        );
        await _pumpMenu(
          tester,
          viewModel,
          onRenameList: () {},
          onConvertList: () {},
          onDeleteList: () {},
        );
      }

      await pumpFor(ListType.personal);
      expect(find.text('Byt namn på lista'), findsOneWidget);
      expect(find.text('Gör om till delad lista'), findsOneWidget);
      expect(find.text('Radera listan'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pumpFor(ListType.household);
      expect(find.byKey(const ValueKey('shopping-root-more')), findsOneWidget);
      expect(find.text('Ny lista'), findsOneWidget, reason: 'menu is open');
      expect(find.text('Byt namn på lista'), findsNothing);
      expect(find.text('Gör om till delad lista'), findsNothing);
      expect(find.text('Gör personlig lista'), findsNothing);
      expect(find.text('Radera listan'), findsNothing);
    });

    testWidgets('a collaborative list offers Gör personlig lista', (
      tester,
    ) async {
      await BaseUnitTest.setupUnitWithProductionLocator();
      addTearDown(BaseUnitTest.teardownUnit);
      when(() => viewModel.activeList).thenReturn(
        ShoppingListFactory.build(type: ListType.collaborative),
      );
      await _pumpMenu(tester, viewModel, onConvertList: () {});
      expect(find.text('Gör personlig lista'), findsOneWidget);
      expect(find.text('Gör om till delad lista'), findsNothing);
    });
  });

  group('Återställ varor (BUT-2140)', () {
    ShoppingRowSnapshot removedAt(DateTime at) => ShoppingRowSnapshot(
      id: 'gone',
      name: 'Mjölk',
      amount: 1,
      unit: 'liter',
      category: 'Mejeri',
      at: at,
    );

    testWidgets('shows with a row removed within 30 days and calls back', (
      tester,
    ) async {
      when(() => viewModel.activeList).thenReturn(
        ShoppingListFactory.build().copyWith(
          recentlyRemoved: [
            removedAt(DateTime.now().subtract(const Duration(days: 29))),
          ],
        ),
      );
      var opened = 0;

      await _pumpMenu(tester, viewModel, onRestoreItems: () => opened++);

      await tester.tap(find.text('Återställ varor'));
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('shows with a row whose previous version is within 30 days', (
      tester,
    ) async {
      final changed =
          ShoppingListFactory.buildItem(
            id: 'egg',
            name: 'Ägg',
            amount: 6,
          ).withPreviousSnapshot(
            removedAt(DateTime.now().subtract(const Duration(days: 2))),
          );
      when(() => viewModel.activeList).thenReturn(
        ShoppingListFactory.build(items: [changed]),
      );

      await _pumpMenu(tester, viewModel, onRestoreItems: () {});

      expect(find.text('Återställ varor'), findsOneWidget);
    });

    testWidgets('is absent when everything is older than 30 days', (
      tester,
    ) async {
      final old = DateTime.now().subtract(const Duration(days: 31));
      final changed = ShoppingListFactory.buildItem(
        id: 'egg',
        name: 'Ägg',
      ).withPreviousSnapshot(removedAt(old));
      when(() => viewModel.activeList).thenReturn(
        ShoppingListFactory.build(items: [changed]).copyWith(
          recentlyRemoved: [removedAt(old)],
        ),
      );

      await _pumpMenu(tester, viewModel, onRestoreItems: () {});

      expect(find.text('Återställ varor'), findsNothing);
    });

    testWidgets('is absent with nothing to restore', (
      tester,
    ) async {
      when(
        () => viewModel.activeList,
      ).thenReturn(ShoppingListFactory.build());
      await _pumpMenu(tester, viewModel, onRestoreItems: () {});
      expect(find.text('Återställ varor'), findsNothing);
    });

    testWidgets('is absent for a reader of the list', (tester) async {
      when(() => viewModel.activeList).thenReturn(
        ShoppingListFactory.build().copyWith(
          recentlyRemoved: [removedAt(DateTime.now())],
        ),
      );
      when(() => viewModel.canEditActiveList).thenReturn(false);

      await _pumpMenu(tester, viewModel, onRestoreItems: () {});

      expect(find.text('Återställ varor'), findsNothing);
    });
  });
}
