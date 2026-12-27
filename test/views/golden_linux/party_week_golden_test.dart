/// BUT-2546: a dinner party in the calendar, the list and the question card,
/// on a 360 dp phone.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/party/party_ask_card.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/party_fixtures.dart';
import '../../test_support/party_week_harness.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockWeek extends Mock implements WeeklyMenuPlanViewModel {}

class _MockRequest extends Mock implements ParsedMenuRequest {}

/// Saturday's party among plain dinners. With a main dish the starter is one the
/// guests cannot eat, so the cell has a mark; without one the cell has none.
WeeklyMenuPlan _week({bool main = true}) {
  final party = saturdayParty(needs: nutFree, starter: main ? 'nut' : 'soup');
  return party.copyWith(
    entries: [
      partyDish('e-mon', DayOfWeek.mon, recipeId: 'safe'),
      partyDish('e-wed', DayOfWeek.wed, recipeId: 'soup'),
      ...party.entries.where((e) => main || e.id != 'e-main'),
    ],
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shoot(
    WidgetTester tester,
    String file,
    Brightness mode,
    Widget child,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: themeFor(mode),
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
    await expectScreenGolden('goldens/$file.png');
  }

  Widget table(PartyWeek week) => CalendarWeekTable(
    vm: week.vm,
    plan: week.vm.plan!,
    todayIndex: -1,
    roster: const [],
    partyEnabled: () => true,
    onTapEmptySlot: (_, _) {},
    onTapRecipe: (_, {presentServings}) {},
    onTapOvrigt: (_) {},
    onTapPresence: (_, _) {},
    onTapMeal: (_, _) {},
    onTapLunchbox: (_, _) {},
  );

  Widget list(PartyWeek week) => WeekMealList(
    vm: week.vm,
    plan: week.vm.plan!,
    partyEnabled: () => true,
    onTapEmptySlot: (_, _) {},
    onTapMeal: (_, _) {},
    onTapOvrigt: (_) {},
  );

  for (final mode in Brightness.values) {
    for (final (name, main, height, build) in [
      ('party_kalender', true, 800.0, table),
      ('party_kalender_utan_varmratt', false, 800.0, table),
      ('party_lista', true, 800.0, list),
      ('party_lista_utan_varmratt', false, 800.0, list),
    ]) {
      final file = '${name}_${mode.name}';
      testWidgets(
        file,
        (tester) async {
          setStateSurface(tester, size: Size(360, height));
          final week = PartyWeek(_week(main: main));
          addTearDown(week.dispose);
          await week.load();
          await shoot(
            tester,
            file,
            mode,
            SingleChildScrollView(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: build(week),
            ),
          );
        },
        // Compared where it was made, pumped everywhere with the smoke flag.
        skip: !linuxGoldensCompareHere && !goldenSmokeRun,
      );
    }

    final file = 'party_fragekort_${mode.name}';
    testWidgets(
      file,
      (tester) async {
        setStateSurface(tester, size: const Size(360, 220));
        final vm = _MockWeek();
        final request = _MockRequest();
        when(() => request.eaterCounts).thenReturn(const [
          EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 8),
        ]);
        when(() => vm.lastParsedRequest).thenReturn(request);
        when(
          () => vm.plan,
        ).thenReturn(partyWeek(counts: {DayOfWeek.sat: 8}));
        when(() => vm.onTrip).thenReturn(false);
        when(() => vm.selectionMode).thenReturn(false);
        await shoot(
          tester,
          file,
          mode,
          MultiProvider(
            providers: [
              ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(value: vm),
              ChangeNotifierProvider<HouseholdWeekViewModel?>.value(
                value: null,
              ),
            ],
            child: SingleChildScrollView(
              child: PartyAskCard(
                partyEnabled: () => true,
                householdSize: (_) => 3,
                userId: () => 'u',
              ),
            ),
          ),
        );
      },
      skip: !linuxGoldensCompareHere && !goldenSmokeRun,
    );
  }
}
