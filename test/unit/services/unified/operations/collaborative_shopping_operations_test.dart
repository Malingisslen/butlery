// test/unit/services/unified/operations/collaborative_shopping_operations_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping_operations.dart';
import 'package:butlery/services/unified/operations/list_invitation_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_lifecycle_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_member_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_item_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_activity_operations.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:get_it/get_it.dart';
import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';

/// BUT-1665: mocktail fallback for the transactional mutator argument.
UnifiedShoppingList _identityMutator(UnifiedShoppingList live) => live;

final _breadOrigins = ShoppingItemOrigins.of(const [
  ShoppingItemOrigin(
    recipeId: 'recipe-toast',
    recipeName: 'Toast Skagen',
    meal: ShoppingOriginMeal.middag,
    amount: 1,
    unit: 'st',
  ),
]);

void main() {
  group('CollaborativeShoppingOperations', () {
    late MockUnifiedShoppingService mockParentService;
    late FakePermissionService mockPermissionService;
    late CollaborativeShoppingOperations operations;
    late UnifiedShoppingList testCollaborativeList;
    late UnifiedShoppingList testSharedList;
    late UnifiedShoppingList testPersonalList;
    late UnifiedShoppingItem testItem1;
    late UnifiedShoppingItem testItem2;

    /// BUT-1723: what the server-confirmed read-back reports for a freshly
    /// created copy. Null models "could not be confirmed" (offline).
    late int? confirmedItemCount;

    /// Counts the clear-on-entry hook. BUT-1726 review: every member operation
    /// has early `return false` branches that never reach the service, and the
    /// dialog reads `consumeMutationError()` on exactly those branches — so an
    /// unrelated earlier failure's sentence was shown as the cause. The clear
    /// has to happen HERE, at the entry point, not inside the service.
    late int beginMutationCalls;
    late List<(String, String, String)> inviteCalls;
    late List<String> inviteNotInvited;
    late bool inviteThrows;
    late List<String> openListSteps;

    setUpAll(() async {
      // Register fallback values for mocktail
      registerFallbackValue(SharedListPermission.view);
      registerFallbackValue(<String>[]);
      registerFallbackValue(<String, String>{});
      registerFallbackValue(<UnifiedShoppingItem>[]);
      // BUT-1665: item ops now hand a mutator to the transactional seam.
      const UnifiedShoppingList Function(UnifiedShoppingList) identityMutator =
          _identityMutator;
      registerFallbackValue(identityMutator);
      registerFallbackValue(
        UnifiedShoppingList(
          id: 'test',
          name: 'Test',
          ownerId: 'test',
          ownerDisplayName: 'Test',
          items: [],
          type: ListType.collaborative,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
    });

    setUp(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      // Bridge production ServiceLocator to GetIt so ServiceLocator.get<T>() works
      production.ServiceLocator.initialize(DIContainer());

      // Create mocks
      mockParentService = MockUnifiedShoppingService();
      mockPermissionService = FakePermissionService();

      // The operations get [mockPermissionService] injected. The locator holds
      // a different, signed-out one, so an operation that looked it up there
      // would be refused.
      if (GetIt.instance.isRegistered<PermissionService>()) {
        GetIt.instance.unregister<PermissionService>();
      }
      GetIt.instance.registerSingleton<PermissionService>(
        FakePermissionService(),
      );

      // Create test items
      testItem1 = UnifiedShoppingItem(
        id: 'item_1',
        name: 'Mjölk',
        amount: 2.0,
        unit: 'l',
        category: 'Mejeri',
        bought: false,
        addedByUserId: 'user_123',
        addedByDisplayName: 'Test User',
        addedAt: DateTime.now(),
      );

      testItem2 = UnifiedShoppingItem(
        id: 'item_2',
        name: 'Bröd',
        amount: 1.0,
        unit: 'st',
        category: 'Bageri',
        bought: true,
        addedByUserId: 'user_456',
        addedByDisplayName: 'Other User',
        addedAt: DateTime.now(),
      );

      // Create test lists
      testCollaborativeList = UnifiedShoppingList(
        id: 'collab_list_1',
        name: 'Familjehandling',
        description: 'Veckans mat',
        ownerId: 'user_123',
        ownerDisplayName: 'Test User',
        memberPermissions: {
          'user_123': SharedListPermission.admin,
          'user_456': SharedListPermission.edit,
          'user_789': SharedListPermission.view,
        },
        items: [testItem1],
        type: ListType.collaborative,
        allowGuestEditing: true,
        autoRemoveCompleted: false,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        lastActivityByUserId: 'user_123',
        lastActivityByDisplayName: 'Test User',
      );

      testSharedList = UnifiedShoppingList(
        id: 'shared_list_2',
        name: 'Shared List',
        description: 'Shared shopping',
        ownerId: 'user_456',
        ownerDisplayName: 'Other User',
        memberPermissions: {
          'user_456': SharedListPermission.admin,
          'user_123': SharedListPermission.view,
        },
        items: [testItem2],
        type: ListType.collaborative,
        allowGuestEditing: false,
        autoRemoveCompleted: false,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      testPersonalList = UnifiedShoppingList(
        id: 'personal_list_1',
        name: 'Min lista',
        ownerId: 'user_123',
        ownerDisplayName: 'Test User',
        items: [],
        type: ListType.personal,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Set up mock parent service state
      mockParentService.setShoppingState(
        collaborativeLists: [testCollaborativeList, testSharedList],
        personalLists: [testPersonalList],
        currentUserId: 'user_123',
        currentUserDisplayName: 'Test User',
      );

      // Set up permission service using configuration
      // The mock now has concrete implementations that use this configuration
      mockPermissionService.setPermissionState(
        isAuthenticated: true,
        currentUserId: 'user_123',
        defaultHasPermission:
            false, // Default to false for more controlled testing
        permissions: {
          'collab_list_1': {
            ResourcePermission.owner: true,
            ResourcePermission.admin: true,
            ResourcePermission.write: true,
            ResourcePermission.editor: true,
            ResourcePermission.read: true,
            ResourcePermission.viewer: true,
          },
          'shared_list_2': {
            ResourcePermission.owner: false,
            ResourcePermission.admin: false,
            ResourcePermission.write: false,
            ResourcePermission.editor: false,
            ResourcePermission.read: true,
            ResourcePermission.viewer: true,
          },
          'personal_list_1': {
            ResourcePermission.owner: true,
            ResourcePermission.admin: true,
            ResourcePermission.write: true,
            ResourcePermission.editor: true,
            ResourcePermission.read: true,
            ResourcePermission.viewer: true,
          },
        },
      );

      // No need to stub these methods anymore - they have concrete implementations
      // that use the configuration above

      // Default stub behaviors for parent service methods
      when(
        () => mockParentService.createCollaborativeList(
          name: any(named: 'name'),
          description: any(named: 'description'),
          items: any(named: 'items'),
          categoryIds: any(named: 'categoryIds'),
          allowGuestEditing: any(named: 'allowGuestEditing'),
          autoRemoveCompleted: any(named: 'autoRemoveCompleted'),
        ),
      ).thenAnswer((_) async => 'new_list_id');

      when(
        () => mockParentService.createPersonalList(
          any(),
          items: any(named: 'items'),
        ),
      ).thenAnswer((_) async => 'new_personal_list_id');

      when(
        () => mockParentService.updateList(any()),
      ).thenAnswer((_) async => true);
      // BUT-1726: membership no longer rides on updateList. It has its own
      // seam that also carries the BASE the change was computed from, so the
      // repository can refuse a change computed against a list the server has
      // already moved past instead of silently writing nothing.
      when(
        () => mockParentService.updateSharedListMembership(any(), any()),
      ).thenAnswer((_) async => true);
      // BUT-1718: a DEPARTURE has its own seam, because the guards behind
      // `updateSharedListMembership` refuse exactly that write for every member
      // who is not the owner. A leave that reached the stub above would be
      // green here and denied by the server in the app.
      when(
        () => mockParentService.leaveSharedList(any(), any()),
      ).thenAnswer((_) async => true);
      when(
        () => mockParentService.deleteList(any()),
      ).thenAnswer((_) async => true);
      // BUT-1665: the transactional seam applies the mutator to whatever the
      // server currently holds. Default stub applies it to the cached list.
      when(() => mockParentService.mutateSharedList(any(), any())).thenAnswer((
        invocation,
      ) async {
        final listId = invocation.positionalArguments[0] as String;
        final mutate =
            invocation.positionalArguments[1]
                as UnifiedShoppingList Function(UnifiedShoppingList);
        final live = mockParentService.collaborativeLists.firstWhere(
          (l) => l.id == listId,
        );
        mutate(live);
        return true;
      });

      // Build operations with typed deps (no _parent back-reference)
      // BUT-1723: a conversion deletes the source only once the copy reads
      // back from the SERVER. Default to a count no copy can fall short of, so
      // the pre-existing happy-path tests still exercise the delete; the tests
      // that care set it explicitly.
      confirmedItemCount = 99;
      beginMutationCalls = 0;
      inviteCalls = [];
      inviteNotInvited = const [];
      inviteThrows = false;
      openListSteps = [];
      final lifecycleOps = ListLifecycleOperations(
        getCollaborativeLists: () => mockParentService.collaborativeLists,
        getPersonalLists: () => mockParentService.personalLists,
        createCollaborativeList: mockParentService.createCollaborativeList,
        deleteList: (id) {
          openListSteps.add('delete $id');
          return mockParentService.deleteList(id);
        },
        moveOpenList: (from, to) async {
          openListSteps.add('move $from to $to');
        },
        createPersonalList: mockParentService.createPersonalList,
        confirmPersistedItemCount: (_) async => confirmedItemCount,
        permissionService: mockPermissionService,
        inviteMembers: (listId, userIds, permission) async {
          inviteCalls.add((listId, userIds.join(','), permission));
          if (inviteThrows) throw Exception('callable unreachable');
          return ListInviteSummary(notInvited: inviteNotInvited);
        },
      );

      final memberOps = ListMemberOperations(
        getCurrentUserId: () => mockParentService.currentUserId,
        permissionService: mockPermissionService,
        updateMembership: mockParentService.updateSharedListMembership,
        leaveMembership: mockParentService.leaveSharedList,
        beginMutation: () => beginMutationCalls++,
        lifecycleOps: lifecycleOps,
      );

      final itemOps = ListItemOperations(
        getCurrentUserId: () => mockParentService.currentUserId,
        getCurrentUserDisplayName: () =>
            mockParentService.currentUserDisplayName,
        permissionService: mockPermissionService,
        mutateSharedList: mockParentService.mutateSharedList,
        lifecycleOps: lifecycleOps,
      );

      final activityOps = ListActivityOperations(
        lifecycleOps,
        mockPermissionService,
      );

      // Create operations under test
      operations = CollaborativeShoppingOperations(
        lifecycleOps: lifecycleOps,
        memberOps: memberOps,
        itemOps: itemOps,
        activityOps: activityOps,
      );
    });

    tearDown(() async {
      if (GetIt.instance.isRegistered<PermissionService>()) {
        GetIt.instance.unregister<PermissionService>();
      }
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('List Management', () {
      test('creates the list with only the owner seated, then invites the '
          'chosen friends', () async {
        final created = await operations.createListAndInvite(
          name: 'Ny lista',
          description: 'Test beskrivning',
          memberIds: ['user_456', 'user_789'],
          allowGuestEditing: true,
        );

        expect(created.listId, equals('new_list_id'));
        expect(created.notInvited, isEmpty);
        // The create call carries no member ids at all, so no path through it
        // can seat anyone but the creator.
        verify(
          () => mockParentService.createCollaborativeList(
            name: 'Ny lista',
            description: 'Test beskrivning',
            items: null,
            categoryIds: null,
            allowGuestEditing: true,
            autoRemoveCompleted: false,
          ),
        ).called(1);
        expect(inviteCalls, [
          ('new_list_id', 'user_456,user_789', 'edit'),
        ]);
        verifyNever(
          () => mockParentService.updateSharedListMembership(any(), any()),
        );
      });

      test('invites as view when guests may not edit', () async {
        await operations.createListAndInvite(
          name: 'Ny lista',
          memberIds: ['user_456'],
          allowGuestEditing: false,
        );

        expect(inviteCalls.single.$3, 'view');
      });

      test('a failed create sends no invitations', () async {
        when(
          () => mockParentService.createCollaborativeList(
            name: any(named: 'name'),
            description: any(named: 'description'),
            items: any(named: 'items'),
            categoryIds: any(named: 'categoryIds'),
            allowGuestEditing: any(named: 'allowGuestEditing'),
            autoRemoveCompleted: any(named: 'autoRemoveCompleted'),
          ),
        ).thenAnswer((_) async => null);

        final created = await operations.createListAndInvite(
          name: 'Ny lista',
          memberIds: ['user_456'],
        );

        expect(created.listId, isNull);
        expect(inviteCalls, isEmpty);
      });

      test('keeps the new list and names who was not invited', () async {
        inviteNotInvited = ['user_789'];

        final created = await operations.createListAndInvite(
          name: 'Ny lista',
          memberIds: ['user_456', 'user_789'],
        );

        expect(created.listId, equals('new_list_id'));
        expect(created.notInvited, ['user_789']);
      });

      test('keeps the new list when the invite call throws', () async {
        inviteThrows = true;

        final created = await operations.createListAndInvite(
          name: 'Ny lista',
          memberIds: ['user_456', 'user_789'],
        );

        expect(created.listId, equals('new_list_id'));
        expect(created.notInvited, ['user_456', 'user_789']);
      });

      test('should get all collaborative lists', () {
        // Act
        final lists = operations.getAllLists();

        // Assert
        expect(lists, hasLength(2));
        expect(lists[0].name, equals('Familjehandling'));
        expect(lists[1].name, equals('Shared List'));
      });

      test('should get list by ID', () {
        // Act
        final list = operations.getListById('collab_list_1');

        // Assert
        expect(list, isNotNull);
        expect(list!.name, equals('Familjehandling'));
      });

      test('should return null for non-existent list', () {
        // Act
        final list = operations.getListById('non_existent');

        // Assert
        expect(list, isNull);
      });

      test('should get owned lists', () {
        // Act
        final lists = operations.getOwnedLists();

        // Assert
        expect(lists, hasLength(1));
        expect(lists[0].id, equals('collab_list_1'));
      });

      test('should get lists shared with current user', () {
        // Act
        final lists = operations.getSharedWithMe();

        // Assert
        expect(lists, hasLength(1));
        expect(lists[0].id, equals('shared_list_2'));
      });

      test('should convert personal list to collaborative', () async {
        // Act
        final collaborativeId = await operations.convertPersonalToCollaborative(
          personalListId: 'personal_list_1',
          memberIds: ['user_456'],
          description: 'Now collaborative',
        );

        // Assert
        expect(collaborativeId.newListId, equals('new_list_id'));
        expect(collaborativeId.originalKept, isFalse);
        verify(
          () => mockParentService.createCollaborativeList(
            name: 'Min lista',
            description: 'Now collaborative',
            items: [],
            categoryIds: null,
            allowGuestEditing: true,
            autoRemoveCompleted: false,
          ),
        ).called(1);
        verify(() => mockParentService.deleteList('personal_list_1')).called(1);
        // BUT-2643: the new list is opened before the old one goes.
        expect(openListSteps, [
          'move personal_list_1 to new_list_id',
          'delete personal_list_1',
        ]);
        expect(inviteCalls, [
          ('new_list_id', 'user_456', 'edit'),
        ]);
      });

      test('the rows of the shared list name no week (BUT-2548)', () async {
        mockParentService.setShoppingState(
          personalLists: [
            testPersonalList.copyWith(
              items: [
                UnifiedShoppingItem(
                  name: 'lök',
                  amount: 6,
                  origins: ShoppingItemOrigins.of(const []).withWeeks(
                    week: '2026-W53',
                    lastWeek: '2027-W01',
                    sent: ShoppingWeeks.of('2026-W53', '2027-W01'),
                  ),
                ),
                UnifiedShoppingItem(name: 'ljus', amount: 1),
              ],
            ),
          ],
        );

        await operations.convertPersonalToCollaborative(
          personalListId: 'personal_list_1',
          memberIds: ['user_456'],
        );

        final items =
            verify(
                  () => mockParentService.createCollaborativeList(
                    name: any(named: 'name'),
                    description: any(named: 'description'),
                    items: captureAny(named: 'items'),
                    categoryIds: any(named: 'categoryIds'),
                    allowGuestEditing: any(named: 'allowGuestEditing'),
                    autoRemoveCompleted: any(named: 'autoRemoveCompleted'),
                  ),
                ).captured.single
                as List<UnifiedShoppingItem>;
        expect([for (final i in items) i.name], ['lök', 'ljus']);
        expect(items.first.origins, ShoppingItemOrigins.of(const []));
        expect(items.last.origins, isNull);
      });

      test('a failed invitation keeps the converted list and names who was '
          'not invited', () async {
        inviteNotInvited = ['user_456'];

        final outcome = await operations.convertPersonalToCollaborative(
          personalListId: 'personal_list_1',
          memberIds: ['user_456', 'user_789'],
        );

        expect(outcome.newListId, equals('new_list_id'));
        expect(outcome.notInvited, ['user_456']);
        expect(outcome.originalKept, isFalse);
        verify(() => mockParentService.deleteList('personal_list_1')).called(1);
      });

      test('an unreachable invite call still converts the list', () async {
        inviteThrows = true;

        final outcome = await operations.convertPersonalToCollaborative(
          personalListId: 'personal_list_1',
          memberIds: ['user_456'],
        );

        expect(outcome.newListId, equals('new_list_id'));
        expect(outcome.notInvited, ['user_456']);
        verify(() => mockParentService.deleteList('personal_list_1')).called(1);
      });

      test('should convert collaborative list to personal', () async {
        // Act
        final personalId = await operations.convertCollaborativeToPersonal(
          'collab_list_1',
        );

        // Assert
        expect(personalId.newListId, equals('new_personal_list_id'));
        expect(personalId.originalKept, isFalse);
        expect(openListSteps, [
          'move collab_list_1 to new_personal_list_id',
          'delete collab_list_1',
        ]);
        verify(
          () => mockParentService.createPersonalList(
            'Familjehandling',
            items: [testItem1],
          ),
        ).called(1);
        verify(() => mockParentService.deleteList('collab_list_1')).called(1);
      });

      // BUT-1723: the delete is irreversible and the create call returning an
      // id proves nothing — Firestore answers from the local cache while
      // offline, and the personal copy used to persist zero items even when it
      // succeeded. Unconfirmed must mean "keep both lists".
      test('keeps the shared list when the copy cannot be confirmed', () async {
        confirmedItemCount = null;

        final personalId = await operations.convertCollaborativeToPersonal(
          'collab_list_1',
        );

        expect(personalId.newListId, equals('new_personal_list_id'));
        // The caller-visible signal: the copy exists, the ORIGINAL is still
        // there. Without this the UI reports a clean "converted" while every
        // collaborator still has access.
        expect(personalId.originalKept, isTrue);
        verifyNever(() => mockParentService.deleteList('collab_list_1'));
        // The original is still there, so it stays the open one.
        expect(openListSteps, isEmpty);
      });

      test('keeps the shared list when the copy landed short', () async {
        // The source has one item; a copy the server says is empty is exactly
        // the data-loss shape this gate exists to catch.
        confirmedItemCount = 0;

        final personalId = await operations.convertCollaborativeToPersonal(
          'collab_list_1',
        );

        expect(personalId.originalKept, isTrue);
        verifyNever(() => mockParentService.deleteList('collab_list_1'));
      });

      // The gate's exact flip point. Every other fixture here is 0, null or a
      // generous 99 against a ONE-item source, so none of them can tell
      // `persisted >= expected` from `persisted > expected` — and tightening it
      // by one character would strand every correctly-copied list as a
      // permanent duplicate the user has to clean up by hand.
      test('deletes the source when the copy matches EXACTLY', () async {
        confirmedItemCount = 1; // collab_list_1 holds exactly one item

        final personalId = await operations.convertCollaborativeToPersonal(
          'collab_list_1',
        );

        expect(personalId.newListId, equals('new_personal_list_id'));
        expect(personalId.originalKept, isFalse);
        verify(() => mockParentService.deleteList('collab_list_1')).called(1);
      });

      // The personal copy lands in `users/{me}/unified_shopping_lists` — a tree
      // no OTHER user's account-deletion cascade can query. A collaborator's
      // uid or display name copied in there would survive their own erasure
      // indefinitely, so the conversion keeps what happened and drops who did
      // it. The owner's own attribution is their own data and stays.
      test('strips other members identities from the personal copy', () async {
        final foreignItem = UnifiedShoppingItem(
          id: 'item_foreign',
          name: 'Bröd',
          amount: 1.0,
          unit: 'st',
          category: 'Bageri',
          bought: true,
          addedByUserId: 'user_456',
          addedByDisplayName: 'Anna Andersson',
          addedAt: DateTime(2026, 7, 1),
          purchasedByUserId: 'user_456',
          purchasedByDisplayName: 'Anna Andersson',
          purchasedAt: DateTime(2026, 7, 2),
          lastModifiedByUserId: 'user_456',
          lastModifiedByDisplayName: 'Anna Andersson',
          lastModifiedAt: DateTime(2026, 7, 2),
          assignedToUserId: 'user_789',
          assignedToDisplayName: 'Erik Eriksson',
          assignedAt: DateTime(2026, 7, 3),
          ingredientId: 'bread',
          origins: _breadOrigins,
          pantryMark: ShoppingRowPantryMark.checkDate,
        );
        mockParentService.setShoppingState(
          collaborativeLists: [
            testCollaborativeList.copyWith(items: [testItem1, foreignItem]),
            testSharedList,
          ],
          personalLists: [testPersonalList],
          currentUserId: 'user_123',
          currentUserDisplayName: 'Test User',
        );

        await operations.convertCollaborativeToPersonal('collab_list_1');

        final copied =
            verify(
                  () => mockParentService.createPersonalList(
                    any(),
                    items: captureAny(named: 'items'),
                  ),
                ).captured.single
                as List<UnifiedShoppingItem>;

        final theirs = copied.firstWhere((i) => i.id == 'item_foreign');
        expect(theirs.addedByUserId, isNull);
        expect(theirs.addedByDisplayName, isNull);
        expect(theirs.purchasedByUserId, isNull);
        expect(theirs.purchasedByDisplayName, isNull);
        expect(theirs.lastModifiedByUserId, isNull);
        expect(theirs.lastModifiedByDisplayName, isNull);
        expect(theirs.assignedToUserId, isNull);
        expect(theirs.assignedToDisplayName, isNull);
        expect(
          theirs.isCollaborative,
          isFalse,
          reason: 'a row in a personal list must not read as collaborative',
        );
        // The purchase is a fact about the list, not about a person.
        expect(theirs.name, equals('Bröd'));
        expect(theirs.bought, isTrue);
        expect(theirs.purchasedAt, equals(DateTime(2026, 7, 2)));
        // A registry id names a product, not a person.
        expect(theirs.ingredientId, 'bread');
        // BUT-2485: neither do the row's dishes or the pantry's mark.
        expect(theirs.origins, _breadOrigins);
        expect(theirs.pantryMark, ShoppingRowPantryMark.checkDate);

        final mine = copied.firstWhere((i) => i.id == 'item_1');
        expect(mine.addedByUserId, equals('user_123'));
        expect(mine.addedByDisplayName, equals('Test User'));
      });

      test(
        'keeps the personal list when the copy cannot be confirmed',
        () async {
          confirmedItemCount = null;

          final collaborativeId = await operations
              .convertPersonalToCollaborative(
                personalListId: 'personal_list_1',
                memberIds: ['user_456'],
              );

          expect(collaborativeId.newListId, equals('new_list_id'));
          expect(collaborativeId.originalKept, isTrue);
          expect(openListSteps, isEmpty);
          verifyNever(() => mockParentService.deleteList('personal_list_1'));
        },
      );
    });

    group('Member Management', () {
      /// BUT-1726 review: the dialog reads `consumeMutationError()` after every
      /// member operation, but the clear used to live inside the service —
      /// BELOW the early `return false` branches here, which never reach it.
      /// A parked sentence from an unrelated earlier failure ("du saknar
      /// behörighet att redigera denna delade inköpslista", from a failed row
      /// edit) was then shown as the reason a member could not be added. The
      /// early-return path is precisely the one that must clear, so pin it
      /// there rather than on the happy path.
      test(
        'an early refusal still clears any parked failure reason',
        () async {
          // Removing yourself here is refused (use leaveList) — false without touching the
          // service.
          final result = await operations.removeMember(
            listId: 'collab_list_1',
            userId: 'user_123',
          );

          expect(result, isFalse);
          verifyNever(
            () => mockParentService.updateSharedListMembership(any(), any()),
          );
          expect(
            beginMutationCalls,
            1,
            reason:
                'the clear must run on the branch that never reaches the '
                'service, or the dialog reports a stale, unrelated cause',
          );
        },
      );

      test('should remove member from list', () async {
        // Act
        final result = await operations.removeMember(
          listId: 'collab_list_1',
          userId: 'user_456',
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.updateSharedListMembership(any(), any()),
        ).called(1);
      });

      test('should update member permission', () async {
        // Act
        final result = await operations.updateMemberPermission(
          listId: 'collab_list_1',
          userId: 'user_456',
          permission: SharedListPermission.admin,
          viewedBase: testCollaborativeList,
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.updateSharedListMembership(any(), any()),
        ).called(1);
      });

      // BUT-1726 regression. The access-control guard shipped as an OPT-IN
      // argument on the whole-list update, and nothing opted in: every add,
      // remove and permission change wrote only `updatedAt` while these
      // operations returned true and the dialog reported success. A removed
      // member kept read+edit rights on the server.
      //
      // These tests are at the PRODUCTION call shape — no test-only argument —
      // and assert on the payload the seam is handed, not merely that it was
      // called, so widening the strip again cannot leave them green.
      group('BUT-1726 the membership write states its intent', () {
        late List<List<UnifiedShoppingList>> membershipCalls;

        setUp(() {
          membershipCalls = [];
          when(
            () => mockParentService.updateSharedListMembership(any(), any()),
          ).thenAnswer((invocation) async {
            membershipCalls.add([
              invocation.positionalArguments[0] as UnifiedShoppingList,
              invocation.positionalArguments[1] as UnifiedShoppingList,
            ]);
            return true;
          });
        });

        test('removing a member actually drops the key it is asked to '
            'drop', () async {
          await operations.removeMember(
            listId: 'collab_list_1',
            userId: 'user_456',
          );

          final [updated, base] = membershipCalls.single;
          expect(
            updated.memberPermissions.keys,
            isNot(contains('user_456')),
            reason: 'the entity handed down must express the removal',
          );
          expect(
            base.memberPermissions.keys,
            contains('user_456'),
            reason:
                'the base is the copy the change was computed FROM, so the '
                'repository can tell staleness from intent',
          );
          expect(base.id, updated.id);
        });

        test('a permission change carries the new value', () async {
          await operations.updateMemberPermission(
            listId: 'collab_list_1',
            userId: 'user_456',
            permission: SharedListPermission.admin,
            viewedBase: testCollaborativeList,
          );

          final [updated, base] = membershipCalls.single;
          expect(
            updated.memberPermissions['user_456'],
            SharedListPermission.admin,
          );
          expect(
            base.memberPermissions['user_456'],
            SharedListPermission.edit,
          );
        });

        test('a refused write is reported as failure, not success', () async {
          // The write's own verdict has to reach the dialog. Returning true
          // over a refused write is what let an owner believe a member had
          // been removed while the server still had them.
          when(
            () => mockParentService.updateSharedListMembership(any(), any()),
          ).thenAnswer((_) async => false);

          expect(
            await operations.removeMember(
              listId: 'collab_list_1',
              userId: 'user_456',
            ),
            isFalse,
          );
          expect(
            await operations.updateMemberPermission(
              listId: 'collab_list_1',
              userId: 'user_456',
              permission: SharedListPermission.admin,
              viewedBase: testCollaborativeList,
            ),
            isFalse,
          );
        });

        test('membership never goes through the content-edit path', () async {
          // updateList declares no access-control base, so anything it carries
          // in memberPermissions is dropped before the write. A membership
          // operation routed there is a silent no-op by construction.
          await operations.removeMember(
            listId: 'collab_list_1',
            userId: 'user_456',
          );
          verifyNever(() => mockParentService.updateList(any()));
        });
      });

      // BUT-1777, the BUT-1726 remainder. The drift refusal lives in the
      // repository and compares the DECLARED base against the stored copy — but
      // this operation declared the freshly-read live copy, so both sides of
      // that comparison were the same read and it could never fire. A dropdown
      // in a dialog opened minutes ago was replayed against membership the user
      // had never seen.
      group('BUT-1777 a permission change is judged against the viewed copy', () {
        late List<List<UnifiedShoppingList>> membershipCalls;

        setUp(() {
          membershipCalls = [];
          when(
            () => mockParentService.updateSharedListMembership(any(), any()),
          ).thenAnswer((invocation) async {
            membershipCalls.add([
              invocation.positionalArguments[0] as UnifiedShoppingList,
              invocation.positionalArguments[1] as UnifiedShoppingList,
            ]);
            return true;
          });
        });

        test(
          'the declared base is the caller\'s copy, not the live one',
          () async {
            // What the dialog rendered: a membership that still has a member the
            // live stream copy has since lost track of.
            final viewed = testCollaborativeList.copyWith(
              memberPermissions: {
                ...testCollaborativeList.memberPermissions,
                'user_999': SharedListPermission.view,
              },
            );

            await operations.updateMemberPermission(
              listId: 'collab_list_1',
              userId: 'user_456',
              permission: SharedListPermission.admin,
              viewedBase: viewed,
            );

            final [updated, base] = membershipCalls.single;
            expect(
              base.memberPermissions.keys,
              contains('user_999'),
              reason:
                  'the base has to be the copy the user reasoned from, or the '
                  'repository compares the live read against itself and every '
                  'drift check passes vacuously',
            );
            expect(
              updated.memberPermissions.keys,
              isNot(contains('user_999')),
              reason:
                  'the payload is still computed from the live copy, so a stale '
                  'view cannot resurrect content the server dropped',
            );
            expect(
              updated.memberPermissions['user_456'],
              SharedListPermission.admin,
            );
          },
        );

        test('a member the stored copy no longer has is refused', () async {
          // The owner removed user_456 on another device while this dialog sat
          // open. `{...members, userId: permission}` against the live copy would
          // not CHANGE a permission — it would re-grant access to somebody who
          // was removed.
          mockParentService.setShoppingState(
            collaborativeLists: [
              testCollaborativeList.copyWith(
                memberPermissions: {
                  'user_123': SharedListPermission.admin,
                  'user_789': SharedListPermission.view,
                },
              ),
              testSharedList,
            ],
            personalLists: [testPersonalList],
            currentUserId: 'user_123',
            currentUserDisplayName: 'Test User',
          );

          final result = await operations.updateMemberPermission(
            listId: 'collab_list_1',
            userId: 'user_456',
            permission: SharedListPermission.admin,
            viewedBase: testCollaborativeList,
          );

          expect(result, isFalse);
          expect(
            membershipCalls,
            isEmpty,
            reason: 'nothing may be written for a member who is not there',
          );
        });

        test('the same call still writes while the member IS there', () async {
          // Fail-closed control for the test above: identical arguments, only
          // the stored membership differs, so the refusal cannot be coming from
          // the permission stubs or the base plumbing.
          final result = await operations.updateMemberPermission(
            listId: 'collab_list_1',
            userId: 'user_456',
            permission: SharedListPermission.admin,
            viewedBase: testCollaborativeList,
          );

          expect(result, isTrue);
          expect(membershipCalls, hasLength(1));
        });
      });

      test('should get list members', () {
        // Act
        final members = operations.getListMembers('collab_list_1');

        // Assert
        expect(members, hasLength(3));
        expect(members['user_123'], equals(SharedListPermission.admin));
        expect(members['user_456'], equals(SharedListPermission.edit));
        expect(members['user_789'], equals(SharedListPermission.view));
      });

      test('should allow non-owner to leave list', () async {
        // Arrange
        mockParentService.setShoppingState(
          collaborativeLists: [testCollaborativeList, testSharedList],
          personalLists: [testPersonalList],
          currentUserId: 'user_456',
          currentUserDisplayName: 'Other User',
        );
        mockPermissionService.setPermissionState(
          isAuthenticated: true,
          currentUserId: 'user_456',
          permissions: {
            'collab_list_1': {
              ResourcePermission.owner: false, // user_456 is not owner
              ResourcePermission.admin: false, // and not admin
              ResourcePermission.write: true, // but can edit
              ResourcePermission.editor: true,
              ResourcePermission.read: true,
              ResourcePermission.viewer: true,
            },
          },
        );

        // Act
        final result = await operations.leaveList('collab_list_1');

        // Assert
        expect(result, isTrue);
        // BUT-1718: the SEAM is the assertion, not just the bool. Both of these
        // tests were green for months while leaving was impossible in
        // production — they proved `leaveList` called something, and the
        // something it called was the write path the rules refuse to every
        // non-owner. Naming the seam is what makes them able to fail.
        final [updated, base] = verify(
          () => mockParentService.leaveSharedList(captureAny(), captureAny()),
        ).captured;
        verifyNever(
          () => mockParentService.updateSharedListMembership(any(), any()),
        );
        expect(
          (updated as UnifiedShoppingList).memberPermissions.containsKey(
            'user_456',
          ),
          isFalse,
          reason: 'the write must remove the caller',
        );
        expect(
          (base as UnifiedShoppingList).memberPermissions.keys,
          containsAll(['user_123', 'user_456', 'user_789']),
          reason: 'the base is the roster as it stood before the departure',
        );
        expect(
          updated.memberPermissions.keys,
          containsAll(['user_123', 'user_789']),
          reason: 'and nobody else may be removed on the way out',
        );
      });

      test('a VIEW-ONLY member can leave', () async {
        // The population the client guards refused hardest: `requireEditRights`
        // turns a view-only member away before any membership logic runs, so
        // without its own case the seam could be gated on edit rights and every
        // other test here would stay green.
        mockParentService.setShoppingState(
          collaborativeLists: [testCollaborativeList, testSharedList],
          personalLists: [testPersonalList],
          currentUserId: 'user_789',
          currentUserDisplayName: 'Viewer User',
        );
        mockPermissionService.setPermissionState(
          isAuthenticated: true,
          currentUserId: 'user_789',
          permissions: {
            'collab_list_1': {
              ResourcePermission.owner: false,
              ResourcePermission.admin: false,
              ResourcePermission.write: false,
              ResourcePermission.editor: false,
              ResourcePermission.read: true,
              ResourcePermission.viewer: true,
            },
          },
        );

        final result = await operations.leaveList('collab_list_1');

        expect(result, isTrue);
        // `_beginMutation()` clears a failure reason parked by some earlier,
        // unrelated operation. `leaveList` has early `return false` branches
        // that never reach the service, and the dialog reads
        // `consumeMutationError()` on exactly those — so without the clear the
        // user sees a stale sentence as the cause of a failed departure.
        expect(beginMutationCalls, 1);
        final [updated, _] = verify(
          () => mockParentService.leaveSharedList(captureAny(), captureAny()),
        ).captured;
        expect(
          (updated as UnifiedShoppingList).memberPermissions.containsKey(
            'user_789',
          ),
          isFalse,
        );
      });

      test('a refused write reports false', () async {
        mockParentService.setShoppingState(
          collaborativeLists: [testCollaborativeList, testSharedList],
          personalLists: [testPersonalList],
          currentUserId: 'user_456',
          currentUserDisplayName: 'Other User',
        );
        mockPermissionService.setPermissionState(
          isAuthenticated: true,
          currentUserId: 'user_456',
          permissions: {
            'collab_list_1': {
              ResourcePermission.owner: false,
              ResourcePermission.admin: false,
              ResourcePermission.write: true,
              ResourcePermission.editor: true,
              ResourcePermission.read: true,
              ResourcePermission.viewer: true,
            },
          },
        );
        when(
          () => mockParentService.leaveSharedList(any(), any()),
        ).thenAnswer((_) async => false);

        final result = await operations.leaveList('collab_list_1');

        // The service parks a Swedish reason on the failing path; what this
        // level owes its caller is an honest bool, never a `true` over a write
        // the server refused.
        expect(result, isFalse);
      });

      test(
        'leaving a list you are no longer on succeeds without a write',
        () async {
          // Another device, or the owner, got there first. A write would be
          // denied and surface as "du saknar behörighet" — an invented cause for
          // an outcome the user already has.
          mockParentService.setShoppingState(
            collaborativeLists: [
              testCollaborativeList.copyWith(
                memberPermissions: const {
                  'user_123': SharedListPermission.admin,
                  'user_789': SharedListPermission.view,
                },
              ),
              testSharedList,
            ],
            personalLists: [testPersonalList],
            currentUserId: 'user_456',
            currentUserDisplayName: 'Other User',
          );
          mockPermissionService.setPermissionState(
            isAuthenticated: true,
            currentUserId: 'user_456',
            permissions: {
              'collab_list_1': {
                ResourcePermission.owner: false,
                ResourcePermission.admin: false,
                ResourcePermission.write: true,
                ResourcePermission.editor: true,
                ResourcePermission.read: true,
                ResourcePermission.viewer: true,
              },
            },
          );

          final result = await operations.leaveList('collab_list_1');

          expect(result, isTrue);
          verifyNever(() => mockParentService.leaveSharedList(any(), any()));
        },
      );

      test('removeMember refuses the caller their own uid', () async {
        // BUT-1718 deleted the `isRemovingSelf` bypass that used to sit here:
        // it let a member past the manage-members check and into a write.
        // Self-removal is `leaveList`.
        //
        // The actor is a non-owner ADMIN, and that is the whole fixture: an
        // ordinary member is refused by `canManageMembers` one line below, so
        // the case would pass with the refusal deleted and prove nothing. Only
        // somebody who WOULD clear that check can tell the two apart —
        // mutation-probed, and it reddens.
        mockParentService.setShoppingState(
          collaborativeLists: [testCollaborativeList, testSharedList],
          personalLists: [testPersonalList],
          currentUserId: 'user_456',
          currentUserDisplayName: 'Other User',
        );
        mockPermissionService.setPermissionState(
          isAuthenticated: true,
          currentUserId: 'user_456',
          permissions: {
            'collab_list_1': {
              ResourcePermission.owner: false,
              ResourcePermission.admin: true,
              ResourcePermission.write: true,
              ResourcePermission.editor: true,
              ResourcePermission.read: true,
              ResourcePermission.viewer: true,
            },
          },
        );

        final result = await operations.removeMember(
          listId: 'collab_list_1',
          userId: 'user_456',
        );

        expect(result, isFalse);
        verifyNever(
          () => mockParentService.updateSharedListMembership(any(), any()),
        );
        verifyNever(() => mockParentService.leaveSharedList(any(), any()));
      });

      // BUT-2013: the actor is a non-owner ADMIN, who clears
      // `canManageMembers`, so only the owner-target refusal can stop these.
      void seatAdminCaller() {
        mockParentService.setShoppingState(
          collaborativeLists: [testCollaborativeList, testSharedList],
          personalLists: [testPersonalList],
          currentUserId: 'user_456',
          currentUserDisplayName: 'Other User',
        );
        mockPermissionService.setPermissionState(
          isAuthenticated: true,
          currentUserId: 'user_456',
          permissions: {
            'collab_list_1': {
              ResourcePermission.owner: false,
              ResourcePermission.admin: true,
              ResourcePermission.write: true,
              ResourcePermission.editor: true,
              ResourcePermission.read: true,
              ResourcePermission.viewer: true,
            },
          },
        );
      }

      test('an admin cannot remove the owner', () async {
        seatAdminCaller();

        final result = await operations.removeMember(
          listId: 'collab_list_1',
          userId: 'user_123',
        );

        expect(result, isFalse);
        verifyNever(
          () => mockParentService.updateSharedListMembership(any(), any()),
        );
      });

      test('an admin cannot change the owner\'s permission', () async {
        seatAdminCaller();

        final result = await operations.updateMemberPermission(
          listId: 'collab_list_1',
          userId: 'user_123',
          permission: SharedListPermission.view,
          viewedBase: testCollaborativeList,
        );

        expect(result, isFalse);
        verifyNever(
          () => mockParentService.updateSharedListMembership(any(), any()),
        );
      });

      test('an admin can remove a member who is not the owner', () async {
        seatAdminCaller();

        final result = await operations.removeMember(
          listId: 'collab_list_1',
          userId: 'user_789',
        );

        expect(result, isTrue);
        verify(
          () => mockParentService.updateSharedListMembership(any(), any()),
        ).called(1);
      });

      test('should not allow owner to leave list', () async {
        // Act
        final result = await operations.leaveList('collab_list_1');

        // Assert
        expect(result, isFalse);
        // The clear must happen at the ENTRY POINT, above this early return —
        // the defect it replaced had it inside the service, below every
        // `return false`, so a refusal showed whatever sentence an earlier
        // unrelated failure had parked. The success-path assertion kills
        // deleting the call; only a refusal kills MOVING it down.
        expect(beginMutationCalls, 1);
        verifyNever(
          () => mockParentService.leaveSharedList(any(), any()),
        );
        verifyNever(
          () => mockParentService.updateSharedListMembership(any(), any()),
        );
      });
    });

    group('Item Management', () {
      test('should add item to collaborative list', () async {
        // Arrange
        final originalList = testCollaborativeList;
        UnifiedShoppingList? mutated;
        when(() => mockParentService.mutateSharedList(any(), any())).thenAnswer(
          (invocation) async {
            final mutate =
                invocation.positionalArguments[1]
                    as UnifiedShoppingList Function(UnifiedShoppingList);
            mutated = mutate(originalList);
            return true;
          },
        );

        // Act
        final result = await operations.addItem(
          listId: 'collab_list_1',
          name: 'Ost',
          amount: 500,
          unit: 'g',
          category: 'Mejeri',
          note: 'Gärna lagrad',
          estimatedPrice: 89.90,
        );

        // Assert
        expect(result, isTrue);
        expect(
          mutated!.items.length,
          greaterThan(originalList.items.length),
        );
        verify(
          () => mockParentService.mutateSharedList(any(), any()),
        ).called(1);
      });

      test('should not add item without edit permission', () async {
        // Act
        final result = await operations.addItem(
          listId: 'shared_list_2',
          name: 'Ost',
          amount: 500,
          unit: 'g',
          category: 'Mejeri',
        );

        // Assert
        expect(result, isFalse);
        verifyNever(() => mockParentService.mutateSharedList(any(), any()));
      });

      test('should toggle item bought status', () async {
        // Act
        final result = await operations.toggleItemBought(
          listId: 'collab_list_1',
          itemId: 'item_1',
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.mutateSharedList(any(), any()),
        ).called(1);
      });

      test('should remove item from list', () async {
        // Act
        final result = await operations.removeItem(
          listId: 'collab_list_1',
          itemId: 'item_1',
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.mutateSharedList(any(), any()),
        ).called(1);
      });

      // BUT-1665: the regression this fix exists for — a household member's
      // tick that landed after this client's cache was filled must survive.
      test(
        'toggling one item applies to the LIVE list, keeping a concurrent '
        'tick on another item',
        () async {
          // Arrange: the server copy already has item_2 ticked by someone else.
          final serverList = testCollaborativeList.copyWith(
            items: [
              testItem1,
              testItem2.copyWith(bought: true),
            ],
          );
          UnifiedShoppingList? merged;
          when(
            () => mockParentService.mutateSharedList(any(), any()),
          ).thenAnswer((invocation) async {
            final mutate =
                invocation.positionalArguments[1]
                    as UnifiedShoppingList Function(UnifiedShoppingList);
            merged = mutate(serverList);
            return true;
          });

          // Act: this client ticks item_1 from its own (stale) view.
          final result = await operations.toggleItemBought(
            listId: 'collab_list_1',
            itemId: 'item_1',
          );

          // Assert: both ticks are present after the merge.
          expect(result, isTrue);
          expect(
            merged!.items.firstWhere((i) => i.id == 'item_1').bought,
            isTrue,
          );
          expect(
            merged!.items.firstWhere((i) => i.id == 'item_2').bought,
            isTrue,
            reason: 'the other member\'s tick must not be overwritten',
          );
        },
      );

      test('toggling an item another member deleted is a no-op, not an '
          'error', () async {
        // Arrange: the item is gone from the live list.
        final serverList = testCollaborativeList.copyWith(items: [testItem2]);
        UnifiedShoppingList? merged;
        when(() => mockParentService.mutateSharedList(any(), any())).thenAnswer(
          (invocation) async {
            final mutate =
                invocation.positionalArguments[1]
                    as UnifiedShoppingList Function(UnifiedShoppingList);
            merged = mutate(serverList);
            return true;
          },
        );

        // Act
        final result = await operations.toggleItemBought(
          listId: 'collab_list_1',
          itemId: 'item_1',
        );

        // Assert
        expect(result, isTrue);
        expect(merged!.items.map((i) => i.id), ['item_2']);
      });
    });

    group('Activity and Statistics', () {
      test('should get recent activity', () {
        // Act
        final activity = operations.getRecentActivity('collab_list_1');

        // Assert
        expect(activity, isNotEmpty);
        expect(activity[0]['type'], equals('list_updated'));
        expect(activity[0]['userId'], equals('user_123'));
        expect(activity[0]['userName'], equals('Test User'));
      });

      test('should get list statistics', () {
        // Act
        final stats = operations.getListStats('collab_list_1');

        // Assert
        expect(stats['listName'], equals('Familjehandling'));
        expect(stats['totalItems'], equals(1));
        expect(stats['boughtItems'], equals(0));
        expect(stats['remainingItems'], equals(1));
        expect(stats['memberCount'], equals(3));
        expect(stats['allowGuestEditing'], isTrue);
        expect(stats['autoRemoveCompleted'], isFalse);
      });

      test('should calculate completion percentage', () {
        // Arrange - Add a bought item
        final listWithBoughtItem = testCollaborativeList.copyWith(
          items: [testItem1, testItem2], // testItem2 is bought
        );
        mockParentService.setShoppingState(
          collaborativeLists: [listWithBoughtItem, testSharedList],
          personalLists: [testPersonalList],
          currentUserId: 'user_123',
          currentUserDisplayName: 'Test User',
        );

        // Act
        final stats = operations.getListStats('collab_list_1');

        // Assert
        expect(stats['totalItems'], equals(2));
        expect(stats['boughtItems'], equals(1));
        expect(stats['completionPercentage'], equals(50));
      });
    });

    group('Permission Helpers', () {
      test('should check edit permission', () {
        // Act & Assert
        expect(operations.canEdit('collab_list_1'), isTrue);
        expect(operations.canEdit('shared_list_2'), isFalse);
      });

      test('should check view permission', () {
        // Act & Assert
        expect(operations.canView('collab_list_1'), isTrue);
        expect(operations.canView('shared_list_2'), isTrue);
      });

      test('should check member management permission', () {
        // Act & Assert
        expect(operations.canManageMembers('collab_list_1'), isTrue);
        expect(operations.canManageMembers('shared_list_2'), isFalse);
      });

      test('should check delete permission', () {
        // Act & Assert
        expect(operations.canDelete('collab_list_1'), isTrue);
        expect(operations.canDelete('shared_list_2'), isFalse);
      });

      test('should get user permission level', () {
        // Arrange - permissions are already configured in setUp
        // collab_list_1 has owner permissions for user_123
        // shared_list_2 has only view permissions for user_123

        // Act
        final permission1 = operations.getUserPermission('collab_list_1');
        final permission2 = operations.getUserPermission('shared_list_2');

        // Assert
        expect(permission1, equals(SharedListPermission.admin));
        expect(permission2, equals(SharedListPermission.view));
      });
    });

    group('Notifications', () {
      test('should get notification count', () {
        // Act
        final count = operations.getNotificationCount();

        // Assert
        expect(count, greaterThanOrEqualTo(0));
      });

      test('should mark list as seen', () async {
        // Act
        final result = await operations.markListAsSeen('collab_list_1');

        // Assert
        expect(result, isTrue);
      });
    });
  });
}
