/// BUT-2546: with the flag off nothing on the week leads to a party, and with
/// it on the three ways in are there.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_root_actions.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

class _MockMenu extends Mock implements MenuViewModel {}

const _sat = DayOfWeek.sat;

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Future<PartyWeek> pump(
    WidgetTester tester,
    void Function(BuildContext context, PartyWeek week) open, {
    Widget Function(BuildContext context, PartyWeek week)? bar,
  }) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(
      partyWeek(
        entries: [partyDish('e-main', _sat, recipeId: 'roast')],
      ),
    );
    addTearDown(week.dispose);
    await week.load();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => Column(
            children: [
              if (bar != null) bar(context, week),
              TextButton(
                onPressed: () => open(context, week),
                child: const Text('open'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return week;
  }

  for (final on in [false, true]) {
    final expected = on ? findsOneWidget : findsNothing;

    testWidgets('the week menu ⋮, flag $on', (tester) async {
      await pump(
        tester,
        (_, _) {},
        bar: (context, week) {
          final menu = _MockMenu();
          when(() => menu.hasMenu).thenReturn(false);
          return Row(
            children: buildVeckomenyRootActions(
              context,
              viewModel: menu,
              planViewModel: week.vm,
              weekEditable: false,
              isLiveMenu: false,
              onSave: () {},
              onClear: () {},
              canSaveWeek: false,
              onSaveWeek: () {},
              canShareImage: false,
              onShareImage: () {},
              partyEnabled: () => on,
            ).skip(1).toList(),
          );
        },
      );
      await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
      await tester.pumpAndSettle();

      expect(find.text('Planera en bjudning'), expected);
      if (!on) return;
      await tester.tap(find.text('Planera en bjudning'));
      await tester.pumpAndSettle();
      expect(find.text('Vilken dag är bjudningen?'), findsOneWidget);
    });

    testWidgets('the middag dish sheet, flag $on', (tester) async {
      await pump(
        tester,
        (context, week) => showMealActions(
          context,
          vm: week.vm,
          day: _sat,
          slot: MealSlot.middag,
          openRecipe: (_) {},
          swapSuggestions: () async => const [],
          partyEnabled: () => on,
        ),
      );

      expect(find.byKey(const ValueKey('dish-sheet-party')), expected);
    });

    testWidgets('"Vilka äter?" with a guest, flag $on', (tester) async {
      await pump(
        tester,
        (context, week) async {
          await week.vm.setSlotPresence(
            _sat,
            MealSlot.middag,
            ['a'],
            count: 3,
          );
          if (!context.mounted) return;
          await openEatersForMeal(
            context,
            vm: week.vm,
            roster: const [
              HouseholdRosterMember(
                memberId: 'a',
                type: HouseholdMemberType.user,
                displayName: 'Malin',
                isMinor: false,
              ),
            ],
            day: _sat,
            slot: MealSlot.middag,
            perMealAllergens: false,
            openRecipe: (_, _) async {},
            partyEnabled: () => on,
          );
        },
      );

      expect(find.byKey(const ValueKey('eaters-party')), expected);
      expect(
        find.textContaining('Gäst med allergi?'),
        on ? findsNothing : findsOneWidget,
      );
    });
  }
}
