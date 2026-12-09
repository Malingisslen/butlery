// The first-use swipe hint teaches the list row's swipe, so Mina recept shows
// it in list view and not in grid view, where the card has no swipe.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';

import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_hosts.dart';
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

const _screen = Size(390, 844);

void main() {
  setUpAll(registerHostFallbacks);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SwipeHintBanner.startNewRunForTest();
  });

  Future<StateRun> pumpLibrary(
    WidgetTester tester, {
    required bool grid,
  }) async {
    final run = await pumpState(
      tester,
      StateRow(
        view: 'mina_recept',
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
      size: _screen,
      host: minaReceptHostWith(grid: grid),
    );
    await tester.pump(const Duration(milliseconds: 400));
    return run;
  }

  final hint = find.text(AppLocalizationsSv().recipeSwipeHintText);

  testWidgets('list view shows the swipe hint', (tester) async {
    final run = await pumpLibrary(tester, grid: false);

    expect(hint, findsOneWidget);
    await finishState(tester, run);
  });

  testWidgets('grid view shows no swipe hint', (tester) async {
    final run = await pumpLibrary(tester, grid: true);

    expect(hint, findsNothing);
    await finishState(tester, run);
  });
}
