/// BUT-2561 del 5c: `HouseholdService.householdsForCurrentUser`, the list the
/// "Mitt hem" row is built from. It asks the household repository for the
/// signed-in account's households, and a read that fails answers null, never
/// an empty list that would read as "in no household".
///
/// The call runs through the auth-gated `executeServiceOperation`, whose
/// pre-flight reads the production locator.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

class _MockFriendsService extends Mock implements UnifiedFriendsService {}

class _MockUserService extends Mock implements UserService {}

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

Household _household(String id) => Household.create(
  creatorId: 'owner',
).copyWith(name: id);

void main() {
  late _MockHouseholdRepository households;
  late HouseholdService service;
  HouseholdRepository? linkedHouseholds;
  String? linkedUserId;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'owner');
    households = _MockHouseholdRepository();
    linkedHouseholds = households;
    linkedUserId = 'owner';
    service = HouseholdService(
      friendsService: _MockFriendsService(),
      userService: _MockUserService(),
      links: HouseholdLinks(
        featureFlags: () => null,
        households: () => linkedHouseholds,
        dinerProfiles: () => null,
        roster: () => null,
        householdService: () => null,
        allergenShares: () => null,
        currentUserId: () => linkedUserId,
      ),
    );
  });

  test('lists the signed-in account\'s households', () async {
    final both = [_household('a'), _household('b')];
    when(() => households.getForUser('owner')).thenAnswer((_) async => both);

    expect(await service.householdsForCurrentUser(), both);
    verify(() => households.getForUser('owner')).called(1);
  });

  test('a failed read answers null', () async {
    when(
      () => households.getForUser('owner'),
    ).thenThrow(StateError('offline'));

    expect(await service.householdsForCurrentUser(), isNull);
    verify(() => households.getForUser('owner')).called(1);
  });

  test('no signed-in account or repository answers null', () async {
    linkedUserId = null;
    expect(await service.householdsForCurrentUser(), isNull);

    linkedUserId = 'owner';
    linkedHouseholds = null;
    expect(await service.householdsForCurrentUser(), isNull);
  });
}
