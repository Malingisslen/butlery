// The options ButleryItemRow took over from the media, thumb and status rows.
import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/list/butlery_item_row.dart';

Widget _app(Widget child) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: child),
  ),
);

void main() {
  testWidgets('titleSuffix follows the title on the same line', (tester) async {
    await tester.pumpWidget(
      _app(const ButleryItemRow(title: 'Anna', titleSuffix: 'du')),
    );
    expect(
      find.textContaining('Anna · du', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('meta replaces the subtitle and extraLine comes last', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const ButleryItemRow(
          title: 'Gryta',
          meta: Text('20 min', key: Key('meta')),
          extraLine: 'God!',
        ),
      ),
    );
    final meta = tester.getTopLeft(find.byKey(const Key('meta'))).dy;
    expect(meta, greaterThan(tester.getTopLeft(find.text('Gryta')).dy));
    expect(
      tester.getTopLeft(find.text('God!')).dy,
      greaterThan(meta),
    );
  });

  testWidgets('muted draws the title in secondary ink', (tester) async {
    await tester.pumpWidget(
      _app(const ButleryItemRow(title: 'Borta', muted: true)),
    );
    final cs = Theme.of(tester.element(find.text('Borta'))).colorScheme;
    expect(
      tester.widget<Text>(find.text('Borta')).style?.color,
      cs.onSurfaceVariant,
    );
  });

  testWidgets('hairline draws a bottom border only when asked', (tester) async {
    await tester.pumpWidget(
      _app(
        const Column(
          children: [
            ButleryItemRow(title: 'Med', hairline: true),
            ButleryItemRow(title: 'Utan'),
          ],
        ),
      ),
    );
    bool ruled(String title) => find
        .ancestor(
          of: find.text(title),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).border is Border,
          ),
        )
        .evaluate()
        .isNotEmpty;
    expect(ruled('Med'), isTrue);
    expect(ruled('Utan'), isFalse);
  });

  testWidgets('checked tells a screen reader the state with the name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        ButleryItemRow(title: 'Anna', checked: true, onTap: () {}),
      ),
    );
    final data = tester.getSemantics(find.text('Anna')).getSemanticsData();
    expect(data.flagsCollection.isChecked, CheckedState.isTrue);
    handle.dispose();
  });

  testWidgets('the end control drops under the name at large text', (
    tester,
  ) async {
    Widget row(double scale, {bool stack = true}) => _app(
      MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: ButleryItemRow(
          title: 'Gryta citron',
          stackTrailingAtLargeText: stack,
          trailing: const SizedBox(key: Key('end'), width: 120, height: 48),
        ),
      ),
    );
    await tester.pumpWidget(row(1));
    expect(
      tester.getTopLeft(find.byKey(const Key('end'))).dy,
      lessThan(tester.getBottomLeft(find.text('Gryta citron')).dy),
    );
    await tester.pumpWidget(row(2));
    expect(
      tester.getTopLeft(find.byKey(const Key('end'))).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Gryta citron')).dy),
    );
  });
  testWidgets('without the flag the end control stays at the end at 2x', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: ButleryItemRow(
            title: 'Gryta citron',
            trailing: SizedBox(key: Key('end'), width: 120, height: 48),
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('end'))).dy,
      lessThan(tester.getBottomLeft(find.text('Gryta citron')).dy),
    );
  });
}
