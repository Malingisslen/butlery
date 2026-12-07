/// The week menu's round cart: the mark says what the week holds, a null
/// callback makes it inert, and the name a screen reader hears is the
/// caller's since the glyph says nothing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

Future<void> _pump(
  WidgetTester tester, {
  CartMark mark = CartMark.none,
  VoidCallback? onPressed,
  String label = 'Till inköpslista',
}) => tester.pumpWidget(
  createLocalizedTestApp(
    child: Center(
      child: ButleryCartFab(
        semanticLabel: label,
        mark: mark,
        onPressed: onPressed,
      ),
    ),
  ),
);

final _plus = find.descendant(
  of: find.byType(ButleryCartFab),
  matching: find.byIcon(ButleryIcons.plus),
);
final _check = find.descendant(
  of: find.byType(ButleryCartFab),
  matching: find.byIcon(ButleryIcons.check),
);

void main() {
  testWidgets('mark none draws neither plus nor check', (tester) async {
    await _pump(tester, onPressed: () {});
    expect(_plus, findsNothing);
    expect(_check, findsNothing);
  });

  testWidgets('mark plus draws the plus only', (tester) async {
    await _pump(tester, mark: CartMark.plus, onPressed: () {});
    expect(_plus, findsOneWidget);
    expect(_check, findsNothing);
  });

  testWidgets('mark check draws the check only', (tester) async {
    await _pump(tester, mark: CartMark.check, onPressed: () {});
    expect(_check, findsOneWidget);
    expect(_plus, findsNothing);
  });

  testWidgets('a tap fires onPressed', (tester) async {
    var taps = 0;
    await _pump(tester, onPressed: () => taps++);
    await tester.tap(find.byType(ButleryCartFab));
    expect(taps, 1);
  });

  testWidgets('without onPressed it is inert and draws no mark', (
    tester,
  ) async {
    await _pump(tester, mark: CartMark.check);
    await tester.tap(find.byType(ButleryCartFab), warnIfMissed: false);
    expect(
      tester.widget<InkWell>(find.byType(InkWell)).onTap,
      isNull,
      reason: 'the disabled button has no tap handler',
    );
    expect(_check, findsNothing, reason: 'a disabled cart carries no mark');
  });

  testWidgets('has no visible text, only the caller\'s semantic label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, onPressed: () {}, label: 'Till inköpslista, nu');
    expect(
      find.descendant(
        of: find.byType(ButleryCartFab),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('Till inköpslista, nu'), findsOneWidget);
    final node = tester.getSemantics(find.byType(ButleryCartFab));
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });
}
