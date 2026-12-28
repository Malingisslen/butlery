// "Lämna hushållet" in Mitt hushåll (H-66): the row leaves the household's
// group through the same questions as the group's own page, in the
// household's words, and reads nothing before it is tapped.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/social/group_hand_over_outcome.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/friends/friend_category_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/social_group_detail_viewmodel.dart';
import 'package:butlery/widgets/social/groups/leave_group_flow.dart';
import 'package:butlery/widgets/family/leave_household_row.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/child_warning_fixture.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../views/helpers/view_test_helpers.dart';

class _MockGroups extends Mock implements FriendCategoryRepository {}

final _at = DateTime(2026, 12, 1);

UserProfile _person(String uid, String name) => UserProfile(
  uid: uid,
  displayName: name,
  email: '$uid@example.com',
  joinedAt: _at,
  lastActiveAt: _at,
);

void main() {
  late MockUnifiedFriendsService friends;
  late MockFriendsCategoriesOperations categories;
  late FakePermissionService permissions;
  late _MockGroups groups;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    friends = MockUnifiedFriendsService();
    categories = MockFriendsCategoriesOperations();
    permissions = FakePermissionService();
    groups = _MockGroups();
    final users = MockUserService()
      ..setUserState(
        users: {'me': _person('me', 'Malin'), 'erik': _person('erik', 'Erik')},
      );
    friends.setFriendsState(categories: categories);
    when(() => friends.refresh()).thenAnswer((_) async {});
    when(() => friends.sentInvitations).thenReturn(const []);
    when(() => friends.friendsCategoryRepositoryInternal).thenReturn(groups);
    when(() => friends.getCategoryById('g1')).thenReturn(
      FriendCategory(
        id: 'g1',
        name: 'Familjen',
        ownerId: 'erik',
        friendUserIds: const ['me', 'erik'],
        createdAt: _at,
        updatedAt: _at,
      ),
    );
    when(
      () => categories.removeFriendFromCategoryWithReason(any(), any()),
    ).thenAnswer((_) async => null);
    permissions.setPermissionState(currentUserId: 'me', isAuthenticated: true);
    permissions.setGroupAdmin(isAdmin: false);
    TestServiceLocator.registerMock<UnifiedFriendsService>(friends);
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<PermissionService>(permissions);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  /// The row on a page pushed over "Mer", so a leave has somewhere to go.
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: LeaveHouseholdRow(groupId: 'g1'),
                  ),
                ),
              ),
              child: const Text('Mer'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mer'));
    await tester.pumpAndSettle();
    verifyNever(() => friends.refresh());
    await tester.tap(find.text('Lämna hushållet'));
    await tester.pumpAndSettle();
  }

  testWidgets('says the group is left too, then leaves and goes back', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Lämna hushållet?'), findsOneWidget);
    expect(
      find.textContaining('Du lämnar också gruppen ”Familjen”.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Lämna'));
    await tester.pumpAndSettle();
    verify(
      () => categories.removeFriendFromCategoryWithReason('me', 'g1'),
    ).called(1);
    expect(find.text('Mer'), findsOneWidget);
    expect(find.text('Du har lämnat hushållet'), findsOneWidget);
  });

  testWidgets('Avbryt leaves nothing and stays', (tester) async {
    await open(tester);
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    verifyNever(
      () => categories.removeFriendFromCategoryWithReason(any(), any()),
    );
    expect(find.text('Lämna hushållet'), findsOneWidget);
  });

  for (final (name, answer) in [
    ('refuses', () async => MemberRemovalFailure.notSaved),
    ('throws', () async => throw StateError('boom')),
  ]) {
    testWidgets('a leave the server $name is said and the page stays', (
      tester,
    ) async {
      when(
        () => categories.removeFriendFromCategoryWithReason(any(), any()),
      ).thenAnswer((_) => answer());
      await open(tester);
      await tester.tap(find.text('Lämna'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Det gick inte att lämna hushållet.'),
        findsOneWidget,
      );
      expect(find.text('Lämna hushållet'), findsOneWidget);
    });
  }

  testWidgets('leaving without a connection says so and the page stays', (
    tester,
  ) async {
    when(
      () => categories.removeFriendFromCategoryWithReason(any(), any()),
    ).thenAnswer((_) async => MemberRemovalFailure.offline);
    await open(tester);
    await tester.tap(find.text('Lämna'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(AppLocalizationsSv().errorNetwork),
      findsOneWidget,
    );
    expect(find.text('Lämna hushållet'), findsOneWidget);
  });

  testWidgets('a group that cannot be read is said, and nothing is asked', (
    tester,
  ) async {
    when(() => friends.getCategoryById('g1')).thenReturn(null);
    await open(tester);
    expect(find.text('Lämna hushållet?'), findsNothing);
    expect(
      find.textContaining('Det gick inte att lämna hushållet.'),
      findsOneWidget,
    );
  });

  /// Malin owns the group: the picker comes first, then the question.
  Future<void> openAsOwner(
    WidgetTester tester,
    GroupHandOverOutcome outcome,
  ) async {
    permissions.setGroupAdmin(isAdmin: true);
    when(
      () => groups.handOverGroup(any(), any()),
    ).thenAnswer((_) async => outcome);
    await open(tester);
    expect(find.text('Lämna hushållet?'), findsNothing);
    await tester.tap(find.text('Erik'));
    await tester.pumpAndSettle();
    expect(find.text('Lämna hushållet?'), findsOneWidget);
    verifyNever(() => groups.handOverGroup(any(), any()));
  }

  testWidgets('the owner picks who takes over, confirms, and only then hands '
      'over', (tester) async {
    await openAsOwner(tester, GroupHandOverOutcome.done);
    await tester.tap(find.text('Lämna'));
    await tester.pumpAndSettle();
    verify(() => groups.handOverGroup('g1', 'erik')).called(1);
    verifyNever(
      () => categories.removeFriendFromCategoryWithReason(any(), any()),
    );
    expect(find.text('Mer'), findsOneWidget);
    expect(find.text('Du har lämnat hushållet'), findsOneWidget);
  });

  testWidgets('an owner who declines after picking hands nothing over', (
    tester,
  ) async {
    await openAsOwner(tester, GroupHandOverOutcome.done);
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    verifyNever(() => groups.handOverGroup(any(), any()));
  });

  final sv = AppLocalizationsSv();
  for (final (outcome, words) in [
    (
      GroupHandOverOutcome.newOwnerNotInHousehold,
      sv.groupHandOverNotInHousehold('Erik'),
    ),
    (GroupHandOverOutcome.unavailable, sv.groupHandOverUnavailable),
    (GroupHandOverOutcome.failed, sv.groupCouldNotTransferOwnership),
  ]) {
    testWidgets('a handover that ends ${outcome.name} says its own words and '
        'the page stays', (tester) async {
      await openAsOwner(tester, outcome);
      await tester.tap(find.text('Lämna'));
      await tester.pumpAndSettle();
      expect(find.textContaining(words), findsOneWidget);
      expect(find.text('Lämna hushållet'), findsOneWidget);
    });
  }

  // BUT-2764: the children's profiles go with the last adult.
  void markAsHousehold({required String ownerId, bool child = true}) {
    when(() => friends.getCategoryById('g1')).thenReturn(
      FriendCategory(
        id: 'g1',
        name: 'Familjen',
        ownerId: ownerId,
        friendUserIds: const ['me', 'erik'],
        isHousehold: true,
        createdAt: _at,
        updatedAt: _at,
      ),
    );
    ChildWarningFixture(
      child: child,
      groupOwnerId: ownerId,
    ).register(permission: false);
  }

  for (final child in [true, false]) {
    testWidgets('leaving a household with${child ? '' : 'out'} a child '
        'profile', (tester) async {
      markAsHousehold(ownerId: 'erik', child: child);
      await open(tester);
      expect(
        find.textContaining(sv.childProfilesDeletedIfLastAdult),
        child ? findsOneWidget : findsNothing,
      );
    });

    testWidgets('an owner leaving a household with${child ? '' : 'out'} a '
        'child profile', (tester) async {
      permissions.setGroupAdmin(isAdmin: true);
      markAsHousehold(ownerId: 'me', child: child);
      final shows = child ? findsOneWidget : findsNothing;
      await open(tester);
      expect(find.text(sv.childProfilesDeletedIfLastAdult), shows);
      await tester.tap(find.text('Erik'));
      await tester.pumpAndSettle();
      expect(find.text('Lämna hushållet?'), findsOneWidget);
      expect(find.textContaining(sv.childProfilesDeletedIfLastAdult), shows);
    });
  }

  /// The leave flow behind a button that stays on screen, so it can be started
  /// again, as from the group's own page.
  Future<void> pumpFlow(
    WidgetTester tester, {
    required bool asHousehold,
  }) async {
    final viewModel = SocialGroupDetailViewModel.forGroup('g1');
    addTearDown(viewModel.dispose);
    await viewModel.loadGroupData();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => LeaveGroupFlow.run(
              context,
              viewModel: viewModel,
              group: viewModel.group!,
              asHousehold: asHousehold,
              onDeleteEmptyGroup: () async {},
              onLeft: (_) {},
            ),
            child: const Text('Mer'),
          ),
        ),
      ),
    );
  }

  for (final child in [true, false]) {
    testWidgets('"Lämna gruppen" on a household with${child ? '' : 'out'} a '
        'child profile', (tester) async {
      markAsHousehold(ownerId: 'erik', child: child);
      await pumpFlow(tester, asHousehold: false);
      await tester.tap(find.text('Mer'));
      await tester.pumpAndSettle();
      expect(find.text(sv.groupLeaveTitle), findsOneWidget);
      expect(
        find.textContaining(sv.childProfilesDeletedIfLastAdult),
        child ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('after Avbryt the question is asked again', (tester) async {
    markAsHousehold(ownerId: 'erik');
    await pumpFlow(tester, asHousehold: true);
    await tester.tap(find.text('Mer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mer'));
    await tester.pumpAndSettle();
    expect(find.text('Lämna hushållet?'), findsOneWidget);
  });

  // The read is held open, so both taps fall inside it.
  testWidgets('a second tap while the household is checked asks once', (
    tester,
  ) async {
    markAsHousehold(ownerId: 'erik');
    final read = Completer<List<Household>>();
    final fixture = ChildWarningFixture()..register(permission: false);
    when(
      () => fixture.households.getForUser(any()),
    ).thenAnswer((_) => read.future);
    await pumpFlow(tester, asHousehold: true);
    await tester.tap(find.text('Mer'));
    await tester.pump();
    await tester.tap(find.text('Mer'));
    read.complete([warningHousehold()]);
    await tester.pumpAndSettle();
    expect(find.text('Lämna hushållet?'), findsOneWidget);
  });
}
