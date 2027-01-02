/// BUT-2546: the party's own page on a 360 dp phone, with a dish the guests
/// cannot eat and one nobody has checked, with every dish known free, and with
/// only a main dish and "Senast ni bjöd" under it.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import '../../infrastructure/factories/mock_factory.dart';
import 'package:butlery/services/auth_service.dart';
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/views/party/party_dinner_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/party_fixtures.dart';
import '../../test_support/party_week_harness.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

WeeklyMenuPlan _onlyMain() => partyWeek(
  entries: [partyDish('e-main', DayOfWeek.sat, recipeId: 'safe')],
  parties: {DayOfWeek.sat: const {}},
  counts: {DayOfWeek.sat: 8},
);

/// [saturdayParty] in the week that has just ended.
WeeklyMenuPlan _lastWeek() {
  final now = clock.now();
  final party = saturdayParty();
  return partyWeek(
    monday: IsoWeekUtils.weekStartOf(
      DateTime(now.year, now.month, now.day - 7),
    ),
    entries: party.entries,
    parties: party.parties,
    counts: {DayOfWeek.sat: 6},
  );
}

const _scale = int.fromEnvironment('GSCALE', defaultValue: 1);

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    await loadGoldenFonts();
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(isAuthenticated: true),
    );
  });

  for (final (name, plan) in [
    (
      'party_sida_varning',
      saturdayParty(needs: nutFree, starter: 'nut', dessert: 'unknown'),
    ),
    ('party_sida_fri', saturdayParty(needs: nutFree)),
    ('party_sida_senast', _onlyMain()),
  ]) {
    for (final mode in Brightness.values) {
      final file = '${name}_${mode.name}';
      testWidgets(
        file,
        (tester) async {
          setStateSurface(tester, size: const Size(360, 800));
          final week = PartyWeek(plan);
          final before = _lastWeek();
          week.earlier[before.weekStartDate] = before;
          addTearDown(week.dispose);
          await week.load();
          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: navigator,
              debugShowCheckedModeBanner: false,
              theme: themeFor(mode),
              locale: const Locale('sv'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(_scale.toDouble())),
                child: child!,
              ),
              home: const Scaffold(),
            ),
          );
          // Pushed, as the app opens it, so the bar has its back arrow.
          unawaited(
            navigator.currentState!.push(
              MaterialPageRoute<void>(
                builder: (_) => PartyDinnerView(
                  vm: week.vm,
                  day: DayOfWeek.sat,
                  householdSize: (_) => 3,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (linuxGoldensCompareHere) {
            await expectScreenGolden(
              'goldens/$file${_scale == 1 ? '' : '_$_scale'}.png',
            );
          }
        },
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    }
  }
}
