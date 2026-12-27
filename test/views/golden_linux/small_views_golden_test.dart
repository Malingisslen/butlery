/// The guest's Hem, the empty Hem, the introduction's allergen step, a
/// party's empty place and a teen's Mitt hushåll, light and dark and at
/// 200 % text, and cooking mode in landscape at 200 %. Linux only, like the
/// other baselines here.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/free_place_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../widget/guest/guest_test_support.dart';
import '../design_states/hosts/hem_hosts.dart' show hemHosts;
import '../design_states/hosts/review_hosts_a.dart' show reviewAHosts;
import '../design_states/hosts/review_hosts_b.dart' show reviewBHosts;
import '../design_states/hosts/task_hosts.dart' show taskHosts;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';
import '../design_states/state_hosts.dart';
import '../design_states/state_runner.dart';
import 'linux_golden_helper.dart';

final _guestHem = StateHost(
  build: (ctx) async {
    final home = await hemHosts['hem::DEFAULT']!.build(ctx);
    TestServiceLocator.registerSingleton<AuthService>(
      FakeAuthService(FakeUser(isAnonymous: true)),
    );
    return home;
  },
);

final _allergenStep = StateHost(
  build: reviewAHosts['OnboardingView']!.build,
  reach: (tester, ctx) async {
    final pages = tester.widget<PageView>(find.byType(PageView));
    final viewModel = tester
        .element(find.byType(PageView))
        .read<OnboardingViewModel>();
    viewModel
      ..nextPage()
      ..nextPage();
    pages.controller!.jumpToPage(viewModel.currentPage);
    await tester.pump(const Duration(milliseconds: 600));
  },
);

final _emptyPlace = StateHost(
  build: (ctx) async => Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showButlerySheet<void>(
          context: context,
          builder: (sheet) => FreePlaceSheet(
            title: 'Förrätt',
            subtitle: sheet.l10n.weeklyMealSheetSubtitle('Torsdag', 'förrätt'),
            showLunchbox: false,
            loadPool: () async => const [],
            picks: (pool, {typed = false}) => const [],
            readWish: (text) =>
                TypedWish.read(text, CodeLexiconProvider.lexicon),
            emptyText: (_) => sheet.l10n.partySafeAllInWeek,
          ),
        ),
        child: const SizedBox(width: 48, height: 48),
      ),
    ),
  ),
  reach: (tester, ctx) async {
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  },
);

final _screens = <String, StateHost>{
  'gast_hem': _guestHem,
  'hem_tomt': hemHosts['hem::EMPTY']!,
  'introduktion_allergener': _allergenStep,
  'ledig_plats_bjudning': _emptyPlace,
  'mitt_hushall_tonaring': reviewBHosts['MinFamiljViewTeen']!,
};

const _variants = [
  ('light', Brightness.light, 1.0),
  ('dark', Brightness.dark, 1.0),
  ('200_light', Brightness.light, 2.0),
];

void main() {
  refuseUpdateOffLinux();
  final skip = !(linuxGoldensCompareHere || goldenSmokeRun);

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  for (final MapEntry(key: name, value: host) in _screens.entries) {
    for (final (suffix, mode, scale) in _variants) {
      testWidgets('${name}_$suffix', (tester) async {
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
          textScale: scale,
          host: host,
        );
        if (linuxGoldensCompareHere) {
          await expectScreenGolden('goldens/${name}_$suffix.png');
        }
        await finishState(tester, run);
      }, skip: skip);
    }
  }

  // BUT-2762: a 360 high landscape window at 200 % text has no timer hint.
  for (final mode in Brightness.values) {
    final file = 'lagning_liggande_200_${mode.name}';
    testWidgets(file, (tester) async {
      // A first run, so the hint would show if the window had room.
      SharedPreferences.setMockInitialValues({});
      SwipeHintBanner.startNewRunForTest();
      final run = await pumpState(
        tester,
        StateRow(
          view: file,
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
        textScale: 2,
        host: taskHosts['matlagningsläge::DEFAULT'],
      );
      if (linuxGoldensCompareHere) {
        await expectScreenGolden('goldens/$file.png');
      }
      await finishState(tester, run);
    }, skip: skip);
  }
}
