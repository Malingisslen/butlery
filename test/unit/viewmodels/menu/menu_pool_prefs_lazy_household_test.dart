/// BUT-2801 P0 regression test: cold start keeps `UnifiedFriendsService` lazy
/// (0 reads at boot), yet `MenuPoolPrefs.resolveHousehold()` MUST await
/// `HouseholdService.ensureReady()` before checking `hasHousehold`, so an
/// uninitialized friends service never silently drops other household members'
/// allergens when generating a menu.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';

class _MockUserService extends Mock implements UserService {}

class _MockHouseholdService extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

class _MockCategoriesOps extends Mock implements FriendsCategoriesOperations {}

class _LazyFriendsStub extends Mock
    implements FriendsActions, FriendsReader, FriendsSession {
  _LazyFriendsStub(this._categories);

  final FriendsCategoriesOperations _categories;
  bool initialized = false;
  int initCalls = 0;

  @override
  FriendsCategoriesOperations get categories => _categories;

  @override
  bool get isInitialized => initialized;

  @override
  Future<void> initialize() async {
    initCalls++;
    initialized = true;
  }
}

void main() {
  test(
    'MenuPoolPrefs.resolveHousehold initializes lazy friends before checking hasHousehold',
    () async {
      final userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'u1',
          email: 'u1@test.com',
          displayName: 'Test',
          joinedAt: DateTime.utc(2026, 1, 1),
          lastActiveAt: DateTime.utc(2026, 1, 1),
          useHouseholdAllergens: true,
        ),
      );

      final categoriesOps = _MockCategoriesOps();
      final friends = _LazyFriendsStub(categoriesOps);
      final household = HouseholdService(
        friendsService: friends,
        userService: userService,
        links: HouseholdLinks(
          featureFlags: () => null,
          households: () => null,
          dinerProfiles: () => null,
          roster: () => null,
          householdService: () => null,
          allergenShares: () => null,
          currentUserId: () => 'u1',
        ),
      );

      // Before initialize(), categoriesList is empty so hasHousehold is false.
      when(() => categoriesOps.categoriesList).thenAnswer(
        (_) => friends.initialized
            ? [
                FriendCategory(
                  id: 'hh1',
                  name: 'Hemma',
                  ownerId: 'u1',
                  friendUserIds: const ['u1', 'u2'],
                  createdAt: DateTime.utc(2026, 1, 1),
                  isHousehold: true,
                ),
              ]
            : const [],
      );

      expect(friends.isInitialized, isFalse);
      expect(household.hasHousehold, isFalse);

      // Calling ensureReady() initializes the lazy friends service once.
      await household.ensureReady();
      expect(friends.initCalls, 1);
      expect(household.hasHousehold, isTrue);

      // Calling again is a no-op.
      await household.ensureReady();
      expect(friends.initCalls, 1);

      // Verify MenuPoolPrefs.resolveHousehold awaits the session and
      // uses the household aggregate instead of falling back to singleUser.
      final mockHousehold = _MockHouseholdService();
      var ready = false;
      final lazyFriends = _LazyFriendsStub(categoriesOps);
      when(() => categoriesOps.categoriesList).thenAnswer(
        (_) => lazyFriends.initialized
            ? [
                FriendCategory(
                  id: 'hh1',
                  name: 'Hemma',
                  ownerId: 'u1',
                  friendUserIds: const ['u1', 'u2'],
                  createdAt: DateTime.utc(2026, 1, 1),
                  isHousehold: true,
                ),
              ]
            : const [],
      );
      when(() => mockHousehold.hasHousehold).thenAnswer((_) => ready);
      when(() => mockHousehold.aggregateAllergenPreferences()).thenAnswer(
        (_) async => const HouseholdAllergenAggregate.complete(
          UserAllergenPreferences(
            trackedAllergens: {'peanuts'},
            trackedDietary: {},
          ),
        ),
      );

      final di = DIContainer();
      await di.reset();
      di.container.registerSingleton<HouseholdService>(mockHousehold);
      di.container.registerSingleton<FriendsReader>(lazyFriends);
      di.container.registerSingleton<FriendsSession>(
        _CallbackSession(() async {
          await lazyFriends.initialize();
          ready = true;
        }),
      );
      ServiceLocator.initialize(di);

      try {
        final (prefs, source) = await MenuPoolPrefs.resolveHousehold(
          userService,
        );
        expect(lazyFriends.initCalls, 1);
        expect(source, MenuPrefSource.household);
        expect(prefs.trackedAllergens, contains('peanuts'));
      } finally {
        await di.reset();
      }
    },
  );
}

class _CallbackSession extends Mock implements FriendsSession {
  _CallbackSession(this._onInit);

  final Future<void> Function() _onInit;

  @override
  Future<void> initialize() => _onInit();
}
