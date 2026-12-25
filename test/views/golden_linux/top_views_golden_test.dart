/// Linux golden baselines, light and dark, for ten top views that had none:
/// the hosts are the ones the design-state harness already pumps
/// (test/views/design_states/hosts), so the picture shows the same host the
/// design rules judge.
///
/// Compared on Linux only; read the README next to this file.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../design_states/hosts/review_hosts.dart' show reviewHosts;
import '../design_states/state_harness.dart';
import '../design_states/state_hosts.dart';
import '../design_states/state_runner.dart';
import 'golden_hosts.dart' show goldenNow;
import 'linux_golden_helper.dart';

class _TopView {
  const _TopView(this.name, {this.hostKey, this.row});

  final String name;

  /// Key in [reviewHosts]; null when the host is the harness row [row].
  final String? hostKey;
  final String? row;
}

const _views = <_TopView>[
  _TopView('faq', hostKey: 'FaqView'),
  _TopView('jamfor_mitt_recept', hostKey: 'RecipeCompareView'),
  _TopView('jamfor_originalet', hostKey: 'RecipeCompareOriginal'),
  _TopView('skillnader_mot_originalet', hostKey: 'OriginalDiffView'),
  _TopView('importera_fil', hostKey: 'FileImportView'),
  _TopView('importera_fran_arkiv', hostKey: 'ImporteraFranArkivView'),
  _TopView('egna_taggar', hostKey: 'PersonalTagsView'),
  _TopView('importera_foto', hostKey: 'PhotoImportView'),
  _TopView('skriv_sjalv_recept', hostKey: 'SkrivSjalvReceptView'),
  _TopView('importera_recept', row: 'import-av-recept::DEFAULT'),
  _TopView('sok_recept_pa_natet', hostKey: 'RecipeWebSearchView'),
  _TopView('sok_recept_hittat', hostKey: 'RecipeWebSearchFound'),
  _TopView('taggdetalj', hostKey: 'TagDetailView'),
  _TopView('tala_in_recept', hostKey: 'RecipeFormVoiceEntry'),
];

void main() {
  refuseUpdateOffLinux();
  final rows = {for (final r in StateFixture.load().rows) r.id: r};

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  test('every view names a host', () {
    for (final v in _views) {
      final host = v.row != null ? stateHosts[v.row] : reviewHosts[v.hostKey];
      expect(host, isNotNull, reason: v.name);
      if (v.row != null) expect(rows, contains(v.row), reason: v.name);
    }
  });

  for (final view in _views) {
    for (final mode in [Brightness.light, Brightness.dark]) {
      final modeName = mode == Brightness.dark ? 'dark' : 'light';
      final file = 'goldens/${view.name}_$modeName.png';
      testWidgets(
        '${view.name} ($modeName)',
        (tester) async {
          final start = tester.binding.clock.now();
          await withClock(
            Clock(
              () => goldenNow.add(tester.binding.clock.now().difference(start)),
            ),
            () async {
              final row =
                  rows[view.row] ??
                  StateRow(
                    view: view.name,
                    state: 'DEFAULT',
                    drawing: '-',
                    evidence: '-',
                    host: '-',
                    hostFile: '-',
                    hostNote: null,
                    block288Category: '-',
                    ownerNow: null,
                  );
              final run = await pumpState(
                tester,
                row,
                mode,
                host: view.row != null
                    ? stateHosts[view.row]
                    : reviewHosts[view.hostKey],
              );
              if (linuxGoldensCompareHere) await expectScreenGolden(file);
              await finishState(tester, run);
            },
          );
        },
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    }
  }
}
