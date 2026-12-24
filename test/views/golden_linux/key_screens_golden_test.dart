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
    show veckomenyPartialHost, veckomenySwappedHost, veckomenyTeenHost;
import '../design_states/hosts/recipe_hosts.dart'
    show fullRecipeDetailHost, othersRecipeDetailHost, wideRecipeDetailHost;
import '../design_states/hosts/review_hosts_a.dart' show reviewAHosts;
import '../design_states/hosts/review_hosts_account.dart'
    show reviewAccountHosts;
import '../design_states/hosts/review_hosts_c.dart' show reviewCHosts;
import '../design_states/hosts/review_hosts_compare.dart'
    show reviewCompareHosts;
import '../design_states/hosts/review_hosts_social2.dart'
    show reviewSocial2Hosts;
import '../design_states/hosts/shell_hosts.dart' show shellHosts;
import '../design_states/hosts/shopping_hosts.dart' show pantryWithItemsHost;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';
import '../design_states/state_hosts.dart';
import '../design_states/state_runner.dart';
import 'golden_hosts.dart';
import 'household_week_golden_hosts.dart';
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
    this.size = stateSurface,
  });

  final String name;
  final String? row;
  final StateHost? host;
  final Duration after;
  final double textScale;
  final Size size;
}

final _screens = <_KeyScreen>[
  const _KeyScreen('veckomeny', row: 'veckomeny::DEFAULT'),
  const _KeyScreen('veckomeny_tom', row: 'veckomeny::EMPTY'),
  _KeyScreen('veckomeny_delvis', host: veckomenyPartialHost),
  // Dishes swapped with "Byt rätt" carry the swap mark in their cell.
  _KeyScreen('veckomeny_bytt', host: veckomenySwappedHost),
  // "Planerar veckan" after 6 s, when the slower line shows
  // (VeckomenyGeneratingWeek.slowAfter).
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
  // Someone else's recipe: Spara at the top, Börja laga and the cart below.
  _KeyScreen('receptdetalj_annans', host: othersRecipeDetailHost),
  // The wide screen: ingredients and steps side by side.
  _KeyScreen(
    'receptdetalj_bred',
    host: wideRecipeDetailHost,
    size: const Size(1280, 800),
  ),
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
  // E-post att bekräfta, with Byt e-postadress and Logga ut under the resend.
  _KeyScreen('epostbekraftelse', host: shellHosts['auth-otp::DEFAULT']),
  // Radera konto with "Hämta mina uppgifter först" beside the confirm button.
  _KeyScreen('radera_konto', host: deleteAccountDialogHost),
  // Recipes a friend shared, on the friend's page and in "Delat med mig".
  _KeyScreen('fran_van', host: reviewSocial2Hosts['SharedRecipesByFriendView']),
  _KeyScreen('delat_med_mig', host: reviewSocial2Hosts['SharedWithMeView']),
  // Redigera profil at the helper text under "Om mig".
  _KeyScreen('redigera_profil_om_mig', host: profileBioHost),
  _KeyScreen('lagade_recept', host: cookHistoryHost),
  _KeyScreen(
    'vantar_pa_radering',
    host: reviewAccountHosts['PendingDeletionView'],
  ),
  _KeyScreen('anvandarvillkor', host: reviewAHosts['TermsOfServiceView']),
  // Koppla ihop and the first sign-in with Google, on the sign-in surface.
  _KeyScreen('koppla_ihop', host: reviewAHosts['ProviderLinkView']),
  _KeyScreen('villkor_google', host: reviewAHosts['ProviderTermsView']),
  _KeyScreen('for_ung', host: reviewAHosts['OnboardingAgeGateBlockedView']),
  // "Vad tyckte ni?", also at 200 % text on a 320 dp phone.
  _KeyScreen('familjens_betyg', host: ratedFamilyHost),
  _KeyScreen(
    'familjens_betyg_200',
    host: ratedFamilyHost,
    textScale: 2.0,
    size: const Size(320, 800),
  ),
  // The recipe detail and Mina recept at 200 % text.
  const _KeyScreen(
    'receptdetalj_200',
    row: 'receptdetalj::DEFAULT',
    textScale: 2.0,
  ),
  _KeyScreen('mina_recept_200', host: minaReceptHost, textScale: 2.0),
  _KeyScreen(
    'skillnader_mot_originalet_200',
    host: reviewCompareHosts['OriginalDiffView']!,
    textScale: 2.0,
  ),
  // The household week (BUT-2561 del 2c): another member's change on a dish,
  // the one line for a bigger save, the week for an account that cannot edit
  // it as calendar and as list, and the dialog for a change that did not
  // come along; each also at 200 % text.
  ..._householdScreens,
];

final _householdScreens = <_KeyScreen>[
  for (final scale in [1.0, 2.0]) ...[
    _KeyScreen(
      'hushall_andrad_av${_suffix(scale)}',
      host: householdWeekHost(HouseholdGolden.changedDish),
      textScale: scale,
    ),
    _KeyScreen(
      'hushall_hel_andring${_suffix(scale)}',
      host: householdWeekHost(HouseholdGolden.bulkChange),
      textScale: scale,
    ),
    _KeyScreen(
      'hushall_tonaring_kalender${_suffix(scale)}',
      host: veckomenyTeenHost('kalender'),
      textScale: scale,
    ),
    _KeyScreen(
      'hushall_tonaring_lista${_suffix(scale)}',
      host: veckomenyTeenHost('lista'),
      textScale: scale,
    ),
    _KeyScreen(
      'hushall_kom_inte_med${_suffix(scale)}',
      host: householdWeekHost(HouseholdGolden.lostDialog),
      textScale: scale,
    ),
  ],
];

String _suffix(double scale) => scale == 1.0 ? '' : '_200';

void main() {
  refuseUpdateOffLinux();
  final rows = {for (final r in StateFixture.load().rows) r.id: r};

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  test('every key screen names a harness row or a host', () {
    expect(_screens, hasLength(47));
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
                size: screen.size,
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
