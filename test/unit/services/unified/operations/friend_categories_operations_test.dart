// test/unit/services/unified/operations/friend_categories_operations_test.dart

import 'package:firebase_core/firebase_core.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:get_it/get_it.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';

void main() {
  group('FriendsCategoriesOperations', () {
    late MockUnifiedFriendsService mockParentService;
    late FakePermissionService mockPermissionService;
    late MockFriendsManagementOperations mockManagement;
    late FriendsCategoriesOperations operations;
    late FriendCategory testCategory1;
    late FriendCategory testCategory2;
    late UserProfile testFriend1;
    late UserProfile testFriend2;

    setUpAll(() async {
      // Register fallback values for mocktail
      registerFallbackValue(
        FriendCategory(
          id: 'test',
          name: 'Test',
          description: '',
          ownerId: 'test',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          friendUserIds: [],
        ),
      );
      registerFallbackValue(
        UserProfile(
          uid: 'test',
          displayName: 'Test',
          email: 'test@example.com',
          joinedAt: DateTime.now(),
          lastActiveAt: DateTime.now(),
        ),
      );
    });

    setUp(() async {
      await BaseUnitTest.setupUnit();

      // Bridge production ServiceLocator to GetIt so ServiceLocator.get<T>() works
      production.ServiceLocator.initialize(DIContainer());

      // Create mocks
      mockParentService = MockUnifiedFriendsService();
      mockPermissionService = FakePermissionService();
      mockManagement = MockFriendsManagementOperations();

      // Register permission service in GetIt
      final getIt = GetIt.instance;
      if (getIt.isRegistered<PermissionService>()) {
        getIt.unregister<PermissionService>();
      }
      // A different instance in the locator: the operations must use the
      // one they were constructed with.
      getIt.registerSingleton<PermissionService>(FakePermissionService());

      // Create test data
      testCategory1 = FriendCategory(
        id: 'category_1',
        name: 'Arbetskamrater',
        description: 'Kollegor och arbetskamrater',
        ownerId: 'user_123',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        emoji: '💼',
        friendUserIds: [
          'friend_1',
        ], // memberIds is a getter that returns friendUserIds
      );

      testCategory2 = FriendCategory(
        id: 'category_2',
        name: 'Familj',
        description: 'Familjemedlemmar',
        ownerId: 'user_123',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        emoji: '👨‍👩‍👧‍👦',
        friendUserIds: [
          'friend_2',
        ], // memberIds is a getter that returns friendUserIds
      );

      testFriend1 = UserProfile(
        uid: 'friend_1',
        displayName: 'Friend One',
        email: 'friend1@example.com',
        joinedAt: DateTime.now(),
        lastActiveAt: DateTime.now(),
      );

      testFriend2 = UserProfile(
        uid: 'friend_2',
        displayName: 'Friend Two',
        email: 'friend2@example.com',
        joinedAt: DateTime.now(),
        lastActiveAt: DateTime.now(),
      );

      // Configure parent service mock using configuration methods
      mockParentService.setFriendsState(
        friends: [testFriend1, testFriend2],
        categoriesList: [testCategory1, testCategory2],
        management: mockManagement,
        currentUserId: 'user_123',
        currentUserDisplayName: 'Test User',
      );

      // Configure management mock using configuration methods
      mockManagement.setManagementState(
        friends: [testFriend1, testFriend2],
      );

      // Configure permission service mock
      mockPermissionService.setPermissionState(
        currentUserId: 'user_123',
        defaultHasPermission: true,
      );
      // isGroupAdmin and canDeleteGroup are concrete overrides on
      // FakePermissionService (Fake doesn't support mocktail when()).
      // Default `true` mirrors the prior blanket stubs.
      mockPermissionService.setGroupAdmin(isAdmin: true);
      mockPermissionService.setCanDeleteGroup(canDelete: true);

      // Mock internal methods - Fix addCategoryInternal to work properly
      when(() => mockParentService.addCategoryInternal(any())).thenAnswer(
        (invocation) {
          // Simulate adding the category to the list
          final category = invocation.positionalArguments[0] as FriendCategory;
          final currentList = mockParentService.categoriesList;
          mockParentService.updateCategoriesList([...currentList, category]);
          return;
        },
      );
      when(
        () => mockParentService.updateCategoryInternal(any(), any()),
      ).thenReturn(null);
      when(
        () => mockParentService.removeCategoryInternal(any()),
      ).thenReturn(null);
      when(
        () => mockParentService.syncCategoryToFirebaseInternal(
          any(),
          previous: any(named: 'previous'),
        ),
      ).thenAnswer((_) async => {});
      when(
        () => mockParentService.deleteCategoryFromFirebaseInternal(any()),
      ).thenAnswer((_) async => {});
      when(
        () => mockParentService.setHouseholdInternal(
          any(),
          isHousehold: any(named: 'isHousehold'),
          clear: any(named: 'clear'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => mockParentService.addFriendToCategoryInternal(any(), any()),
      ).thenReturn(null);
      when(() => mockParentService.refresh()).thenAnswer((_) async => {});

      // Create operations instance with typed deps from mock
      operations = FriendsCategoriesOperations(
        permissionService: mockPermissionService,
        getCurrentUserId: () => mockParentService.currentUserId,
        getCategoriesList: () => mockParentService.categoriesList,
        getFriendsList: () => mockParentService.friendsList,
        getFriendCategoryRelationshipsInternal: () =>
            mockParentService.friendCategoryRelationshipsInternal,
        addCategoryInternal: mockParentService.addCategoryInternal,
        updateCategoryInternal: mockParentService.updateCategoryInternal,
        removeCategoryInternal: mockParentService.removeCategoryInternal,
        addFriendToCategoryInternal:
            mockParentService.addFriendToCategoryInternal,
        syncCategoryToFirebaseInternal:
            mockParentService.syncCategoryToFirebaseInternal,
        setHouseholdInternal: mockParentService.setHouseholdInternal,
        deleteCategoryFromFirebaseInternal:
            mockParentService.deleteCategoryFromFirebaseInternal,
        refresh: mockParentService.refresh,
        getManagement: () => mockManagement,
        getInvitations: () =>
            mockParentService.invitations as MockFriendsInvitationsOperations,
      );
    });

    tearDown(() async {
      // Unregister permission service from GetIt
      final getIt = GetIt.instance;
      if (getIt.isRegistered<PermissionService>()) {
        getIt.unregister<PermissionService>();
      }
      BaseUnitTest.resetMocks();
    });

    group('Category CRUD Operations', () {
      test('should create category successfully', () async {
        // Arrange
        mockParentService.updateCategoriesList([]);

        // Act
        final categoryId = await operations.createCategory(
          name: 'New Category',
          description: 'Test description',
          icon: '🎯',
        );

        // Assert
        expect(categoryId, isNotNull);
        verify(() => mockParentService.addCategoryInternal(any())).called(1);
        verify(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        ).called(1);
      });

      test('should not create category with empty name', () async {
        // Act
        final categoryId = await operations.createCategory(
          name: '  ',
          description: 'Test description',
        );

        // Assert
        expect(categoryId, isNull);
        verifyNever(() => mockParentService.addCategoryInternal(any()));
      });

      test('should not create category with duplicate name', () async {
        // Act
        final categoryId = await operations.createCategory(
          name: 'Arbetskamrater',
          description: 'Duplicate name',
        );

        // Assert
        expect(categoryId, isNull);
        verifyNever(() => mockParentService.addCategoryInternal(any()));
      });

      test(
        'a cleared description is saved as empty, not left as it was',
        () async {
          final result = await operations.updateCategory(
            categoryId: 'category_1',
            name: 'Updated Name',
            description: '',
            icon: '🌟',
          );

          expect(result, isTrue);
          final saved =
              verify(
                    () => mockParentService.updateCategoryInternal(
                      'category_1',
                      captureAny(),
                    ),
                  ).captured.single
                  as FriendCategory;
          expect(saved.description, '');
        },
      );

      test('should update category successfully', () async {
        // Act
        final result = await operations.updateCategory(
          categoryId: 'category_1',
          name: 'Updated Name',
          description: 'Updated description',
          icon: '🌟',
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.updateCategoryInternal('category_1', any()),
        ).called(1);
        // BUG FIX: Should only call syncCategoryToFirebaseInternal once
        // (duplicate call was causing false failure even when Firebase write succeeded)
        verify(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        ).called(1);
      });

      // BUT-2326: the owner's write needs the copy before the edit, or it
      // falls back to a whole-document set.
      test('an update hands the sync the group as it was before', () async {
        final before = operations.getCategoryById('category_1');

        await operations.updateCategory(
          categoryId: 'category_1',
          name: 'Updated Name',
        );

        final captured = verify(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: captureAny(named: 'previous'),
          ),
        ).captured;
        expect(before, isNotNull);
        expect(captured.single, same(before));
      });

      test('every owner change hands the sync the group as it was', () async {
        Object? previousOfLastSync() => verify(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: captureAny(named: 'previous'),
          ),
        ).captured.last;

        final category1 = operations.getCategoryById('category_1');
        expect(category1, isNotNull);

        await operations.addFriendToCategory('friend_2', 'category_1');
        expect(previousOfLastSync(), same(category1));

        await operations.removeFriendFromCategory('friend_1', 'category_1');
        expect(previousOfLastSync(), same(category1));
      });

      test('a leaving member hands the sync the group as it was', () async {
        mockPermissionService.setPermissionState(
          currentUserId: 'friend_1',
          defaultHasPermission: true,
        );
        mockPermissionService.setGroupAdmin(isAdmin: false);
        final before = operations.getCategoryById('category_1');

        await operations.removeFriendFromCategoryWithReason(
          'friend_1',
          'category_1',
        );

        final captured = verify(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: captureAny(named: 'previous'),
          ),
        ).captured;
        expect(before, isNotNull);
        expect(captured.single, same(before));
      });

      test(
        'the owner-seating migration writes only groups the user owns',
        () async {
          final notMine = FriendCategory(
            id: 'category_3',
            name: 'Grannar',
            ownerId: 'other_owner',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            friendUserIds: ['user_123'],
          );
          mockParentService.updateCategoriesList([
            ...mockParentService.categoriesList,
            notMine,
          ]);
          final before = operations.getCategoryById('category_1');

          await operations.migrateOwnersAsMembers();

          final captured = verify(
            () => mockParentService.syncCategoryToFirebaseInternal(
              captureAny(),
              previous: captureAny(named: 'previous'),
            ),
          ).captured;
          final synced = [
            for (var i = 0; i < captured.length; i += 2)
              (captured[i] as FriendCategory).id,
          ];
          expect(synced, isNot(contains('category_3')));
          expect(synced, contains('category_1'));
          expect(captured[synced.indexOf('category_1') * 2 + 1], same(before));
        },
      );

      test('should not update non-existent category', () async {
        // Act
        final result = await operations.updateCategory(
          categoryId: 'non_existent',
          name: 'Updated Name',
        );

        // Assert
        expect(result, isFalse);
        verifyNever(
          () => mockParentService.updateCategoryInternal(any(), any()),
        );
      });

      test('should delete category successfully', () async {
        // Act
        final result = await operations.deleteCategory('category_1');

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.deleteCategoryFromFirebaseInternal(
            'category_1',
          ),
        ).called(1);
        verify(
          () => mockParentService.removeCategoryInternal('category_1'),
        ).called(1);
      });

      test('should not delete without permission', () async {
        // Arrange - Use a category owned by someone else
        final otherCategory = FriendCategory(
          id: 'other_cat',
          name: 'Other',
          description: '',
          ownerId: 'other_user', // Not current user
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          friendUserIds: [],
        );
        mockParentService.updateCategoriesList([
          testCategory1,
          testCategory2,
          otherCategory,
        ]);
        mockPermissionService.setGroupAdmin(
          groupId: 'other_cat',
          isAdmin: false,
        );
        mockPermissionService.setCanDeleteGroup(
          groupId: 'other_cat',
          canDelete: false,
        );

        // Act
        final result = await operations.deleteCategory('other_cat');

        // Assert
        expect(result, isFalse);
        verifyNever(
          () => mockParentService.deleteCategoryFromFirebaseInternal(any()),
        );
      });
    });

    group('Category Membership Operations', () {
      test('should add friend to category', () async {
        // Arrange - friend_2 must be in management's friends list to pass isFriend check
        mockManagement.setManagementState(
          friends: [testFriend1, testFriend2],
        );

        // Act
        final result = await operations.addFriendToCategory(
          'friend_2',
          'category_1',
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.addFriendToCategoryInternal(
            'friend_2',
            'category_1',
          ),
        ).called(1);
      });

      test('should not add non-friend to category', () async {
        // Act
        final result = await operations.addFriendToCategory(
          'friend_3',
          'category_1',
        );

        // Assert
        expect(result, isFalse);
        verifyNever(
          () => mockParentService.addFriendToCategoryInternal(any(), any()),
        );
      });

      test('should remove friend from category', () async {
        // Act
        final result = await operations.removeFriendFromCategory(
          'friend_1',
          'category_1',
        );

        // Assert
        expect(result, isTrue);
        verify(
          () => mockParentService.updateCategoryInternal('category_1', any()),
        ).called(1);
        // Single sync call after removing friend from category
        verify(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        ).called(1);
      });

      test(
        'removeFriendFromCategoryWithReason returns null on success',
        () async {
          final reason = await operations.removeFriendFromCategoryWithReason(
            'friend_1',
            'category_1',
          );

          expect(reason, isNull);
        },
      );

      test('removeFriendFromCategoryWithReason: a friend already out is '
          'not a failure', () async {
        final reason = await operations.removeFriendFromCategoryWithReason(
          'friend_2',
          'category_1',
        );

        expect(reason, isNull);
        verifyNever(
          () => mockParentService.updateCategoryInternal(any(), any()),
        );
      });

      test(
        'removeFriendFromCategoryWithReason names a missing group',
        () async {
          final reason = await operations.removeFriendFromCategoryWithReason(
            'friend_1',
            'no_such_group',
          );
          final plain = await operations.removeFriendFromCategory(
            'friend_1',
            'no_such_group',
          );

          expect(reason, MemberRemovalFailure.groupMissing);
          expect(plain, isFalse);
        },
      );

      test('removeFriendFromCategoryWithReason names a refused edit', () async {
        mockPermissionService.setPermissionState(
          currentUserId: 'someone_else',
          defaultHasPermission: true,
        );
        mockPermissionService.setGroupAdmin(isAdmin: false);

        final reason = await operations.removeFriendFromCategoryWithReason(
          'friend_1',
          'category_1',
        );
        final plain = await operations.removeFriendFromCategory(
          'friend_1',
          'category_1',
        );

        expect(reason, MemberRemovalFailure.noPermission);
        expect(plain, isFalse);
        verifyNever(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        );
      });

      test('a member may remove themself: server first, then cache', () async {
        mockPermissionService.setPermissionState(
          currentUserId: 'friend_1',
          defaultHasPermission: true,
        );
        mockPermissionService.setGroupAdmin(isAdmin: false);
        final order = <String>[];
        FriendCategory? synced;
        when(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        ).thenAnswer((invocation) async {
          order.add('server');
          synced = invocation.positionalArguments.single as FriendCategory;
        });
        when(
          () => mockParentService.updateCategoryInternal(any(), any()),
        ).thenAnswer((_) => order.add('cache'));

        final reason = await operations.removeFriendFromCategoryWithReason(
          'friend_1',
          'category_1',
        );

        expect(reason, isNull);
        expect(synced?.friendUserIds, isNot(contains('friend_1')));
        expect(order, ['server', 'cache']);
      });

      test(
        'a failed leave returns notSaved and leaves the cache alone',
        () async {
          mockPermissionService.setPermissionState(
            currentUserId: 'friend_1',
            defaultHasPermission: true,
          );
          mockPermissionService.setGroupAdmin(isAdmin: false);
          mockParentService.friendCategoryRelationshipsInternal['friend_1'] = {
            'category_1',
          };
          when(
            () => mockParentService.syncCategoryToFirebaseInternal(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenThrow(StateError('permission-denied'));

          final reason = await operations.removeFriendFromCategoryWithReason(
            'friend_1',
            'category_1',
          );

          expect(reason, MemberRemovalFailure.notSaved);
          verifyNever(
            () => mockParentService.updateCategoryInternal(any(), any()),
          );
          expect(
            operations.getCategoryById('category_1')?.friendUserIds,
            contains('friend_1'),
          );
          expect(
            mockParentService.friendCategoryRelationshipsInternal['friend_1'],
            {'category_1'},
          );
        },
      );

      test('removeFriendFromCategoryWithReason names a failed save', () async {
        when(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        ).thenThrow(StateError('offline'));

        final reason = await operations.removeFriendFromCategoryWithReason(
          'friend_1',
          'category_1',
        );
        final plain = await operations.removeFriendFromCategory(
          'friend_1',
          'category_1',
        );

        expect(reason, MemberRemovalFailure.notSaved);
        expect(plain, isFalse);
      });

      group('BUT-2764: the household group', () {
        FriendCategory household({
          required String id,
          String ownerId = 'user_123',
          bool isHousehold = true,
        }) => FriendCategory(
          id: id,
          name: id,
          ownerId: ownerId,
          friendUserIds: [ownerId, 'friend_1'],
          isHousehold: isHousehold,
        );

        final denied = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
        );

        void useGroups(List<FriendCategory> groups) =>
            mockParentService.setFriendsState(
              categoriesList: groups,
              currentUserId: 'user_123',
            );

        void refuseSync([Object? error]) => when(
          () => mockParentService.syncCategoryToFirebaseInternal(
            any(),
            previous: any(named: 'previous'),
          ),
        ).thenThrow(error ?? denied);

        void expectNothingApplied() => verifyNever(
          () => mockParentService.updateCategoryInternal(any(), any()),
        );

        test('a refused removal is onlyAdult and the member stays', () async {
          useGroups([household(id: 'home')]);
          refuseSync();

          final reason = await operations.removeFriendFromCategoryWithReason(
            'friend_1',
            'home',
          );

          expect(reason, MemberRemovalFailure.onlyAdult);
          expectNothingApplied();
          expect(
            operations.getCategoryById('home')?.friendUserIds,
            contains('friend_1'),
          );
        });

        test('a refused leave is notSaved', () async {
          useGroups([
            FriendCategory(
              id: 'home',
              name: 'home',
              ownerId: 'friend_1',
              friendUserIds: const ['friend_1', 'user_123'],
              isHousehold: true,
            ),
          ]);
          refuseSync();

          expect(
            await operations.removeFriendFromCategoryWithReason(
              'user_123',
              'home',
            ),
            MemberRemovalFailure.notSaved,
          );
          expectNothingApplied();
        });

        test('a refused removal from another group is notSaved', () async {
          useGroups([household(id: 'club', isHousehold: false)]);
          refuseSync();

          expect(
            await operations.removeFriendFromCategoryWithReason(
              'friend_1',
              'club',
            ),
            MemberRemovalFailure.notSaved,
          );
        });

        test('a network error is notSaved and the member stays', () async {
          useGroups([household(id: 'home')]);
          refuseSync(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          );

          expect(
            await operations.removeFriendFromCategoryWithReason(
              'friend_1',
              'home',
            ),
            MemberRemovalFailure.notSaved,
          );
          expectNothingApplied();
        });

        test('a removal is saved before it is applied', () async {
          useGroups([household(id: 'home')]);
          final order = <String>[];
          when(
            () => mockParentService.syncCategoryToFirebaseInternal(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) async => order.add('server'));
          when(
            () => mockParentService.updateCategoryInternal(any(), any()),
          ).thenAnswer((_) => order.add('cache'));

          await operations.removeFriendFromCategoryWithReason(
            'friend_1',
            'home',
          );

          expect(order, ['server', 'cache']);
        });

        When<Future<void>> whenHousehold() => when(
          () => mockParentService.setHouseholdInternal(
            any(),
            isHousehold: any(named: 'isHousehold'),
            clear: any(named: 'clear'),
          ),
        );

        test('marking is one write that clears only the owner\'s other '
            'households, applied after it succeeded', () async {
          useGroups([
            household(id: 'home'),
            household(id: 'cabin'),
            household(id: 'theirs', ownerId: 'friend_2'),
            household(id: 'club', isHousehold: false),
          ]);
          final order = <String>[];
          whenHousehold().thenAnswer((_) async {
            order.add('server');
          });
          when(
            () => mockParentService.updateCategoryInternal(any(), any()),
          ).thenAnswer((call) {
            final c = call.positionalArguments[1] as FriendCategory;
            order.add('cache ${c.id} ${c.isHousehold}');
          });

          expect(
            await operations.toggleHousehold('club', true),
            HouseholdChange.saved,
          );

          expect(order, [
            'server',
            'cache home false',
            'cache cabin false',
            'cache club true',
          ]);
          verify(
            () => mockParentService.setHouseholdInternal(
              'club',
              isHousehold: true,
              clear: {'home', 'cabin'},
            ),
          ).called(1);
        });

        test('unmarking clears nothing else', () async {
          useGroups([household(id: 'home'), household(id: 'cabin')]);

          expect(
            await operations.toggleHousehold('home', false),
            HouseholdChange.saved,
          );

          verify(
            () => mockParentService.setHouseholdInternal(
              'home',
              isHousehold: false,
              clear: <String>{},
            ),
          ).called(1);
        });

        for (final (name, error, answer) in [
          ('a refused', denied, HouseholdChange.notSaved),
          (
            'an offline',
            OfflineAccessControlChangeException('offline'),
            HouseholdChange.offline,
          ),
        ]) {
          test(
            '$name switch answers ${answer.name} and changes nothing here',
            () async {
              useGroups([
                household(id: 'home'),
                household(id: 'club', isHousehold: false),
              ]);
              whenHousehold().thenThrow(error);

              expect(await operations.toggleHousehold('club', true), answer);
              expectNothingApplied();
            },
          );
        }

        test('another person\'s group is not saved and not sent', () async {
          useGroups([household(id: 'theirs', ownerId: 'friend_2')]);

          expect(
            await operations.toggleHousehold('theirs', false),
            HouseholdChange.notSaved,
          );
          verifyNever(
            () => mockParentService.setHouseholdInternal(
              any(),
              isHousehold: any(named: 'isHousehold'),
              clear: any(named: 'clear'),
            ),
          );
          expectNothingApplied();
        });

        for (final isHousehold in [true, false]) {
          final group = isHousehold ? 'the household' : 'an ordinary group';
          test('a removal from $group without a connection says offline and '
              'the member stays', () async {
            useGroups([household(id: 'home', isHousehold: isHousehold)]);
            refuseSync(OfflineAccessControlChangeException('offline'));

            expect(
              await operations.removeFriendFromCategoryWithReason(
                'friend_1',
                'home',
              ),
              MemberRemovalFailure.offline,
            );
            expectNothingApplied();
          });
        }

        test('a refused removal from an ordinary group leaves the member in '
            'place', () async {
          useGroups([household(id: 'club', isHousehold: false)]);
          refuseSync();

          await operations.removeFriendFromCategoryWithReason(
            'friend_1',
            'club',
          );

          expectNothingApplied();
          expect(
            operations.getCategoryById('club')?.friendUserIds,
            contains('friend_1'),
          );
        });

        test(
          'an offline delete reaches the caller and keeps the group',
          () async {
            useGroups([household(id: 'home')]);
            when(
              () => mockParentService.deleteCategoryFromFirebaseInternal(any()),
            ).thenThrow(OfflineAccessControlChangeException('offline'));

            await expectLater(
              operations.deleteCategory('home'),
              throwsA(isA<OfflineAccessControlChangeException>()),
            );
            verifyNever(() => mockParentService.removeCategoryInternal(any()));
          },
        );

        test('a refused delete keeps the group and its members', () async {
          useGroups([household(id: 'home')]);
          mockParentService.friendCategoryRelationshipsInternal['friend_1'] = {
            'home',
          };
          when(
            () => mockParentService.deleteCategoryFromFirebaseInternal(any()),
          ).thenThrow(denied);

          expect(await operations.deleteCategory('home'), isFalse);
          verifyNever(() => mockParentService.removeCategoryInternal(any()));
          expect(
            mockParentService.friendCategoryRelationshipsInternal['friend_1'],
            {'home'},
          );
        });
      });

      test('should move friend between categories', () async {
        // Act
        final result = await operations.moveFriendToCategory(
          friendId: 'friend_1',
          fromCategoryId: 'category_1',
          toCategoryId: 'category_2',
        );

        // Assert
        expect(result, isTrue);
      });

      test('should handle moving to same category', () async {
        // Act
        final result = await operations.moveFriendToCategory(
          friendId: 'friend_1',
          fromCategoryId: 'category_1',
          toCategoryId: 'category_1',
        );

        // Assert
        expect(result, isTrue);
      });
    });

    group('Bulk Operations', () {
      test('should add multiple friends to category', () async {
        // Arrange - friend_2 must be a friend; friend_3 is not
        mockManagement.setManagementState(
          friends: [testFriend1, testFriend2],
        );

        // Act
        final results = await operations.addMultipleFriendsToCategory(
          ['friend_2', 'friend_3'],
          'category_1',
        );

        // Assert
        expect(results['friend_2'], isTrue);
        expect(results['friend_3'], isFalse);
      });

      test('should remove multiple friends from category', () async {
        // Act
        final results = await operations.removeMultipleFriendsFromCategory(
          ['friend_1', 'friend_2'],
          'category_1',
        );

        // Assert
        expect(results['friend_1'], isTrue);
        expect(results['friend_2'], isTrue);
      });

      test('should create category with initial friends', () async {
        // Arrange
        final initialCategories = <FriendCategory>[];
        mockParentService.updateCategoriesList(initialCategories);
        mockManagement.setManagementState(
          friends: [],
        );

        // Mock the addCategoryInternal to actually add the category
        when(() => mockParentService.addCategoryInternal(any())).thenAnswer(
          (invocation) {
            final category =
                invocation.positionalArguments[0] as FriendCategory;
            initialCategories.add(category);
            mockParentService.updateCategoriesList(initialCategories);
            return;
          },
        );

        final invitations = MockFriendsInvitationsOperations();
        mockParentService.setFriendsState(invitations: invitations);
        when(
          () => invitations.sendGroupInvitations(
            userIds: any(named: 'userIds'),
            groupId: any(named: 'groupId'),
          ),
        ).thenAnswer((_) async => {'friend_1': true, 'friend_2': true});

        // Act
        final categoryId = await operations.createCategoryWithFriends(
          name: 'New Group',
          description: 'Test group',
          friendIds: ['friend_1', 'friend_2'],
        );

        // Assert
        expect(categoryId, isNotNull);
        // BUT-2270: both friends in ONE call; one call each lost the second.
        verify(
          () => invitations.sendGroupInvitations(
            userIds: ['friend_1', 'friend_2'],
            groupId: categoryId!,
          ),
        ).called(1);
        expect(initialCategories.length, equals(1));
        expect(initialCategories.first.name, equals('New Group'));
      });
    });

    group('Category Queries', () {
      test('should get category by ID', () {
        // Act
        final category = operations.getCategoryById('category_1');

        // Assert
        expect(category, isNotNull);
        expect(category!.name, equals('Arbetskamrater'));
      });

      test('should get category by name', () {
        // Act
        final category = operations.getCategoryByName('Familj');

        // Assert
        expect(category, isNotNull);
        expect(category!.id, equals('category_2'));
      });

      test('should get all categories', () {
        // Act
        final categories = operations.getAllCategories();

        // Assert
        expect(categories.length, equals(2));
      });

      test('should get owned categories', () {
        // Act
        final owned = operations.getOwnedCategories();

        // Assert
        expect(owned.length, equals(2));
      });

      test('should get friends in category', () {
        // Act
        final friends = operations.getFriendsInCategory('category_1');

        // Assert
        expect(friends.length, equals(1));
        expect(friends.first.uid, equals('friend_1'));
      });

      test('should get categories for friend', () {
        // Act
        final categories = operations.getCategoriesForFriend('friend_1');

        // Assert
        expect(categories.length, equals(1));
        expect(categories.first.id, equals('category_1'));
      });

      test('should get uncategorized friends', () {
        // Arrange
        final friend3 = UserProfile(
          uid: 'friend_3',
          displayName: 'Friend Three',
          email: 'friend3@example.com',
          joinedAt: DateTime.now(),
          lastActiveAt: DateTime.now(),
        );
        mockParentService.updateFriendsList([
          testFriend1,
          testFriend2,
          friend3,
        ]);

        // Act
        final uncategorized = operations.getUncategorizedFriends();

        // Assert
        expect(uncategorized.length, equals(1));
        expect(uncategorized.first.uid, equals('friend_3'));
      });
    });

    group('Category Status Checks', () {
      test('should check if friend is in category', () {
        // Act & Assert
        expect(operations.isFriendInCategory('friend_1', 'category_1'), isTrue);
        expect(
          operations.isFriendInCategory('friend_2', 'category_1'),
          isFalse,
        );
      });

      test('should get category member count', () {
        // Act
        final count = operations.getCategoryMemberCount('category_1');

        // Assert
        expect(count, equals(1));
      });

      test('should check if category is empty', () {
        // Arrange
        final emptyCategory = FriendCategory(
          id: 'empty_category',
          name: 'Empty',
          description: '',
          ownerId: 'user_123',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          friendUserIds: [], // memberIds is a getter that returns friendUserIds
        );
        mockParentService.updateCategoriesList([
          emptyCategory,
          testCategory1,
        ]); // Include testCategory1 for second assertion

        // Act & Assert
        expect(operations.isCategoryEmpty('empty_category'), isTrue);
        expect(operations.isCategoryEmpty('category_1'), isFalse);
      });
    });

    group('Category Statistics', () {
      test('should get category statistics', () {
        // Act
        final stats = operations.getCategoryStats();

        // Assert
        expect(stats['totalCategories'], equals(2));
        expect(stats['ownedCategories'], equals(2));
        expect(stats['averageMembersPerCategory'], greaterThan(0));
      });
    });

    group('Privacy Features', () {
      test(
        'should handle privacy settings gracefully (not yet implemented)',
        () async {
          // Production code logs a warning and returns without error
          await expectLater(
            operations.setCategoryPrivacy('category_1', isPublic: true),
            completes,
          );
        },
      );
    });

    group('ViewModel Compatibility', () {
      test('should get categories list', () {
        // Act
        final categories = operations.categoriesList;

        // Assert
        expect(categories.length, equals(2));
      });

      test('should assign friend to category', () async {
        // Arrange - friend_2 must be a friend to pass isFriend check
        mockManagement.setManagementState(
          friends: [testFriend1, testFriend2],
        );

        // Act
        final result = await operations.assignFriendToCategory(
          'friend_2',
          'category_1',
        );

        // Assert
        expect(result, isTrue);
      });

      test('should not add friend to non-existent category', () async {
        // Act
        final result = await operations.assignFriendToCategory(
          'friend_1',
          'invalid_category',
        );

        // Assert
        expect(result, isFalse);
      });

      test('should refresh data', () async {
        // Act & Assert - should not throw
        await expectLater(operations.refresh(), completes);
        verify(() => mockParentService.refresh()).called(1);
      });
    });
  });
}

// All mocks are now imported from production_mocks.dart
