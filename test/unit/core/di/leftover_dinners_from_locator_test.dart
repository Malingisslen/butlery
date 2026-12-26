// BUT-2540: the switch and the household size leftover evenings go by.

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

class _MockProfileReader extends Mock implements OwnProfileReader {}

class _MockHouseholds extends Mock implements HouseholdService {}

class _MockFlags extends Mock implements FeatureFlagService {}

WeeklyMenuPlan _week({String? householdId}) => WeeklyMenuPlan(
  id: 'w',
  userId: 'u1',
  householdId: householdId,
  weekStartDate: DateTime(2026, 4, 6),
  entries: const [],
  createdAt: DateTime(2026, 4, 6),
  updatedAt: DateTime(2026, 4, 6),
);

void main() {
  final container = GetIt.instance;

  setUp(() async {
    await container.reset();
    ServiceLocator.initialize(DIContainer());
  });
  tearDown(() async {
    ServiceLocator.reset();
    await container.reset();
  });

  void profile(int? size) {
    final reader = _MockProfileReader();
    when(() => reader.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime.utc(2026),
        lastActiveAt: DateTime.utc(2026),
        householdSize: size,
      ),
    );
    container.registerSingleton<OwnProfileReader>(reader);
  }

  void members(List<String> ids) {
    final households = _MockHouseholds();
    when(households.getHouseholdMemberIds).thenReturn(ids);
    container.registerSingleton<HouseholdService>(households);
  }

  test('the switch is off when nothing answers for it', () {
    expect(leftoverDinnersEnabled(), isFalse);
  });

  test('the switch follows its flag', () {
    final flags = _MockFlags();
    when(
      () => flags.isEnabled(FeatureFlags.enableLeftoverDinners),
    ).thenReturn(true);
    container.registerSingleton<FeatureFlagService>(flags);

    expect(leftoverDinnersEnabled(), isTrue);
  });

  test(
    'the usual week switched off on this device is read before the answer',
    () async {
      SharedPreferences.setMockInitialValues({
        'menu_leftover_dinners_v1_u1': false,
      });
      final usual = UsualWeekDays(currentUserId: () => 'u1');
      addTearDown(usual.dispose);
      container.registerSingleton<UsualWeekDays>(usual);

      expect(await leftoverDinnersWanted(), isFalse);
    },
  );

  test('evenings are wanted when there is no usual week to ask', () async {
    expect(await leftoverDinnersWanted(), isTrue);
  });

  test('an own week is planned for the size in the settings', () {
    profile(2);
    members(['u1', 'u2', 'u3']);

    expect(leftoverHouseholdSize(_week()), 2);
  });

  test('a household week never counts fewer than its members', () {
    profile(2);
    members(['u1', 'u2', 'u3']);

    expect(leftoverHouseholdSize(_week(householdId: 'h')), 3);
  });

  test('a household week keeps a size that counts more than its members', () {
    profile(5);
    members(['u1', 'u2']);

    expect(leftoverHouseholdSize(_week(householdId: 'h')), 5);
  });

  test('a size nobody filled in is unknown, not guessed', () {
    profile(null);
    members(['u1', 'u2']);

    expect(leftoverHouseholdSize(_week()), isNull);
    expect(leftoverHouseholdSize(_week(householdId: 'h')), isNull);
  });
}
