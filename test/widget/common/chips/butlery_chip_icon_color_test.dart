import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/chips/butlery_removable_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

// The glyph beside a chip's words must read against the chip's own fill in
// both modes.
void main() {
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    final mode = theme.brightness.name;

    Future<void> pump(WidgetTester tester, Widget chip) => tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(body: chip),
      ),
    );

    testWidgets('the action chip glyph reads against its fill ($mode)', (
      tester,
    ) async {
      await pump(
        tester,
        ButleryActionChip(
          label: 'Ångra',
          icon: ButleryIcons.plus,
          onPressed: () {},
        ),
      );
      final color = IconTheme.of(
        tester.element(find.byIcon(ButleryIcons.plus)),
      ).color;
      expect(color, theme.colorScheme.onSurface);
    });

    testWidgets(
      'the removable chip glyph (and × in dark) read against its fill ($mode)',
      (tester) async {
        await pump(
          tester,
          ButleryRemovableChip(
            label: 'Anna',
            icon: ButleryIcons.user,
            removeLabel: 'Ta bort Anna',
            onRemove: () {},
          ),
        );
        for (final icon in [
          ButleryIcons.user,
          if (theme.brightness == Brightness.dark) ButleryIcons.x,
        ]) {
          final color = IconTheme.of(tester.element(find.byIcon(icon))).color;
          expect(color, theme.colorScheme.onSurface, reason: '$icon');
        }
      },
    );
  }
}
