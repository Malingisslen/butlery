// Rewritten: local pure-Mocks for UnifiedFriendsService and sub-operations
// to avoid centralized concrete @override conflicts with when().

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:butlery/viewmodels/add_members_to_group_viewmodel.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/group_invitation.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/operations/friends_management_operations.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/unified/operations/friends_invitations_operations.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

// Local pure-Mocks: no concrete @override, so when() works on every method.
class _MockFriendsService extends Mock implements UnifiedFriendsService {}

class _MockManagement extends Mock implements FriendsManagementOperations {}

class _MockCategories extends Mock implements FriendsCategoriesOperations {}

class _MockInvitations extends Mock implements FriendsInvitationsOperations {}

void main() {
  late AddMembersToGroupViewModel viewModel;
  late _MockFriendsService mockFriendsService;
  late _MockManagement mockManagement;
  late _MockCategories mockCategories;
  late _MockInvitations mockInvitations;

  const testGroupId = 'group-123';
  late FriendCategory testGroup;
  late List<UserProfile> testFriends;
  late List<GroupInvitation> testInvitations;

  setUpAll(() {
    registerFallbackValue(GroupInvitationStatus.pending);
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();

    mockFriendsService = _MockFriendsService();
    mockManagement = _MockManagement();
    mockCategories = _MockCategories();
    mockInvitations = _MockInvitations();

    testGroup = FriendCategory(
      id: testGroupId,
      ownerId: 'current-user',
      name: 'Min Receptgrupp',
      description: 'En grupp',
      emoji: '🍴',
      friendUserIds: ['existing-member-1', 'existing-member-2'],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      sortOrder: 0,
      isDefault: false,
    );

    testFriends = [
      _profile('friend-1', 'Anna Andersson', email: 'anna@example.com'),
      _profile('friend-2', 'Erik Eriksson', email: 'erik@example.com'),
      _profile('friend-3', 'Maria Nilsson', email: 'maria@example.com'),
      _profile('existing-member-1', 'Existing Member 1'),
      _profile('friend-with-pending', 'Pending Invitation'),
    ];

    testInvitations = [
      GroupInvitation(
        id: 'inv-1',
        fromUserId: 'current-user',
        fromUserName: 'Current User',
        toUserId: 'friend-with-pending',
        groupId: testGroupId,
        groupName: 'Min Receptgrupp',
        groupEmoji: '🍴',
        personalMessage: null,
        status: GroupInvitationStatus.pending,
        sentAt: DateTime.now(),
        respondedAt: null,
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      ),
    ];

    // Wire sub-mocks into the friends service
    when(() => mockFriendsService.categories).thenReturn(mockCategories);
    when(() => mockFriendsService.management).thenReturn(mockManagement);
    when(() => mockFriendsService.invitations).thenReturn(mockInvitations);
    when(() => mockFriendsService.currentUserId).thenReturn('current-user');
    when(() => mockFriendsService.hasError).thenReturn(false);
    when(() => mockFriendsService.isLoading).thenReturn(false);
    when(
      () => mockFriendsService.stateStream,
    ).thenAnswer((_) => const Stream.empty());
    when(() => mockFriendsService.error).thenReturn(null);
    when(() => mockFriendsService.refresh()).thenAnswer((_) async {});

    // Categories stubs
    when(
      () => mockCategories.getCategoryById(testGroupId),
    ).thenReturn(testGroup);
    when(() => mockCategories.getCategoryById(any())).thenReturn(null);
    // Override specific ID after generic stub
    when(
      () => mockCategories.getCategoryById(testGroupId),
    ).thenReturn(testGroup);

    // Management stubs
    when(() => mockManagement.getAllFriends()).thenReturn(testFriends);

    // Invitations stubs
    when(
      () => mockInvitations.getSentInvitations(),
    ).thenReturn(testInvitations);
    when(
      () => mockInvitations.sendGroupInvitations(
        userIds: any(named: 'userIds'),
        groupId: any(named: 'groupId'),
        customMessage: any(named: 'customMessage'),
      ),
    ).thenAnswer(
      (inv) async => {
        for (final id in inv.namedArguments[#userIds] as List<String>) id: true,
      },
    );

    viewModel = AddMembersToGroupViewModel(
      userService: MockUserService(),
      authRepository: FakeAuthRepository(),
      maturityHelper: FakeMaturedAccountHelper(),
      groupId: testGroupId,
      friendsService: mockFriendsService,
    );
    await Future.delayed(Duration.zero);
  });

  tearDown(() async {
    viewModel.dispose();
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  group('Initialization', () {
    test('should initialize with correct group ID', () {
      expect(viewModel.groupId, equals(testGroupId));
    });

    test('should load group data', () {
      expect(viewModel.group, isNotNull);
      expect(viewModel.group?.name, equals('Min Receptgrupp'));
      expect(viewModel.groupName, equals('Min Receptgrupp'));
    });

    test('should exclude existing members from available friends', () {
      expect(viewModel.availableFriends.length, equals(3));
      expect(
        viewModel.availableFriends.any((f) => f.uid == 'existing-member-1'),
        isFalse,
      );
    });

    test('lists the friends who already belong to the group, not the rest', () {
      expect(viewModel.memberFriends.map((f) => f.uid), [
        'existing-member-1',
      ]);
    });

    test('narrows the members with the search query like the others', () {
      viewModel.updateSearch('existing');
      expect(viewModel.memberFriends.map((f) => f.uid), [
        'existing-member-1',
      ]);
      viewModel.updateSearch('Anna');
      expect(viewModel.memberFriends, isEmpty);
    });

    test('a guess stays inside the list it was typed against', () {
      viewModel.updateSearch('Anderson');
      expect(viewModel.filteredFriends.map((f) => f.uid), ['friend-1']);
      expect(viewModel.memberFriends, isEmpty);

      // A member is never offered as pickable.
      viewModel.updateSearch('Exsiting');
      expect(viewModel.filteredFriends, isEmpty);
      expect(viewModel.memberFriends.map((f) => f.uid), ['existing-member-1']);

      // A pending invitee is in neither list.
      viewModel.updateSearch('Pendnig');
      expect(viewModel.filteredFriends, isEmpty);
      expect(viewModel.memberFriends, isEmpty);
    });

    test('should exclude friends with pending invitations', () {
      expect(
        viewModel.availableFriends.any((f) => f.uid == 'friend-with-pending'),
        isFalse,
      );
    });

    test('should sort available friends alphabetically', () {
      final names = viewModel.availableFriends
          .map((f) => f.displayName)
          .toList();
      expect(names, equals(List.of(names)..sort()));
    });

    test('should initialize with empty selection', () {
      expect(viewModel.selectedFriendIds, isEmpty);
      expect(viewModel.hasSelectedFriends, isFalse);
      expect(viewModel.selectedCount, equals(0));
    });

    test('should initialize filtered friends same as available', () {
      expect(viewModel.filteredFriends, equals(viewModel.availableFriends));
    });

    test('should handle missing group gracefully', () async {
      when(() => mockCategories.getCategoryById(any())).thenReturn(null);
      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: 'invalid-group',
        friendsService: mockFriendsService,
      );
      await Future.delayed(Duration.zero);

      expect(vm.hasError, isTrue);
      expect(vm.groupName, equals('Grupp'));
      // P5-U17: the cause, not "Ett fel uppstod" (content-style-guide.md:95).
      expect(vm.error, AppLocale.current.errorGroupNotFound);
      vm.dispose();
    });

    test(
      'a failed friends load names it, not a generic error (P5-U17)',
      () async {
        when(
          () => mockManagement.getAllFriends(),
        ).thenThrow(Exception('unavailable'));
        final vm = AddMembersToGroupViewModel(
          userService: MockUserService(),
          authRepository: FakeAuthRepository(),
          maturityHelper: FakeMaturedAccountHelper(),
          groupId: testGroupId,
          friendsService: mockFriendsService,
        );
        await Future.delayed(Duration.zero);

        expect(vm.error, AppLocale.current.groupAddMembersLoadFailed);
        expect(vm.error, isNot(AppLocale.current.errorGeneric));
        vm.dispose();
      },
    );
  });

  group('Friend Selection', () {
    test('should toggle selection', () {
      viewModel.toggleFriendSelection('friend-1');
      expect(viewModel.isFriendSelected('friend-1'), isTrue);
      expect(viewModel.selectedCount, equals(1));

      viewModel.toggleFriendSelection('friend-1');
      expect(viewModel.isFriendSelected('friend-1'), isFalse);
      expect(viewModel.selectedCount, equals(0));
    });

    test('should select multiple', () {
      viewModel.toggleFriendSelection('friend-1');
      viewModel.toggleFriendSelection('friend-2');
      viewModel.toggleFriendSelection('friend-3');
      expect(viewModel.selectedCount, equals(3));
    });

    test('should select all visible', () {
      viewModel.selectAllVisible();
      expect(viewModel.selectedCount, equals(viewModel.filteredFriends.length));
    });

    test('should clear all selections', () {
      viewModel.selectAllVisible();
      viewModel.clearAllSelections();
      expect(viewModel.hasSelectedFriends, isFalse);
    });

    test('should get selected profiles', () {
      viewModel.toggleFriendSelection('friend-1');
      viewModel.toggleFriendSelection('friend-2');
      final selected = viewModel.selectedFriends;
      expect(selected.length, equals(2));
      expect(selected.any((f) => f.uid == 'friend-1'), isTrue);
    });

    test('should maintain selection when filtering', () {
      viewModel.toggleFriendSelection('friend-1');
      viewModel.toggleFriendSelection('friend-2');
      viewModel.updateSearch('Anna');
      expect(viewModel.selectedCount, equals(2));
    });

    test('should provide immutable selected IDs', () {
      viewModel.toggleFriendSelection('friend-1');
      expect(
        () => viewModel.selectedFriendIds.add('x'),
        throwsUnsupportedError,
      );
    });
  });

  group('Search', () {
    test('should filter by name', () {
      viewModel.updateSearch('Anna');
      expect(viewModel.filteredFriends.length, equals(1));
      expect(
        viewModel.filteredFriends.first.displayName,
        equals('Anna Andersson'),
      );
    });

    test('should be case-insensitive', () {
      viewModel.updateSearch('ERIK');
      expect(viewModel.filteredFriends.length, equals(1));
    });

    test('should trim query', () {
      viewModel.updateSearch('  Anna  ');
      expect(viewModel.searchQuery, equals('anna'));
      expect(viewModel.filteredFriends.length, equals(1));
    });

    test('should clear search', () {
      viewModel.updateSearch('Anna');
      viewModel.clearSearch();
      expect(viewModel.hasSearchQuery, isFalse);
      expect(
        viewModel.filteredFriends.length,
        equals(viewModel.availableFriends.length),
      );
    });

    test('should show empty for no matches', () {
      viewModel.updateSearch('xyz123');
      expect(viewModel.filteredFriends, isEmpty);
    });
  });

  group('Invitation Sending', () {
    test('should send invitations to selected friends', () async {
      viewModel.toggleFriendSelection('friend-1');
      viewModel.toggleFriendSelection('friend-2');

      final result = await viewModel.sendInvitations(
        personalMessage: 'Välkommen!',
      );

      expect(result, isTrue);
      // BUT-2270: one call for everyone. One call per friend tripped the
      // database's one-request-per-10-s limit after the first.
      final captured = verify(
        () => mockInvitations.sendGroupInvitations(
          userIds: captureAny(named: 'userIds'),
          groupId: testGroupId,
          customMessage: 'Välkommen!',
        ),
      ).captured;
      expect(captured, hasLength(1));
      expect(captured.single, unorderedEquals(['friend-1', 'friend-2']));
      expect(viewModel.sentCount, 2);
    });

    test(
      'some invitations failing says how many, and keeps the rest',
      () async {
        when(
          () => mockInvitations.sendGroupInvitations(
            userIds: any(named: 'userIds'),
            groupId: any(named: 'groupId'),
            customMessage: any(named: 'customMessage'),
          ),
        ).thenAnswer((_) async => {'friend-1': true, 'friend-2': false});
        viewModel.toggleFriendSelection('friend-1');
        viewModel.toggleFriendSelection('friend-2');

        final result = await viewModel.sendInvitations();

        expect(result, isTrue);
        expect(viewModel.sentCount, 1);
        expect(viewModel.getInvitationStatusForUser('friend-2'), 'failed');
        expect(
          viewModel.invitationError,
          AppLocale.current.groupInvitationsPartlyFailed(1, 2),
        );
      },
    );

    test('should clear selections after success', () async {
      viewModel.toggleFriendSelection('friend-1');
      await viewModel.sendInvitations();
      expect(viewModel.selectedFriendIds, isEmpty);
    });

    test('should update invitation status on success', () async {
      viewModel.toggleFriendSelection('friend-1');
      await viewModel.sendInvitations();
      expect(viewModel.getInvitationStatusForUser('friend-1'), equals('sent'));
      expect(viewModel.hasInvitationStatus('friend-1'), isTrue);
    });

    test('should handle invitation failure', () async {
      when(
        () => mockInvitations.sendGroupInvitations(
          userIds: any(named: 'userIds'),
          groupId: any(named: 'groupId'),
          customMessage: any(named: 'customMessage'),
        ),
      ).thenAnswer((_) async => {'friend-1': false});

      viewModel.toggleFriendSelection('friend-1');
      final result = await viewModel.sendInvitations();

      expect(result, isFalse);
      expect(
        viewModel.getInvitationStatusForUser('friend-1'),
        equals('failed'),
      );
    });

    test('should set sending state during invitation', () async {
      viewModel.toggleFriendSelection('friend-1');
      bool wasSending = false;
      viewModel.addListener(() {
        if (viewModel.isSendingInvitations) wasSending = true;
      });
      await viewModel.sendInvitations();
      expect(wasSending, isTrue);
      expect(viewModel.isSendingInvitations, isFalse);
    });

    test('should not send if no friends selected', () async {
      final result = await viewModel.sendInvitations();
      expect(result, isFalse);
      verifyNever(
        () => mockInvitations.sendGroupInvitations(
          userIds: any(named: 'userIds'),
          groupId: any(named: 'groupId'),
          customMessage: any(named: 'customMessage'),
        ),
      );
    });

    test('should handle service exception', () async {
      when(
        () => mockInvitations.sendGroupInvitations(
          userIds: any(named: 'userIds'),
          groupId: any(named: 'groupId'),
          customMessage: any(named: 'customMessage'),
        ),
      ).thenThrow(Exception('Network error'));

      viewModel.toggleFriendSelection('friend-1');
      final result = await viewModel.sendInvitations();

      expect(result, isFalse);
      expect(viewModel.invitationError, isNotNull);
    });
  });

  group('cold start (BUT-2189)', () {
    test(
      'loads while the friends service loads, then lists the friends',
      () async {
        // Seeded like the real service's stateStream, which replays its
        // current state to every new listener.
        final states = BehaviorSubject<FriendsServiceState>.seeded(
          const FriendsStateLoading(),
        );
        addTearDown(states.close);
        var serviceLoading = true;
        var friends = <UserProfile>[];
        when(
          () => mockFriendsService.isLoading,
        ).thenAnswer((_) => serviceLoading);
        when(
          () => mockFriendsService.stateStream,
        ).thenAnswer((_) => states.stream);
        when(() => mockManagement.getAllFriends()).thenAnswer((_) => friends);

        final coldViewModel = AddMembersToGroupViewModel(
          userService: MockUserService(),
          authRepository: FakeAuthRepository(),
          maturityHelper: FakeMaturedAccountHelper(),
          groupId: testGroupId,
          friendsService: mockFriendsService,
        );
        addTearDown(coldViewModel.dispose);
        await Future<void>.delayed(Duration.zero);

        expect(coldViewModel.isLoading, isTrue);
        expect(coldViewModel.showEmptyState, isFalse);

        serviceLoading = false;
        friends = testFriends;
        states.add(FriendsStateData(friends: testFriends));
        await Future<void>.delayed(Duration.zero);

        expect(coldViewModel.isLoading, isFalse);
        expect(coldViewModel.availableFriends, isNotEmpty);
      },
    );
  });

  group('dispose (BUT-2189)', () {
    test('stops following the friends service once disposed', () async {
      // A single-subscription controller, so hasListener reflects this one
      // subscription.
      final states = StreamController<FriendsServiceState>();
      addTearDown(states.close);
      when(
        () => mockFriendsService.stateStream,
      ).thenAnswer((_) => states.stream);

      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: testGroupId,
        friendsService: mockFriendsService,
      );
      await Future<void>.delayed(Duration.zero);
      expect(states.hasListener, isTrue);

      vm.dispose();

      expect(states.hasListener, isFalse);
    });
  });

  group('cold start before the groups have loaded (BUT-2189)', () {
    test('waits instead of saying the group is not found', () async {
      // Seeded like the real service's stateStream, which replays its
      // current state to every new listener.
      final states = BehaviorSubject<FriendsServiceState>.seeded(
        const FriendsStateLoading(),
      );
      addTearDown(states.close);
      var serviceLoading = true;
      FriendCategory? group;
      when(
        () => mockFriendsService.isLoading,
      ).thenAnswer((_) => serviceLoading);
      when(
        () => mockFriendsService.stateStream,
      ).thenAnswer((_) => states.stream);
      when(
        () => mockCategories.getCategoryById(testGroupId),
      ).thenAnswer((_) => group);

      final coldViewModel = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: testGroupId,
        friendsService: mockFriendsService,
      );
      addTearDown(coldViewModel.dispose);
      await Future<void>.delayed(Duration.zero);

      expect(coldViewModel.isLoading, isTrue);
      expect(coldViewModel.hasError, isFalse);

      serviceLoading = false;
      group = testGroup;
      states.add(FriendsStateData(friends: testFriends));
      await Future<void>.delayed(Duration.zero);

      expect(coldViewModel.hasError, isFalse);
      expect(coldViewModel.group, testGroup);
      expect(coldViewModel.availableFriends, isNotEmpty);
    });
  });

  group('UI State', () {
    test('should not be loading after init', () {
      expect(viewModel.isLoading, isFalse);
    });

    test('should not have error after successful init', () {
      expect(viewModel.hasError, isFalse);
      expect(viewModel.error, isNull);
    });

    test('should clear errors', () {
      viewModel.clearError();
      expect(viewModel.hasError, isFalse);
      expect(viewModel.invitationError, isNull);
    });

    test('should enable send when friends selected', () {
      expect(viewModel.canSendInvitations, isFalse);
      viewModel.toggleFriendSelection('friend-1');
      expect(viewModel.canSendInvitations, isTrue);
    });

    test('should show empty state when no friends', () async {
      when(() => mockManagement.getAllFriends()).thenReturn([]);
      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: testGroupId,
        friendsService: mockFriendsService,
      );
      await Future.delayed(Duration.zero);
      expect(vm.showEmptyState, isTrue);
      vm.dispose();
    });

    test('should provide available friends count', () {
      expect(viewModel.availableFriendsCount, equals(3));
    });

    test('should provide immutable lists', () {
      expect(
        () => viewModel.availableFriends.add(testFriends[0]),
        throwsUnsupportedError,
      );
      expect(() => viewModel.filteredFriends.clear(), throwsUnsupportedError);
    });
  });

  group('Invitation Status', () {
    test('should check existing invitations', () {
      expect(viewModel.hasExistingInvitation('friend-with-pending'), isTrue);
    });

    test('should get sent invitations for group', () {
      final invitations = viewModel.getSentInvitationsForGroup();
      expect(invitations.length, equals(1));
    });

    test('should provide immutable status map', () {
      expect(
        () => viewModel.invitationStatus['x'] = 'y',
        throwsUnsupportedError,
      );
    });
  });

  group('Edge Cases', () {
    test('should handle null group', () async {
      when(() => mockCategories.getCategoryById(any())).thenReturn(null);
      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: 'non-existent',
        friendsService: mockFriendsService,
      );
      await Future.delayed(Duration.zero);
      expect(vm.group, isNull);
      expect(vm.groupName, equals('Grupp'));
      expect(vm.hasError, isTrue);
      vm.dispose();
    });

    test('should handle empty friends list', () async {
      when(() => mockManagement.getAllFriends()).thenReturn([]);
      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: testGroupId,
        friendsService: mockFriendsService,
      );
      await Future.delayed(Duration.zero);
      expect(vm.availableFriends, isEmpty);
      expect(vm.availableFriendsCount, equals(0));
      vm.dispose();
    });

    test('should handle all friends being members', () async {
      final fullGroup = FriendCategory(
        id: testGroupId,
        ownerId: 'current-user',
        name: 'Full Group',
        description: 'Full',
        emoji: '👥',
        friendUserIds: testFriends.map((f) => f.uid).toList(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        sortOrder: 0,
        isDefault: false,
      );
      when(
        () => mockCategories.getCategoryById(testGroupId),
      ).thenReturn(fullGroup);

      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: testGroupId,
        friendsService: mockFriendsService,
      );
      await Future.delayed(Duration.zero);
      expect(vm.availableFriends, isEmpty);
      vm.dispose();
    });
  });

  group('Dispose', () {
    test('should dispose without errors', () async {
      final vm = AddMembersToGroupViewModel(
        userService: MockUserService(),
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        groupId: testGroupId,
        friendsService: mockFriendsService,
      );
      await Future.delayed(Duration.zero);
      expect(() => vm.dispose(), returnsNormally);
    });
  });

  // NOTE: a "clearError after dispose is a no-op" test was intentionally NOT
  // added here. BaseViewModel triple-guards disposal (clearError's own
  // `if (isDisposed) return`, the `if (!isDisposed)` notify guard, and the
  // subclass override), so such a test cannot fail without deleting all three
  // at once — it would assert the framework, not this VM. The `dispose()
  // returnsNormally` test above covers this VM's own teardown.
}

UserProfile _profile(String uid, String name, {String email = ''}) {
  return UserProfile(
    uid: uid,
    email: email,
    displayName: name,
    avatarUrl: null,
    isOnline: false,
    joinedAt: DateTime.now().subtract(const Duration(days: 30)),
    lastActiveAt: DateTime.now(),
  );
}
