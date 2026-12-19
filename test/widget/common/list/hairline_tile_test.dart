import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/list/hairline_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        body: Column(
          children: [
            HairlineTile(
              child: ListTile(key: ValueKey('wrapped'), title: Text('a')),
            ),
            ListTile(key: ValueKey('plain'), title: Text('b')),
          ],
        ),
      ),
    ),
  );

  testWidgets('a wrapped tile has no fill and a hairline under the row', (
    tester,
  ) async {
    await pump(tester);
    final cs = AppTheme.lightTheme.colorScheme;
    final box = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('wrapped')),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final border = (box.decoration as BoxDecoration).border! as Border;
    expect(border.bottom.color, cs.outlineVariant);
    expect(border.top, BorderSide.none);
    expect(
      ListTileTheme.of(
        tester.element(find.byKey(const ValueKey('wrapped'))),
      ).tileColor,
      Colors.transparent,
    );
  });

  testWidgets('the checkbox tile and the radio row draw no fill', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Column(
            children: [
              ButleryCheckboxTile(
                value: false,
                onChanged: (_) {},
                title: const Text('Anna'),
              ),
              RadioGroup<String>(
                groupValue: 'a',
                onChanged: (_) {},
                child: const ButleryRadioRow<String>(title: 'Rad', value: 'a'),
              ),
            ],
          ),
        ),
      ),
    );
    for (final finder in [
      find.descendant(
        of: find.byType(ButleryCheckboxTile),
        matching: find.byType(ListTile),
      ),
      find.byType(RadioListTile<String>),
    ]) {
      expect(
        ListTileTheme.of(tester.element(finder)).tileColor,
        Colors.transparent,
      );
    }
  });

  testWidgets('a radio row shows a subtitle widget instead of the text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RadioGroup<String>(
            groupValue: 'a',
            onChanged: (_) {},
            child: const ButleryRadioRow<String>(
              title: 'Rad',
              value: 'a',
              subtitle: 'text',
              subtitleWidget: Text('widget'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('widget'), findsOneWidget);
    expect(find.text('text'), findsNothing);
  });

  testWidgets('a ListTile outside it keeps the raised tile of the theme', (
    tester,
  ) async {
    await pump(tester);
    final cs = AppTheme.lightTheme.colorScheme;
    expect(
      ListTileTheme.of(
        tester.element(find.byKey(const ValueKey('plain'))),
      ).tileColor,
      cs.surfaceContainerHighest,
    );
  });
}
