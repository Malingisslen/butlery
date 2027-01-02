/// BUT-2076: the who's-eating-today allergen union, resolved directly.
///
/// The present ADULTS resolve through a REAL HouseholdService, so the floor for
/// another account holder is the production one; the roster, the household
/// lookup and the profile reads are mocked to stage each situation.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/present_diner_prefs_resolver.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockHouseholdRosterService extends Mock
    implements HouseholdRosterService {}

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockPermissionService extends Mock implements PermissionService {}

class _MockFriendsService extends Mock implements UnifiedFriendsService {}

class _MockCategoriesOps extends Mock implements FriendsCategoriesOperations {}

class _MockFeatureFlags extends Mock implements FeatureFlagService {}

class _MockUserService extends Mock implements UserService {}

class _MockHouseholdService extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

/// What the links resolve to; a test nulls a field to stage a collaborator
/// that is not wired.
class _Linked {
  _Linked({this.households, this.roster, this.flags, this.userId});

  HouseholdRepository? households;
  HouseholdRosterService? roster;
  FeatureFlagService? flags;
  HouseholdService? householdService;
  String? userId;
}

HouseholdLinks _links(_Linked linked) => HouseholdLinks(
  featureFlags: () => linked.flags,
  households: () => linked.households,
  dinerProfiles: () => null,
  roster: () => linked.roster,
  householdService: () => linked.householdService,
  allergenShares: () => null,
  currentUserId: () => linked.userId,
);

const _self = 'u1';
const _kid = 'm-kid';

final Set<String> _floor = UserAllergenPreferences.defaults.trackedAllergens;

HouseholdRosterMember _kidDiner({bool? includeUnknownInMenu = true}) =>
    HouseholdRosterMember(
      memberId: _kid,
      type: HouseholdMemberType.profile,
      displayName: 'Kid',
      isMinor: true,
      // Sesam is outside the floor, so it can only reach the union through
      // the diner's own preferences.
      allergenPreferences: UserAllergenPreferences(
        trackedAllergens: const {'sesam'},
        trackedDietary: const {},
        includeUnknownInMenu: includeUnknownInMenu,
      ),
    );

void main() {
  late _MockUserService userService;
  late _MockHouseholdRosterService roster;
  late _MockHouseholdRepository hhRepo;
  late _Linked linked;
  late HouseholdLinks links;
  late _MockFriendsService friends;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  void useRoster(List<HouseholdRosterMember>? members) {
    when(() => roster.tryGetRoster('hh1')).thenAnswer((_) async => members);
  }

  setUp(() {
    userService = _MockUserService();
    // The signed-in user's settings were read: selleri, outside the floor.
    when(() => userService.lookupUserProfile(_self)).thenAnswer(
      (_) async => ProfileLookup.found(
        UserProfile(
          uid: _self,
          displayName: _self,
          email: '$_self@example.com',
          joinedAt: DateTime(2026, 1, 1),
          lastActiveAt: DateTime(2026, 1, 1),
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'selleri'},
            trackedDietary: {},
          ),
          settingsMerged: true,
        ),
      ),
    );

    hhRepo = _MockHouseholdRepository();
    when(() => hhRepo.getActiveForUser(_self)).thenAnswer(
      (_) async => Household(
        id: 'hh1',
        name: Household.defaultName,
        members: const [],
        createdBy: _self,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );

    roster = _MockHouseholdRosterService();
    useRoster([
      HouseholdRosterMember.fromUser(userId: _self, displayName: 'Jag'),
      _kidDiner(),
    ]);

    // Sharing off: nobody can have shared, which is knowledge, not an outage.
    final flags = _MockFeatureFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);

    friends = _MockFriendsService();
    final categoriesOps = _MockCategoriesOps();
    when(() => friends.categories).thenReturn(categoriesOps);
    when(() => categoriesOps.categoriesList).thenReturn(const []);

    linked = _Linked(
      households: hhRepo,
      roster: roster,
      flags: flags,
      userId: _self,
    );
    links = _links(linked);
    linked.householdService = HouseholdService(
      friendsService: friends,
      userService: userService,
      links: links,
    );

    // BUT-1508: the locator holds unstubbed decoys of every linked type
    // (signed out, no household, no roster), so a resolver that reached past
    // its links would answer null or the cautious floor and fail the tests.
    TestServiceLocator.registerSingleton<UserService>(_MockUserService());
    TestServiceLocator.registerSingleton<PermissionService>(
      _MockPermissionService(),
    );
    TestServiceLocator.registerSingleton<HouseholdRepository>(
      _MockHouseholdRepository(),
    );
    TestServiceLocator.registerSingleton<HouseholdRosterService>(
      _MockHouseholdRosterService(),
    );
    TestServiceLocator.registerSingleton<FeatureFlagService>(
      _MockFeatureFlags(),
    );
    TestServiceLocator.registerSingleton<HouseholdService>(
      _MockHouseholdService(),
    );
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: _self);
  });

  group('no HouseholdService to resolve the adults', () {
    setUp(() => linked.householdService = null);

    test('a present adult gets the floor with UNKNOWN closed, reported '
        'incomplete — never "no allergies"', () async {
      final result = await PresentDinerPrefsResolver(links).resolve([
        _self,
        _kid,
      ]);

      expect(result, isNotNull);
      expect(result!.preferences.trackedAllergens, {..._floor, 'sesam'});
      expect(result.preferences.includeUnknownInMenu, isFalse);
      expect(result.isComplete, isFalse);
    });

    test('an unreadable roster still filters the floor and imposes no '
        'diet', () async {
      useRoster(null);

      final result = await PresentDinerPrefsResolver(links).resolve([_self]);

      expect(result, isNotNull);
      expect(result!.preferences.trackedAllergens, _floor);
      expect(result.preferences.trackedDietary, isEmpty);
      expect(result.preferences.includeUnknownInMenu, isFalse);
      expect(result.isComplete, isFalse);
    });
  });

  test('a meal eaten only by diner profiles is complete, carries their '
      'allergens and reads no account', () async {
    final result = await PresentDinerPrefsResolver(links).resolve([_kid]);

    expect(result, isNotNull);
    expect(result!.preferences.trackedAllergens, {'sesam'});
    expect(result.preferences.includeUnknownInMenu, isTrue);
    expect(result.isComplete, isTrue);
    verifyNever(() => userService.lookupUserProfile(any()));
  });

  test(
    'a child saved by the family screen, which has no switch, keeps the '
    'UNKNOWN hatch open through the derived default: unchecked recipes are '
    'marked, not hidden (Malin 2026-10-30), for children as for adults',
    () async {
      useRoster([
        HouseholdRosterMember.fromUser(userId: _self, displayName: 'Jag'),
        _kidDiner(includeUnknownInMenu: null),
      ]);

      // The child alone, so nothing but the derived default decides the hatch.
      final result = await PresentDinerPrefsResolver(links).resolve([_kid]);

      expect(result, isNotNull);
      expect(result!.preferences.trackedAllergens, {'sesam'});
      expect(result.preferences.includeUnknownInMenu, isTrue);
      expect(result.isComplete, isTrue);
    },
  );

  test('one cautious diner closes the UNKNOWN hatch for the whole '
      'meal', () async {
    useRoster([
      HouseholdRosterMember.fromUser(userId: _self, displayName: 'Jag'),
      _kidDiner(includeUnknownInMenu: false),
    ]);

    final result = await PresentDinerPrefsResolver(links).resolve([
      _self,
      _kid,
    ]);

    expect(result, isNotNull);
    expect(result!.preferences.trackedAllergens, {'selleri', 'sesam'});
    expect(result.preferences.includeUnknownInMenu, isFalse);
    expect(result.isComplete, isTrue);
  });

  group('BUT-2274 the user joined someone else\'s household', () {
    const bertil = 'u-bertil';

    Household household(String id, String createdBy) => Household(
      id: id,
      name: Household.defaultName,
      members: const [],
      createdBy: createdBy,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    setUp(() {
      final joined = household('hh-bertil', bertil);
      when(
        () => hhRepo.getActiveForUser(_self),
      ).thenAnswer((_) async => joined);
      when(
        () => hhRepo.getForUser(_self),
      ).thenAnswer(
        (_) async => [
          joined,
          household('hh1', _self),
          // Joined but not created by her, and not the active one.
          household('hh-other', 'u-other'),
        ],
      );
      when(() => roster.tryGetRoster('hh-bertil')).thenAnswer(
        (_) async => [
          HouseholdRosterMember.fromUser(userId: bertil, displayName: 'Bertil'),
          HouseholdRosterMember.fromUser(userId: _self, displayName: 'Jag'),
        ],
      );
    });

    test('her own child, ticked as eating, brings their allergies', () async {
      final result = await PresentDinerPrefsResolver(links).resolve([_kid]);

      expect(result, isNotNull);
      expect(result!.preferences.trackedAllergens, {'sesam'});
      expect(result.isComplete, isTrue);
      verifyNever(() => roster.tryGetRoster('hh-other'));
    });
  });
  test('an unreadable roster still counts a joined household with no group '
      'marked on this device (BUT-2858)', () async {
    const partner = 'u-partner';
    final home = Household(
      id: 'hh1',
      name: Household.defaultName,
      members: [
        for (final uid in const [_self, partner])
          HouseholdMember(
            userId: uid,
            permission: SharedListPermission.view,
            addedAt: DateTime(2026),
          ),
      ],
      createdBy: _self,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    when(() => hhRepo.getActiveForUser(_self)).thenAnswer((_) async => home);
    when(() => hhRepo.getForUser(_self)).thenAnswer((_) async => [home]);
    // Fisk is outside the floor: only the partner's own list can bring it.
    when(() => userService.lookupUserProfile(partner)).thenAnswer(
      (_) async => ProfileLookup.found(
        UserProfile(
          uid: partner,
          displayName: partner,
          email: '$partner@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'fisk'},
            trackedDietary: {},
          ),
        ),
      ),
    );
    useRoster(null);
    when(() => friends.groupsKnown).thenReturn(true);
    // Sharing on, as by default: off, no household is looked up at all.
    when(() => linked.flags!.isEnabled(any())).thenReturn(true);

    final result = await PresentDinerPrefsResolver(links).resolve([_self]);

    expect(result!.preferences.trackedAllergens, contains('fisk'));
    expect(result.isComplete, isFalse);
  });

  group('resolveAllExcept (BUT-2362)', () {
    late PresentDinerPrefsResolver resolver;
    setUp(() => resolver = PresentDinerPrefsResolver(links));

    test('the child marked away takes their allergens with them', () async {
      final result = await resolver.resolveAllExcept({_kid});

      expect(result, isNotNull);
      expect(result!.trackedAllergens, {'selleri'});
    });

    test('with nobody away it is the whole household', () async {
      final result = await resolver.resolveAllExcept(const {});

      expect(result!.trackedAllergens, {'selleri', 'sesam'});
    });

    test('a member on no list, like a child added after the week was '
        'planned, counts as home', () async {
      useRoster([
        HouseholdRosterMember.fromUser(userId: _self, displayName: 'Jag'),
        _kidDiner(),
        const HouseholdRosterMember(
          memberId: 'm-new',
          type: HouseholdMemberType.profile,
          displayName: 'New',
          isMinor: true,
          allergenPreferences: UserAllergenPreferences(
            trackedAllergens: {'fisk'},
            trackedDietary: {},
          ),
        ),
      ]);

      final result = await resolver.resolveAllExcept({_kid});

      expect(result!.trackedAllergens, {'selleri', 'fisk'});
    });

    test(
      'a household account missing from the roster is still counted',
      () async {
        final result = await resolver.resolveAllExcept(
          {_kid},
          householdAccountIds: ['u-friend'],
        );

        // Either the friend's allergens are in, or the answer is unknown and
        // the caller filters for the whole household: never selleri alone.
        expect(result?.trackedAllergens, isNot({'selleri'}));
      },
    );

    test('an unreadable roster gives no answer', () async {
      useRoster(null);
      expect(await resolver.resolveAllExcept({_kid}), isNull);
    });

    test('everyone away gives no answer', () async {
      expect(await resolver.resolveAllExcept({_self, _kid}), isNull);
    });

    test('without a HouseholdService there is no answer', () async {
      linked.householdService = null;
      expect(await resolver.resolveAllExcept({_kid}), isNull);
    });
  });
}
