/// BUT-2858: a member's shared allergies reach the menu whenever the signed-in
/// user is in a household with others, also when this device has no group
/// marked as household: account erasure keeps a household without its group
/// when nobody can take it over, and a failed group read answers an empty
/// list.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _Users extends Mock implements UserService {}

class _Friends extends Mock
    implements FriendsActions, FriendsReader, FriendsSession {}

class _Categories extends Mock implements FriendsCategoriesOperations {}

class _Flags extends Mock implements FeatureFlagService {}

class _Permissions extends Mock implements PermissionService {}

class _Households extends Mock implements HouseholdRepository {}

class _Shares extends Mock implements HouseholdAllergenShareRepository {}

class _Diners extends Mock implements DinerProfileRepository {}

UserProfile _profile(
  String uid, {
  bool settingsMerged = false,
  bool useHouseholdAllergens = true,
}) => UserProfile(
  uid: uid,
  displayName: uid,
  email: '$uid@example.com',
  joinedAt: DateTime.utc(2026, 1, 1),
  lastActiveAt: DateTime.utc(2026, 1, 1),
  settingsMerged: settingsMerged,
  useHouseholdAllergens: useHouseholdAllergens,
);

Household _household(List<String> members, {String? groupOwner}) => Household(
  id: 'hh',
  name: Household.defaultName,
  members: [
    for (final uid in members)
      HouseholdMember(
        userId: uid,
        permission: SharedListPermission.view,
        addedAt: DateTime.utc(2026, 1, 1),
      ),
  ],
  createdBy: groupOwner ?? 'deleted',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
  sourceGroupId: groupOwner == null ? null : 'group',
  sourceGroupOwnerId: groupOwner,
);

void main() {
  late DIContainer di;
  late _Users users;
  late _Categories categories;
  late _Households households;
  late _Friends friends;
  late _Diners diners;

  setUp(() async {
    users = _Users();
    categories = _Categories();
    households = _Households();
    friends = _Friends();
    final flags = _Flags();
    final permissions = _Permissions();
    final shares = _Shares();
    diners = _Diners();

    when(() => friends.categories).thenReturn(categories);
    when(() => friends.isInitialized).thenReturn(true);
    when(() => friends.groupsKnown).thenReturn(true);
    when(() => categories.categoriesList).thenReturn(const <FriendCategory>[]);
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
    ).thenReturn(true);
    when(() => permissions.currentUserId).thenReturn('me');
    when(
      () => diners.getByHousehold(any()),
    ).thenAnswer((_) async => const <DinerProfile>[]);
    when(() => shares.getByHousehold('hh')).thenAnswer(
      (_) async => [
        HouseholdAllergenShare(
          householdId: 'hh',
          userId: 'sibling',
          trackedAllergens: const {'nötter'},
          trackedDietary: const {},
          includeUnknownInMenu: true,
          consentGranted: true,
          consentVersion: HouseholdAllergenShare.currentConsentVersion,
          consentGrantedAt: DateTime.utc(2026, 8, 12),
          updatedAt: DateTime.utc(2026, 8, 12),
        ),
      ],
    );
    when(
      () => users.currentUserProfile,
    ).thenReturn(_profile('me', settingsMerged: true));
    when(() => users.lookupUserProfile(any())).thenAnswer((call) async {
      final uid = call.positionalArguments.single as String;
      return ProfileLookup.found(_profile(uid, settingsMerged: uid == 'me'));
    });

    di = DIContainer();
    await di.reset();
    di.container
      ..registerSingleton<AuthRepository>(
        FakeAuthRepository()..setAuthState(userId: 'me'),
      )
      ..registerSingleton<FeatureFlagService>(flags)
      ..registerSingleton<PermissionService>(permissions)
      ..registerSingleton<HouseholdRepository>(households)
      ..registerSingleton<HouseholdAllergenShareRepository>(shares)
      ..registerSingleton<DinerProfileRepository>(diners)
      ..registerSingleton<HouseholdService>(
        HouseholdService(
          friendsService: friends,
          userService: users,
          links: householdLinksFromLocator(),
        ),
      );
    ServiceLocator.initialize(di);
  });

  tearDown(() => di.reset());

  void inHousehold(Household household) {
    when(
      () => households.getActiveForUser('me'),
    ).thenAnswer((_) async => household);
    when(
      () => households.getForUser('me'),
    ).thenAnswer((_) async => [household]);
  }

  test('a household kept without its group still counts what a member '
      'shares', () async {
    inHousehold(_household(const ['me', 'sibling']));

    final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

    expect(prefs.trackedAllergens, contains('nötter'));
    expect(source, MenuPrefSource.household);
  });

  test('a group list that came back empty does not hide the joined '
      'household', () async {
    inHousehold(_household(const ['sibling', 'me'], groupOwner: 'sibling'));

    final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

    expect(prefs.trackedAllergens, contains('nötter'));
    expect(source, MenuPrefSource.household);
  });

  test('a household of one filters by the person alone', () async {
    inHousehold(_household(const ['me']));

    final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

    expect(prefs.trackedAllergens, isEmpty);
    expect(source, MenuPrefSource.singleUser);
  });

  test('with household allergies switched off, the households failing to '
      'read still adds the common allergens', () async {
    when(() => users.currentUserProfile).thenReturn(
      _profile('me', settingsMerged: true, useHouseholdAllergens: false),
    );
    when(
      () => households.getActiveForUser('me'),
    ).thenThrow(StateError('offline'));

    final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

    expect(
      prefs.trackedAllergens,
      containsAll(UserAllergenPreferences.defaults.trackedAllergens),
    );
    expect(source, MenuPrefSource.householdIncomplete);
  });

  test('with household allergies switched off and no group marked, a child '
      'in the household still counts', () async {
    when(() => users.currentUserProfile).thenReturn(
      _profile('me', settingsMerged: true, useHouseholdAllergens: false),
    );
    inHousehold(_household(const ['me', 'sibling']));
    when(() => diners.getByHousehold(any())).thenAnswer(
      (_) async => [
        DinerProfile(
          id: 'child',
          householdId: 'hh',
          name: 'Barnet',
          ageBand: DinerAgeBand.child,
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'ägg'},
            trackedDietary: {},
            includeUnknownInMenu: true,
          ),
          createdBy: 'me',
        ),
      ],
    );

    final (prefs, _) = await MenuPoolPrefs.resolveHousehold(users);

    expect(prefs.trackedAllergens, contains('ägg'));
  });

  group("the person's own list, when the household read misses it", () {
    setUp(() {
      when(() => users.currentUserProfile).thenReturn(
        _profile('me', settingsMerged: true).copyWith(
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'sesam'},
            trackedDietary: {'vegetarisk'},
            includeUnknownInMenu: false,
          ),
        ),
      );
      inHousehold(_household(const ['me', 'sibling']));
    });

    Future<void> expectOwnKept() async {
      final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

      expect(prefs.trackedAllergens, contains('sesam'));
      expect(prefs.trackedDietary, contains('vegetarisk'));
      expect(prefs.includeUnknownInMenu, isFalse);
      expect(source, MenuPrefSource.householdIncomplete);
    }

    test('still counts when their profile cannot be looked up', () async {
      when(
        () => users.lookupUserProfile('me'),
      ).thenAnswer((_) async => const ProfileLookup.unavailable());

      await expectOwnKept();
    });

    test('still counts when the household cannot be put together', () async {
      when(() => users.lookupUserProfile(any())).thenThrow(StateError('down'));

      await expectOwnKept();
    });

    test('closes unknown recipes also when everyone else allows '
        'them', () async {
      when(() => users.lookupUserProfile('me')).thenAnswer(
        (_) async => ProfileLookup.found(_profile('me', settingsMerged: true)),
      );

      final (prefs, _) = await MenuPoolPrefs.resolveHousehold(users);

      expect(prefs.includeUnknownInMenu, isFalse);
    });
  });

  group('when the groups could not be read', () {
    setUp(() {
      when(() => friends.groupsKnown).thenReturn(false);
      when(() => friends.refresh()).thenAnswer((_) async {});
    });

    test('and no one has joined a household, the common allergens '
        'count', () async {
      when(
        () => households.getActiveForUser('me'),
      ).thenAnswer((_) async => null);
      when(
        () => households.getForUser('me'),
      ).thenAnswer((_) async => const <Household>[]);

      final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

      expect(
        prefs.trackedAllergens,
        containsAll(UserAllergenPreferences.defaults.trackedAllergens),
      );
      expect(prefs.includeUnknownInMenu, isFalse);
      expect(source, MenuPrefSource.householdIncomplete);
    });

    test('the common allergens are added to what joined members '
        'share', () async {
      inHousehold(_household(const ['me', 'sibling']));

      final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

      expect(
        prefs.trackedAllergens,
        containsAll({
          'nötter',
          ...UserAllergenPreferences.defaults.trackedAllergens,
        }),
      );
      expect(source, MenuPrefSource.householdIncomplete);
    });

    test('a re-read that never answers is given up on, so the menu is not '
        'left waiting', () {
      inHousehold(_household(const ['me']));
      when(
        () => friends.refresh(),
      ).thenAnswer((_) => Completer<void>().future);

      fakeAsync((async) {
        var answered = false;
        bool? found;
        ServiceLocator.get<HouseholdService>().checkHousehold().then((value) {
          answered = true;
          found = value;
        });

        async.elapse(const Duration(seconds: 11));

        expect(answered, isTrue);
        expect(found, isNull, reason: 'the groups are still unknown');
      });
    });

    test('no meal is judged by only some of the household', () async {
      when(() => users.currentUserProfile).thenReturn(
        _profile('me', settingsMerged: true).copyWith(
          useMealAllergenScope: true,
        ),
      );
      inHousehold(_household(const ['me', 'sibling']));
      await MenuPoolPrefs.resolveHousehold(users);
      expect(MealAllergenScope.isOn(users), isFalse);

      when(() => friends.groupsKnown).thenReturn(true);
      expect(MealAllergenScope.isOn(users), isTrue);
    });

    test('they are read once more, and a list that then loads is '
        'trusted', () async {
      inHousehold(_household(const ['me']));
      when(() => friends.refresh()).thenAnswer((_) async {
        when(() => friends.groupsKnown).thenReturn(true);
      });

      final (prefs, source) = await MenuPoolPrefs.resolveHousehold(users);

      verify(() => friends.refresh()).called(1);
      expect(prefs.trackedAllergens, isEmpty);
      expect(source, MenuPrefSource.singleUser);
    });
  });
}
