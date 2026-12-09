// Spår H del 4: the ink primary.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/buttons/butlery_ink_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

Widget _themed(Widget child, {required bool dark}) => MaterialApp(
  theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  group('ButleryInkButton', () {
    testWidgets('light: the theme fill, no style of its own', (tester) async {
      await tester.pumpWidget(
        _themed(
          ButleryInkButton(label: 'Börja laga', onPressed: () {}),
          dark: false,
        ),
      );
      final button = tester.widget<FilledButton>(
        find.bySubtype<FilledButton>(),
      );
      expect(button.style, isNull);
    });

    testWidgets('dark: no fill, a paper outline and paper text', (
      tester,
    ) async {
      await tester.pumpWidget(
        _themed(
          ButleryInkButton(label: 'Börja laga', onPressed: () {}),
          dark: true,
        ),
      );
      final cs = Theme.of(tester.element(find.text('Börja laga'))).colorScheme;
      final style = tester
          .widget<FilledButton>(find.byType(FilledButton))
          .style!;
      expect(style.backgroundColor?.resolve({}), Colors.transparent);
      expect(style.foregroundColor?.resolve({}), cs.onSurface);
      final side = style.side!.resolve({})!;
      expect(side.color, cs.onSurface);
      expect(side.width, AppDimensions.borderWidthOutlinedEdge);
    });

    testWidgets('a tap fires and null disables', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _themed(
          ButleryInkButton(
            label: 'Lägg i inköpslistan',
            onPressed: () => taps++,
          ),
          dark: false,
        ),
      );
      await tester.tap(find.text('Lägg i inköpslistan'));
      expect(taps, 1);
      await tester.pumpWidget(
        _themed(
          const ButleryInkButton(label: 'Lägg i inköpslistan', onPressed: null),
          dark: false,
        ),
      );
      expect(
        tester.widget<FilledButton>(find.bySubtype<FilledButton>()).onPressed,
        isNull,
      );
    });

    testWidgets('an icon is drawn before the words, in dark too', (
      tester,
    ) async {
      await tester.pumpWidget(
        _themed(
          ButleryInkButton(
            label: 'Börja laga',
            icon: ButleryIcons.check,
            onPressed: () {},
          ),
          dark: true,
        ),
      );
      expect(
        tester
            .widget<FilledButton>(find.bySubtype<FilledButton>())
            .style
            ?.side
            ?.resolve({}),
        isNotNull,
      );
      expect(
        tester.getTopLeft(find.byIcon(ButleryIcons.check)).dx,
        lessThan(tester.getTopLeft(find.text('Börja laga')).dx),
      );
      expect(find.text('Börja laga'), findsOneWidget);
      expect(find.bySubtype<FilledButton>(), findsOneWidget);
      expect(find.byIcon(ButleryIcons.check), findsOneWidget);
    });
  });
}
