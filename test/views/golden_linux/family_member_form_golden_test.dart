/// The diner form (H-133, H-134, U-08, U-29) on a 360 dp phone: an existing
/// child with consent, an adult, and the question asked before a child with
/// allergies becomes one.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/views/family/family_member_form_view.dart';
import 'package:butlery/views/family/profile_colors.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockDinerProfileRepository extends Mock
    implements DinerProfileRepository {}

class _MockHouseholdRosterService extends Mock
    implements HouseholdRosterService {}

DinerProfile _child() => DinerProfile(
  id: 'd1',
  householdId: 'h1',
  name: 'Siri',
  ageBand: DinerAgeBand.child,
  avatarColor: kProfileColors.first,
  createdBy: 'test-user-123',
  allergenPreferences: UserAllergenPreferences(
    trackedAllergens: const {'ägg'},
    trackedDietary: const {},
  ),
  guardianConsent: GuardianConsent(
    byUid: 'test-user-123',
    at: DateTime.utc(2026, 5, 1, 12),
    consentVersion: 'v2',
    includesAllergenConsent: true,
  ),
);

void main() {
  final sv = AppLocalizationsSv();

  setUpAll(loadGoldenFonts);

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();

    final households = _MockHouseholdRepository();
    when(
      () => households.ensureForUser(any()),
    ).thenAnswer((_) async => Household.create(creatorId: 'test-user-123'));
    TestServiceLocator.registerSingleton<HouseholdRepository>(households);

    final diners = _MockDinerProfileRepository();
    when(
      () => diners.getByHousehold(any()),
    ).thenAnswer((_) async => <DinerProfile>[]);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(diners);

    final roster = _MockHouseholdRosterService();
    when(() => roster.getRoster(any())).thenAnswer((_) async => []);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
  });

  Future<void> open(
    WidgetTester tester,
    Brightness mode, {
    DinerProfile? existing,
    Size size = const Size(360, 900),
    double textScale = 1,
  }) async {
    setStateSurface(tester, size: size);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      stateApp(
        mode: mode,
        textScale: textScale,
        navigatorKey: navigator,
        home: const Scaffold(),
      ),
    );
    // Pushed, so the top bar draws its back arrow.
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => FamilyMemberFormView(existing: existing),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  // Compared where it was made, pumped everywhere with the smoke flag.
  final skip = !linuxGoldensCompareHere && !goldenSmokeRun;

  for (final mode in Brightness.values) {
    testWidgets('matgast_barn_${mode.name}', (tester) async {
      await open(tester, mode, existing: _child());
      await expectScreenGolden('goldens/matgast_barn_${mode.name}.png');
    }, skip: skip);

    testWidgets('matgast_vuxen_${mode.name}', (tester) async {
      await open(tester, mode);
      await tapText(tester, sv.ageBandAdult);
      await expectScreenGolden('goldens/matgast_vuxen_${mode.name}.png');
    }, skip: skip);
  }

  testWidgets('ruta_byt_till_vuxen_200_light', (tester) async {
    await open(
      tester,
      Brightness.light,
      existing: _child(),
      size: const Size(360, 800),
      textScale: 2,
    );
    await tapText(tester, sv.ageBandAdult);
    expect(find.text(sv.familyAdultSwitchTitle), findsOneWidget);
    await expectScreenGolden('goldens/ruta_byt_till_vuxen_200_light.png');
  }, skip: skip);
}
