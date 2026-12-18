/// The Näring tab's row card (a flagged row with two source comparisons and
/// the Livsmedelsverket check, and a queued one), 390 dp wide, light and dark.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/views/admin/nutrition_row_card.dart';

import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

const _boundary = ValueKey('nutrition-row-card-boundary');

const _flagged = NutritionReviewRow(
  id: 'namn-linser',
  sig: 'sig',
  name: 'gröna linser på burk',
  kind: 'food',
  foodId: '3824',
  food: 'Gröna linser konserv. u. lag',
  state: '-',
  gPerDl: '80',
  units: 'burk:240',
  check: 'agent',
  verdict: NutritionRowVerdict.flag,
  uncompared: false,
  uses: 12,
  comparisons: [
    NutritionComparison(
      source: 'mvt',
      unit: 'dl',
      ours: '80',
      theirs: '100.0',
      foodName: 'Linser, grønne, hermetisk',
      deviation: -20,
      flagged: true,
      approx: false,
    ),
    NutritionComparison(
      source: 'usda',
      unit: 'dl',
      ours: '80',
      theirs: '98.1',
      foodName: 'Lentils, canned',
      deviation: -18,
      flagged: true,
      approx: false,
    ),
  ],
);

const _lv = NutritionLvRef(
  name: 'Linser, gröna, konserv',
  unit: 'dl',
  grams: 100,
  approx: false,
);

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    await loadGoldenFonts();
  });

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';
    testWidgets(
      'nutrition_row_card ($modeName)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 520);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: Theme.of(context).colorScheme.surface,
                body: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: _boundary,
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.surface,
                      child: SizedBox(
                        width: 390,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NutritionRowCard(
                              row: _flagged,
                              lv: _lv,
                              queued: false,
                              onApprove: () {},
                              onWrong: () {},
                              onEdit: () {},
                            ),
                            NutritionRowCard(
                              row: _flagged,
                              lv: null,
                              queued: true,
                              onApprove: () {},
                              onWrong: () {},
                              onEdit: () {},
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/nutrition_row_card_$modeName.png',
            of: find.byKey(_boundary),
          );
        }
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );
  }
}
