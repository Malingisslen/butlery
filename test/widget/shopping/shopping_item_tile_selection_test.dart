/// BUT-948: gates the shopping tile's multi-select behaviour — a selected row
/// shows the selection circle and reads as selected to a11y, tap toggles, and
/// the per-item swipe is off while selecting; long-press opens the actions sheet. With no selection manager in scope the tile degrades to the plain
/// check-off tile (nullable provider).
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/viewmodels/shopping/shopping_selection_manager.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_item_tiles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/semantics_announcement.dart';

void main() {
  final item = UnifiedShoppingItem(
    id: 's_1',
    name: 'Mjölk',
    amount: 1,
    unit: 'liter',
    category: 'Mejeri',
    bought: false,
  );

  Future<ShoppingSelectionManager> pumpTile(WidgetTester tester) async {
    final selection = ShoppingSelectionManager();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<ShoppingSelectionManager>.value(
          value: selection,
          child: ShoppingItemTile(
            item: item,
            isCompleted: false,
            onItemTap: (_) {},
            onEditItem: (_) {},
            onDeleteItem: (_) {},
            onMoveToCategory: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return selection;
  }

  testWidgets('long-press opens the actions sheet and does not select', (
    tester,
  ) async {
    final selection = await pumpTile(tester);

    await tester.longPress(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    expect(selection.isSelectionMode, isFalse);
    expect(find.text('Redigera'), findsOneWidget);
    expect(find.text('Ta bort'), findsOneWidget);
  });

  testWidgets('long-press in selection mode opens no sheet', (tester) async {
    final selection = await pumpTile(tester);
    selection.enterSelectionMode('s_1');
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    expect(find.text('Redigera'), findsNothing);
  });

  testWidgets('a row in selection mode shows the selection circle and has no '
      'swipe', (tester) async {
    final selection = await pumpTile(tester);
    selection.enterSelectionMode('s_1');
    await tester.pumpAndSettle();

    expect(selection.isSelected('s_1'), isTrue);
    expect(find.byIcon(ButleryIcons.circleCheck), findsOneWidget);
    expect(
      tester.widget<Dismissible>(find.byType(Dismissible)).direction,
      DismissDirection.none,
    );
  });

  testWidgets('a row in selection mode says "Markera" once, names the item '
      'once, is activatable and exposes its selected state', (tester) async {
    final handle = tester.ensureSemantics();
    final selection = await pumpTile(tester);
    // Another row is the selected one, so this row starts unselected.
    selection.enterSelectionMode('other');
    await tester.pumpAndSettle();

    final row = find.bySemanticsLabel(RegExp(r'^Markera'));
    expect(row, findsOneWidget);
    final lines = announcedLines(tester, row);
    expect(lines.where((l) => l == 'Markera'), hasLength(1), reason: '$lines');
    expect(
      lines.where((l) => l.contains('Mjölk')),
      hasLength(1),
      reason: 'the item name comes from the visible text only: $lines',
    );
    expectNothingAnnouncedTwice(tester, row);
    expectActivatable(tester, row);
    expect(
      tester.getSemantics(row).getSemanticsData().flagsCollection.isSelected,
      ui.Tristate.isFalse,
    );

    selection.toggleSelection('s_1');
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(row).getSemanticsData().flagsCollection.isSelected,
      ui.Tristate.isTrue,
    );
    handle.dispose();
  });

  testWidgets('tapping the only selected row exits selection mode', (
    tester,
  ) async {
    final selection = await pumpTile(tester);
    selection.enterSelectionMode('s_1');
    await tester.pumpAndSettle();

    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    expect(selection.isSelectionMode, isFalse);
  });

  testWidgets('normal tap checks off (not select) when not in selection mode', (
    tester,
  ) async {
    var tapped = false;
    final selection = ShoppingSelectionManager();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<ShoppingSelectionManager>.value(
          value: selection,
          child: ShoppingItemTile(
            item: item,
            isCompleted: false,
            onItemTap: (_) => tapped = true,
            onEditItem: (_) {},
            onDeleteItem: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    expect(tapped, isTrue);
    expect(selection.isSelectionMode, isFalse);
  });
}
