/// V-10: a suggestion is placed in the saved week from either tab. The same
/// wish over the same empty week puts the same dishes on the same places
/// whether Generera was pressed in Kalender or in Lista.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

import 'veckomeny_flow_harness.dart';

final _sv = AppLocalizationsSv();

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.menu.next = {
      'Middag': [flowDinner(1), flowDinner(2), flowDinner(3)],
    };
  });

  tearDown(() => h.tearDown());

  Set<(DayOfWeek, MealSlot, String)> placed(WeeklyMenuPlan plan) => {
    for (final e in plan.entries) (e.day, e.slot, e.recipeId),
  };

  testWidgets('Generera in Kalender and in Lista over the same empty week '
      'save the same placement', (tester) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester);

      await h.generate(tester, 'tre middagar');
      await tester.pumpAndSettle();
      expect(h.repository.saves, hasLength(1), reason: 'Kalender placed it');
      final fromKalender = placed(h.repository.saves.single);
      expect(fromKalender, hasLength(3), reason: 'premise: three dishes');

      // Ångra takes the placement back, so the week is empty for the second
      // pass.
      await tester.tap(find.text(_sv.commonUndo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(h.repository.saves, hasLength(2));
      expect(h.repository.saves.last.entries, isEmpty, reason: 'premise');

      await tester.tap(find.text(_sv.weeklyMenuToggleList));
      await tester.pumpAndSettle();
      await h.generate(tester, 'tre middagar');
      await tester.pumpAndSettle();

      expect(h.repository.saves, hasLength(3), reason: 'Lista placed it');
      expect(placed(h.repository.saves.last), fromKalender);
      expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
    });
  });
}
