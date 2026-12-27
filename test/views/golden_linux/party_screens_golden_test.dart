/// BUT-2546: tonight's party on Hem, and the warning about the guests on the
/// recipe page and in cooking mode.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../design_states/hosts/recipe_hosts.dart' show guestRecipeDetailHost;
import '../design_states/hosts/task_hosts.dart' show guestCookingHost;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';
import '../design_states/state_hosts.dart' show registerHostFallbacks;
import '../design_states/state_runner.dart';
import 'golden_hosts.dart';
import 'linux_golden_helper.dart';

const _scale = int.fromEnvironment('GSCALE', defaultValue: 1);

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  for (final (name, host) in <(String, StateHost)>[
    ('hem_party', minaReceptHostWith(party: true)),
    ('recept_bjudning_varning', guestRecipeDetailHost),
    ('lagning_bjudning_varning', guestCookingHost),
  ]) {
    for (final mode in Brightness.values) {
      final file = '${name}_${mode.name}';
      testWidgets(
        file,
        (tester) async {
          final start = tester.binding.clock.now();
          await withClock(
            Clock(
              () => goldenNow.add(tester.binding.clock.now().difference(start)),
            ),
            () async {
              final run = await pumpState(
                tester,
                StateRow(
                  view: name,
                  state: 'DEFAULT',
                  drawing: '-',
                  evidence: '-',
                  host: '-',
                  hostFile: '-',
                  hostNote: null,
                  block288Category: '-',
                  ownerNow: null,
                ),
                mode,
                host: host,
                textScale: _scale.toDouble(),
              );
              if (linuxGoldensCompareHere) {
                await expectScreenGolden(
                  'goldens/$file${_scale == 1 ? '' : '_$_scale'}.png',
                );
              }
              await finishState(tester, run);
              expect(run.capture.overflows, isEmpty);
            },
          );
        },
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    }
  }
}
