import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<List<String>> open(WidgetTester tester) async {
    final picked = <String>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ButleryMenu<String>(
          semanticLabel: 'Fler val',
          onSelected: picked.add,
          choices: const [
            ButleryMenuChoice(value: 'edit', label: 'Redigera'),
            ButleryMenuChoice(value: 'off', label: 'Dela', enabled: false),
            ButleryMenuChoice(
              value: 'delete',
              label: 'Ta bort',
              danger: true,
              dividerBefore: true,
              itemKey: ValueKey('delete'),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('the dots open a sheet with the rows in white cards', (
    tester,
  ) async {
    await open(tester);

    expect(find.byType(BottomSheet), findsOneWidget);
    // One card, and one more where the menu asks for a divider.
    expect(find.byType(ButleryCardSurface), findsNWidgets(2));
    final danger = tester.widget<Text>(find.text('Ta bort'));
    final cs = Theme.of(tester.element(find.text('Ta bort'))).colorScheme;
    expect(danger.style?.color, cs.error);
  });

  testWidgets('a row reports its value and closes the sheet', (tester) async {
    final picked = await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete')));
    await tester.pumpAndSettle();

    expect(picked, ['delete']);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('a disabled row does nothing', (tester) async {
    final picked = await open(tester);

    await tester.tap(find.text('Dela'));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
