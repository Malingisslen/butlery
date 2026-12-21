/// Intent: on Hem the Ikväll band is dimmed while recipes are being
/// selected, and plain otherwise (HM-10).
library;

import 'package:butlery/widgets/common/layout/dim_while_selecting.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_hosts.dart'
    show registerHostFallbacks;
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

final _row = StateRow(
  view: 'mina_recept',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

Future<StateRun> _pump(WidgetTester tester, {required bool selecting}) async {
  final start = tester.binding.clock.now();
  late StateRun run;
  await withClock(
    Clock(() => goldenNow.add(tester.binding.clock.now().difference(start))),
    () async {
      run = await pumpState(
        tester,
        _row,
        Brightness.light,
        host: minaReceptHostWith(selecting: selecting),
      );
    },
  );
  return run;
}

void main() {
  setUpAll(registerHostFallbacks);

  Finder dimming() => find.descendant(
    of: find.byType(DimWhileSelecting),
    matching: find.byType(Opacity),
  );

  testWidgets('selecting: the band is dimmed', (tester) async {
    final run = await _pump(tester, selecting: true);

    expect(find.byType(DimWhileSelecting), findsOneWidget);
    expect(dimming(), findsWidgets);
    expect(
      tester.widget<Opacity>(dimming().first).opacity,
      DimWhileSelecting.dimmedOpacity,
    );

    await finishState(tester, run);
  });

  testWidgets('not selecting: the band is not dimmed', (tester) async {
    final run = await _pump(tester, selecting: false);

    expect(find.byType(DimWhileSelecting), findsOneWidget);
    expect(dimming(), findsNothing);

    await finishState(tester, run);
  });
}
