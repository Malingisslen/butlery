import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets(
    'a small pill is at least 48 dp tall and a press runs onPressed',
    (
      tester,
    ) async {
      var pressed = 0;
      await tester.pumpWidget(
        _app(
          ButleryFactButton(
            label: '4 port',
            semanticLabel: 'Visa näring',
            onPressed: () => pressed++,
          ),
        ),
      );

      final target = find.ancestor(
        of: find.text('4 port'),
        matching: find.byType(ButleryTapTarget),
      );
      expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48));
      await tester.tap(find.text('4 port'));
      expect(pressed, 1);
    },
  );

  testWidgets('a disabled pill runs nothing and offers no tap target', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const ButleryFactButton(
          label: 'Lagat idag',
          semanticLabel: 'Markera som lagat',
          onPressed: null,
        ),
      ),
    );

    expect(find.byType(ButleryTapTarget), findsNothing);
  });

  testWidgets('an action label and the visible words are each read once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _app(
          ButleryFactButton(
            label: '4 port',
            semanticLabel: 'Visa näring',
            onPressed: () {},
          ),
        ),
      );
      final label = tester
          .getSemantics(find.bySemanticsLabel(RegExp('Visa näring')))
          .label;
      expect('Visa näring'.allMatches(label).length, 1);
      expect('4 port'.allMatches(label).length, 1);

      await tester.pumpWidget(
        _app(
          ButleryFactButton(
            label: 'Markera som lagat',
            semanticLabel: 'Markera som lagat',
            onPressed: () {},
          ),
        ),
      );
      final same = tester
          .getSemantics(find.bySemanticsLabel(RegExp('Markera som lagat')))
          .label;
      expect('Markera som lagat'.allMatches(same).length, 1);
    } finally {
      handle.dispose();
    }
  });
}
