// The heading of a folding section: it shows its title and summary open or
// folded, turns its chevron when open, taps once, and tells a screen reader
// it is a button and whether it is open.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, ButleryDisclosureRow row) async {
    await tester.pumpWidget(createLocalizedTestApp(child: row));
    await tester.pumpAndSettle();
  }

  double turns(WidgetTester tester) =>
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns;

  testWidgets('title and summary show folded and open alike, and the chevron '
      'turns only when open', (tester) async {
    for (final open in [false, true]) {
      await pump(
        tester,
        ButleryDisclosureRow(
          title: 'Villkor',
          summary: 'Två saker',
          expanded: open,
          onTap: () {},
        ),
      );
      expect(find.text('Villkor'), findsOneWidget);
      expect(find.text('Två saker'), findsOneWidget);
      expect(turns(tester), open ? 0.5 : 0);
    }
  });

  testWidgets('a tap calls onTap once', (tester) async {
    var taps = 0;
    await pump(
      tester,
      ButleryDisclosureRow(
        title: 'Villkor',
        expanded: false,
        onTap: () => taps++,
      ),
    );

    await tester.tap(find.text('Villkor'));
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('is one button node named by its text that says whether it is '
      'open', (tester) async {
    final handle = tester.ensureSemantics();
    for (final open in [false, true]) {
      await pump(
        tester,
        ButleryDisclosureRow(
          title: 'Villkor',
          summary: 'Två saker',
          expanded: open,
          onTap: () {},
        ),
      );
      final data = tester.getSemantics(find.text('Villkor')).getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(
        data.flagsCollection.isExpanded,
        open ? ui.Tristate.isTrue : ui.Tristate.isFalse,
      );
      expect(data.label, contains('Villkor'));
      expect(data.label, contains('Två saker'));
      expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
    }
    handle.dispose();
  });
}
