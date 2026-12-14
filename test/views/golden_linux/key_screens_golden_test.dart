/// P8-U04: golden baselines for the key screens, light and dark, made
/// and compared on Linux only (linux_golden_helper.dart).
///
/// Each screen is a U01 harness state (test/views/design_states), so the
/// golden shows the same host the design rules judge. The clock is fixed at
/// [goldenNow] and moves only with the test's fake time, so dates, week
/// numbers and queue ages read the same on every run.
///
/// Regenerate with the goldens-linux-update workflow and read the README
/// next to this file.
library;

import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../design_states/hosts/menu_hosts.dart'
    show veckomenyPartialHost, veckomenySwappedHost;
import '../design_states/hosts/recipe_hosts.dart' show fullRecipeDetailHost;
import '../design_states/hosts/review_hosts_c.dart' show reviewCHosts;
import '../design_states/hosts/shopping_hosts.dart' show pantryWithItemsHost;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';
import '../design_states/state_hosts.dart';
import '../design_states/state_runner.dart';
import 'golden_hosts.dart';
import 'linux_golden_helper.dart';

/// One key screen: the U01 row it is, or its own host, how long to let it
/// run before the picture, and the text scale it is drawn at.
class _KeyScreen {
  const _KeyScreen(
    this.name, {
    this.row,
    this.host,
    this.after = Duration.zero,
    this.textScale = 1.0,
  });

  final String name;
  final String? row;
  final StateHost? host;
  final Duration after;
  final double textScale;
}

final _screens = <_KeyScreen>[
  const _KeyScreen('veckomeny', row: 'veckomeny::DEFAULT'),
  const _KeyScreen('veckomeny_tom', row: 'veckomeny::EMPTY'),
  _KeyScreen('veckomeny_delvis', host: veckomenyPartialHost),
  // Dishes swapped with "Byt rätt" carry the swap mark in their cell.
  _KeyScreen('veckomeny_bytt', host: veckomenySwappedHost),
  // "Planerar veckan" after 6 s, when the slower line shows
  // (VeckomenyGeneratingOverlay.slowAfter).
  const _KeyScreen(
    'veckogenerering_6s',
    row: 'veckogenerering::LOADING',
    after: Duration(seconds: 6),
  ),
  const _KeyScreen('inkopslista', row: 'inköpslista::DEFAULT'),
  const _KeyScreen('receptdetalj', row: 'receptdetalj::DEFAULT'),
  // A full imported recipe, its whole page in one picture: the parts the
  // plain recipe never reaches (tags, finished allergen check, a sauce group,
  // timed steps, Lagade detta, Kommentarer).
  _KeyScreen('receptdetalj_fullt', host: fullRecipeDetailHost),
  _KeyScreen('mina_recept', host: minaReceptHost),
  // The same library in list mode.
  _KeyScreen(
    'mina_recept_lista',
    host: minaReceptHostWith(grid: false, photos: true),
  ),
  // The discovery shelf with both of its tabs.
  _KeyScreen('mina_recept_hyllor', host: minaReceptShelfHost),
  // Multi-select with three ticked: the box from the bottom.
  _KeyScreen('mina_recept_valj', host: minaReceptSelectingHost),
  const _KeyScreen('recepteditor', row: 'recepteditor::DEFAULT'),
  const _KeyScreen('matlagningslage', row: 'matlagningsläge::DEFAULT'),
  _KeyScreen('skafferi', host: pantryWithItemsHost),
  _KeyScreen('mer', host: moreHost),
  _KeyScreen('vantar_pa_synk', host: syncQueueHost),
  _KeyScreen('notiser', host: reviewCHosts['NotificationsView']),
  const _KeyScreen('inloggning', row: 'start::DEFAULT'),
  // The recipe detail and Mina recept at 200 % text.
  const _KeyScreen(
    'receptdetalj_200',
    row: 'receptdetalj::DEFAULT',
    textScale: 2.0,
  ),
  _KeyScreen('mina_recept_200', host: minaReceptHost, textScale: 2.0),
];

void main() {
  refuseUpdateOffLinux();
  final rows = {for (final r in StateFixture.load().rows) r.id: r};

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  test('every key screen names a harness row or a host', () {
    expect(_screens, hasLength(21));
    for (final s in _screens) {
      expect(s.row != null || s.host != null, isTrue, reason: s.name);
      if (s.row != null) expect(rows, contains(s.row), reason: s.name);
    }
  });

  test(
    'the Linux baselines are committed',
    () => expect(linuxBaselinesMissing, isFalse),
    skip: Platform.isLinux ? false : 'compared on Linux only',
  );

  for (final screen in _screens) {
    for (final mode in [Brightness.light, Brightness.dark]) {
      final modeName = mode == Brightness.dark ? 'dark' : 'light';
      final file = 'goldens/${screen.name}_$modeName.png';
      testWidgets(
        '${screen.name} ($modeName)',
        (tester) async {
          final start = tester.binding.clock.now();
          await withClock(
            Clock(
              () => goldenNow.add(tester.binding.clock.now().difference(start)),
            ),
            () async {
              final row =
                  rows[screen.row] ??
                  StateRow(
                    view: screen.name,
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
                host: screen.host,
                textScale: screen.textScale,
              );
              if (screen.after > Duration.zero) {
                await tester.pump(screen.after);
              }
              // Compared on Linux only. BUTLERY_GOLDEN_SMOKE=1 pumps the
              // screens elsewhere without a picture, to see that every host
              // still builds.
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
