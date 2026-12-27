// A household with a child's diner profile, registered where
// `childProfileWarningFromLocator` looks (BUT-2764).

import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

import '../di/test_service_locator.dart';
import '../mocks/production_mocks.dart';

class MockWarningHouseholds extends Mock implements HouseholdRepository {}

class MockWarningDiners extends Mock implements DinerProfileRepository {}

class MockWarningProfile extends Mock implements OwnProfileReader {}

final _at = DateTime(2026, 12, 1);

Household warningHousehold({
  List<String> members = const ['me', 'erik'],
  String? groupId = 'g1',
  String groupOwnerId = 'erik',
}) => Household(
  id: 'h1',
  name: 'Familjen',
  members: [
    for (final id in members)
      HouseholdMember(
        userId: id,
        permission: SharedListPermission.edit,
        addedAt: _at,
      ),
  ],
  createdBy: groupOwnerId,
  createdAt: _at,
  updatedAt: _at,
  sourceGroupId: groupId,
  sourceGroupOwnerId: groupId == null ? null : groupOwnerId,
);

DinerProfile warningDiner(DinerAgeBand band) => DinerProfile.create(
  householdId: 'h1',
  name: 'Ella',
  ageBand: band,
  createdBy: 'me',
);

UserProfile warningPerson({required bool adult}) => UserProfile(
  uid: 'me',
  displayName: 'Malin',
  email: 'me@example.com',
  joinedAt: _at,
  lastActiveAt: _at,
  isMinor: !adult,
);

class ChildWarningFixture {
  final households = MockWarningHouseholds();
  final diners = MockWarningDiners();
  final profiles = MockWarningProfile();

  ChildWarningFixture({
    bool adult = true,
    bool child = true,
    String groupOwnerId = 'erik',
  }) {
    when(
      () => profiles.currentUserProfile,
    ).thenReturn(warningPerson(adult: adult));
    when(
      () => households.getForUser(any()),
    ).thenAnswer(
      (_) async => [warningHousehold(groupOwnerId: groupOwnerId)],
    );
    when(
      () => households.shareStanding(any()),
    ).thenAnswer((_) async => null);
    when(() => diners.getByHousehold(any())).thenAnswer(
      (_) async => [
        warningDiner(DinerAgeBand.adult),
        if (child) warningDiner(DinerAgeBand.child),
      ],
    );
  }

  /// [permission] is registered too unless the test has its own.
  void register({bool permission = true}) {
    TestServiceLocator.registerMock<HouseholdRepository>(households);
    TestServiceLocator.registerMock<DinerProfileRepository>(diners);
    TestServiceLocator.registerMock<OwnProfileReader>(profiles);
    if (permission) {
      TestServiceLocator.registerMock<PermissionService>(
        FakePermissionService()
          ..setPermissionState(currentUserId: 'me', isAuthenticated: true),
      );
    }
  }
}
