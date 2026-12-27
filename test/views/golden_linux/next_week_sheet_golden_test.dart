/// Golden for the own-recipe sheet on "Önskat till nästa vecka" without a
/// household (BUT-2541), light and dark, opened from the page's own button.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/widgets/menu/next_week/next_week_page.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockNextWeek extends Mock implements NextWeekService {}

void main() {
  refuseUpdateOffLinux();

  setUpAll(loadGoldenFonts);

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';
    testWidgets(
      'ark_onska_nasta_vecka ($modeName)',
      (tester) async {
        setStateSurface(tester);
        final environment = await StateEnvironment.setUp(online: true);
        addTearDown(environment.tearDown);
        final service = _MockNextWeek();
        when(service.ownMarked).thenReturn([
          RecipeFactory.build(id: 'r1', title: 'Linsgryta'),
        ]);
        when(
          () => service.ownOffered(
            plannedRecipeIds: any(named: 'plannedRecipeIds'),
            query: any(named: 'query'),
          ),
        ).thenReturn([
          RecipeFactory.build(id: 'r2', title: 'Krämig tomatsoppa'),
          RecipeFactory.build(id: 'r3', title: 'Mormors köttbullar'),
          RecipeFactory.build(id: 'r4', title: 'Pannkakor med lingon'),
        ]);

        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: NextWeekPage(service: service),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('next-week-add')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('next-week-offer-r2')),
          findsOneWidget,
        );

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/ark_onska_nasta_vecka_$modeName.png',
          );
        }
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );
  }
}
