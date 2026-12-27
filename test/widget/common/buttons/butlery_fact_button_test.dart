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

  testWidgets(
    'text and link styles draw no fill, stay as tall as their text and press',
    (
      tester,
    ) async {
      var pressed = 0;
      for (final style in [
        ButleryFactButtonStyle.text,
        ButleryFactButtonStyle.link,
      ]) {
        await tester.pumpWidget(
          _app(
            ButleryFactButton(
              style: style,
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
        expect(tester.getSize(target.first).height, lessThan(48));
        final filled = find.descendant(
          of: find.byType(ButleryFactButton),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color != null,
          ),
        );
        expect(filled, findsNothing);
        final decoration = tester
            .widget<Text>(find.text('4 port'))
            .style
            ?.decoration;
        expect(
          decoration,
          style == ButleryFactButtonStyle.link
              ? TextDecoration.underline
              : null,
        );
        await tester.tap(find.text('4 port'));
      }
      expect(pressed, 2);
    },
  );

  testWidgets('a disabled link offers no tap target', (tester) async {
    await tester.pumpWidget(
      _app(
        const ButleryFactButton(
          style: ButleryFactButtonStyle.link,
          label: 'Lagat 1 gång',
          semanticLabel: 'Markera som lagat',
          onPressed: null,
        ),
      ),
    );

    expect(find.byType(ButleryTapTarget), findsNothing);
  });

  testWidgets('a fact line puts a dot between facts, none around one', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const ButleryFactLine(children: [Text('4 port'), Text('30 min')]),
      ),
    );
    expect(find.text('\u00b7'), findsOneWidget);

    await tester.pumpWidget(
      _app(const ButleryFactLine(children: [Text('4 port')])),
    );
    expect(find.text('\u00b7'), findsNothing);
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

  group('a wrapped fact line', () {
    Future<void> pumpLine(
      WidgetTester tester, {
      required double width,
      double second = 100,
      TextDirection direction = TextDirection.ltr,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Directionality(
          textDirection: direction,
          child: Center(
            child: SizedBox(
              width: width,
              child: ButleryFactLine(
                children: [
                  const SizedBox(key: ValueKey('a'), width: 100, height: 20),
                  SizedBox(
                    key: const ValueKey('b'),
                    width: second,
                    height: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Rect rect(WidgetTester tester, String key) =>
        tester.getRect(find.byKey(ValueKey(key)));

    void expectNoDot() => expect(
      find.byType(ButleryFactLine),
      paintsExactlyCountTimes(#drawParagraph, 0),
    );

    testWidgets('the dot is drawn between two facts on one line', (
      tester,
    ) async {
      await pumpLine(tester, width: 300);

      expect(
        find.byType(ButleryFactLine),
        paintsExactlyCountTimes(#drawParagraph, 1),
      );
    });

    testWidgets('a dot left at the end of a line is not drawn', (tester) async {
      await pumpLine(tester, width: 120);

      expectNoDot();
      expect(rect(tester, 'b').left, rect(tester, 'a').left);
    });

    for (final direction in TextDirection.values) {
      testWidgets('a dot opening a line leaves no indent, ${direction.name}', (
        tester,
      ) async {
        await pumpLine(tester, width: 102, second: 50, direction: direction);

        expectNoDot();
        final (a, b) = (rect(tester, 'a'), rect(tester, 'b'));
        direction == TextDirection.ltr
            ? expect(b.left, a.left)
            : expect(b.right, a.right);
      });
    }

    testWidgets('a dot alone on a line leaves no blank row', (tester) async {
      await pumpLine(tester, width: 102);

      expectNoDot();
      expect(rect(tester, 'b').top - rect(tester, 'a').bottom, 16);
      expect(tester.getSize(find.byType(ButleryFactLine)).height, 20 + 16 + 20);
    });
  });
}
