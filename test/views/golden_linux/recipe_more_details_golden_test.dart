/// The bottom of the recipe form with "Fler uppgifter" closed and open, and
/// the cooking-mode step at 200 % text scrolled to its end above the
/// microphone. Linux only, like the other baselines here.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/views/cooking_mode/cooking_step_card.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../design_states/hosts/recipe_hosts.dart' show editRecipeHostFor;
import '../design_states/hosts/task_hosts.dart' show taskHosts;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';
import '../design_states/state_hosts.dart';
import '../design_states/state_runner.dart';
import 'linux_golden_helper.dart';

StateRow _row(String view) => StateRow(
  view: view,
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

final _moreRow = find.byKey(const ValueKey('recipe-form-more-details'));

void main() {
  refuseUpdateOffLinux();
  final skip = !(linuxGoldensCompareHere || goldenSmokeRun);

  setUpAll(() async {
    registerHostFallbacks();
    await loadGoldenFonts();
  });

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';

    for (final open in [false, true]) {
      final name = 'recept_fler_uppgifter_${open ? 'oppen' : 'stangd'}';
      testWidgets('$name ($modeName)', (tester) async {
        final run = await pumpState(
          tester,
          _row(name),
          mode,
          host: editRecipeHostFor(
            RecipeFactory.build(
              id: 'recipe-linsgryta',
              title: 'Linsgryta',
              createdBy: 'test-user-123',
              rating: 4,
              sourceUrl: 'https://www.ica.se/recept/linsgryta',
              personalTagIds: const [],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          _moreRow,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        // The section starts open, because the recipe has a rating and a
        // source.
        if (!open) {
          await Scrollable.ensureVisible(
            tester.element(_moreRow),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(_moreRow);
          await tester.pumpAndSettle();
        }
        await Scrollable.ensureVisible(
          tester.element(_moreRow),
          alignment: open ? 0.15 : 0.85,
        );
        await tester.pumpAndSettle();
        if (linuxGoldensCompareHere) {
          await expectScreenGolden('goldens/${name}_$modeName.png');
        }
        await finishState(tester, run);
      }, skip: skip);
    }

    testWidgets('lagning_mikrofon_200 ($modeName)', (tester) async {
      final run = await pumpState(
        tester,
        _row('lagning_mikrofon_200'),
        mode,
        textScale: 2,
        host: StateHost(build: taskHosts['matlagningsläge::DEFAULT']!.build),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final scroll = tester.state<ScrollableState>(
        find
            .ancestor(
              of: find.byType(CookingStepCard),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 500));
      if (linuxGoldensCompareHere) {
        await expectScreenGolden('goldens/lagning_mikrofon_200_$modeName.png');
      }
      await finishState(tester, run);
    }, skip: skip);
  }
}
