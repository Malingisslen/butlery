/// Intent: while recipes are selected on Hem the top band stays on screen but
/// dimmed and unusable; otherwise it is untouched.
library;

import 'package:butlery/widgets/common/layout/dim_while_selecting.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app({required bool selecting, required VoidCallback onTap}) =>
    MaterialApp(
      home: Scaffold(
        body: DimWhileSelecting(
          selecting: selecting,
          child: TextButton(onPressed: onTap, child: const Text('Ikväll')),
        ),
      ),
    );

void main() {
  testWidgets('selecting: the band stays, is dimmed and ignores taps', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(_app(selecting: true, onTap: () => taps++));

    expect(find.text('Ikväll'), findsOneWidget);
    expect(
      tester.widget<Opacity>(find.byType(Opacity)).opacity,
      DimWhileSelecting.dimmedOpacity,
    );
    await tester.tap(find.text('Ikväll'), warnIfMissed: false);
    expect(taps, 0);

    // Keyboard and screen reader cannot reach the band either.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 0);
    expect(
      find.descendant(
        of: find.byType(DimWhileSelecting),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
  });

  testWidgets('not selecting: the band is plain and tappable', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(selecting: false, onTap: () => taps++));

    expect(find.byType(Opacity), findsNothing);
    await tester.tap(find.text('Ikväll'));
    expect(taps, 1);
  });
}
