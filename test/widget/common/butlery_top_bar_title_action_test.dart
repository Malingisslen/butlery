// A root bar whose title is a selector ("Listan är rubriken" in Inköp): the
// title stays the page's heading and also names its action; the bar draws an
// optional thin progress rule.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/butlery_top_bar.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  testWidgets('the title is tappable and the list name is still announced', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          appBar: ButleryTopBar.rot(
            title: 'Veckans inköp',
            secondaryLine: '1 av 5 klara',
            progress: 0.2,
            titleAction: () => taps++,
            titleActionLabel: 'Välj inköpslista',
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('butleryTopBar.titleAction')));
    expect(taps, 1);

    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('Veckans inköp')).first,
    );
    expect(node.label, contains('Veckans inköp'));
    // The list name is the text node; the button node above it names the
    // action, so a screen reader says both.
    expect(node.parent!.hint, 'Välj inköpslista');
    expect(
      find.byKey(const ValueKey('butleryTopBar.progress')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('without titleAction the bar draws no selector or progress', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(appBar: ButleryTopBar.rot(title: 'Inköp')),
      ),
    );

    expect(
      find.byKey(const ValueKey('butleryTopBar.titleAction')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('butleryTopBar.progress')), findsNothing);
  });

  double filledFraction(WidgetTester tester) => tester
      .widget<FractionallySizedBox>(
        find.descendant(
          of: find.byKey(const ValueKey('butleryTopBar.progress')),
          matching: find.byType(FractionallySizedBox),
        ),
      )
      .widthFactor!;

  for (final (given, drawn) in [(0.2, 0.2), (1.5, 1.0), (-0.3, 0.0)]) {
    testWidgets('progress $given fills $drawn of the rule', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Scaffold(
            appBar: ButleryTopBar.rot(title: 'Inköp', progress: given),
          ),
        ),
      );

      expect(filledFraction(tester), drawn);
    });
  }

  test('a progress rule makes the bar taller, and a subpage has none', () {
    expect(
      ButleryTopBar.rot(title: 'Inköp', progress: 0.5).preferredSize.height,
      greaterThan(ButleryTopBar.rot(title: 'Inköp').preferredSize.height),
    );
    expect(ButleryTopBar.undersida(title: 'Inköp').titleAction, isNull);
    expect(ButleryTopBar.undersida(title: 'Inköp').progress, isNull);
  });
}
