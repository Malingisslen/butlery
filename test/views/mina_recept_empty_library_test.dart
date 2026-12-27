// The empty library through the real MinaReceptView: its Hem lays out with
// parts that cannot report an intrinsic height, so where the view puts it
// matters.

library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/state/hem_empty_state.dart';

import 'design_states/state_harness.dart';
import 'design_states/state_hosts.dart' show registerHostFallbacks;
import 'design_states/state_runner.dart';
import 'golden_linux/golden_hosts.dart';

void main() {
  setUpAll(registerHostFallbacks);

  for (final scale in [1.0, 2.0]) {
    testWidgets('an empty library lays out its Hem at $scale x text', (
      tester,
    ) async {
      final run = await pumpState(
        tester,
        StateRow(
          view: 'mina_recept_tomt',
          state: 'DEFAULT',
          drawing: '-',
          evidence: '-',
          host: '-',
          hostFile: '-',
          hostNote: null,
          block288Category: '-',
          ownerNow: null,
        ),
        Brightness.light,
        textScale: scale,
        host: minaReceptHostWith(emptyLibrary: true),
      );
      final shown = find.byType(HemEmptyState).evaluate().length;
      await finishState(tester, run);

      expect(run.capture.exceptions, isEmpty);
      expect(run.capture.overflows, isEmpty);
      expect(shown, 1);
    });
  }
}
