import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/family/home_household_viewmodel.dart';

import '../helpers/user_profile_factory.dart';

class MockHouseholdService extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

class MockOwnProfileReader extends Mock implements OwnProfileReader {}

class MockOwnProfileEditor extends Mock implements OwnProfileEditor {}

const homeTestUid = 'me';

HouseholdMember _member(String uid) => HouseholdMember(
  userId: uid,
  permission: SharedListPermission.admin,
  addedAt: DateTime.utc(2026, 1, 1),
);

/// A household with a shared week for [homeTestUid] when [sharedWeek]: two
/// members, linked to the creator's group, week started.
Household homeTestHousehold(
  String id,
  String name, {
  bool sharedWeek = false,
}) => Household(
  id: id,
  name: name,
  members: [_member(homeTestUid), if (sharedWeek) _member('erik')],
  createdBy: homeTestUid,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
  sourceGroupId: sharedWeek ? 'g-$id' : null,
  sourceGroupOwnerId: sharedWeek ? homeTestUid : null,
  householdWeekStartedAt: sharedWeek ? DateTime.utc(2026, 12, 1) : null,
);

class HomeTestRig {
  HomeTestRig({
    this.households,
    this.homeId,
  }) {
    when(() => reader.currentUserProfile).thenAnswer(
      (_) =>
          testUserProfile(uid: homeTestUid).copyWith(homeHouseholdId: homeId),
    );
    when(
      () => service.householdsForCurrentUser(),
    ).thenAnswer((_) async => households);
    when(() => editor.setHomeHousehold(any())).thenAnswer((inv) async {
      homeId = inv.positionalArguments.first as String?;
      return (changed: true, weeksCopied: 0);
    });
  }

  List<Household>? households;
  String? homeId;
  final service = MockHouseholdService();
  final reader = MockOwnProfileReader();
  final editor = MockOwnProfileEditor();

  HomeHouseholdViewModel viewModel() => HomeHouseholdViewModel(
    households: service,
    weekEnabled: () => true,
    profileReader: reader,
    profileEditor: editor,
  );
}
