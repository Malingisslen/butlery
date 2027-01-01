/// BUT-2561 del 5c: the DI wiring of "Mitt hem". Both household repositories
/// are built with the profile's choice (`homeHouseholdFromProfile`), and the
/// scope sync registered for the signed-in scope drops both household scopes
/// when the profile's home changes. The repository and scope suites inject
/// their own lambdas, so only these tests see what the container binds.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/home_household_from_locator.dart';
import 'package:butlery/core/di/modules/pantry_module.dart';
import 'package:butlery/core/di/modules/social_module.dart';
import 'package:butlery/core/di/modules/week_plan_registrations.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/home_household_scope_sync.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockAuth extends Mock implements AuthRepository {}

class _MockHouseholds extends Mock implements OwnHouseholds {}

class _MockAudit extends Mock implements FirebaseAuditRepository {}

class _Households extends Mock implements HouseholdRepository {}

class _SignedIn extends Mock implements AuthRepository {
  @override
  String? get currentUserId => 'u1';
}

/// In no household, until the connection goes.
class _Weeks extends Fake implements FirebaseHouseholdWeekPlanRepository {
  bool offline = false;

  @override
  Future<HouseholdWeekOwner?> householdWeekOwner(String userId) async =>
      offline ? throw const HouseholdWeekScopeUnknownException() : null;
}

/// A profile reader whose notifications are real, as UserService's are.
class _Profiles extends ChangeNotifier implements OwnProfileReader {
  UserProfile? profile;

  void load(UserProfile? value) {
    profile = value;
    notifyListeners();
  }

  @override
  UserProfile? get currentUserProfile => profile;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserProfile _profile(String uid, {String? home}) => UserProfile(
  uid: uid,
  displayName: 'Anna',
  email: 'a@example.com',
  joinedAt: DateTime(2020),
  lastActiveAt: DateTime(2020),
  homeHouseholdId: home,
);

void main() {
  late GetIt container;
  late _Profiles profiles;

  setUpAll(() async {
    // The repositories reach `FirebaseFirestore.instance` when built; nothing
    // here reads or writes through it.
    TestWidgetsFlutterBinding.ensureInitialized();
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  setUp(() {
    container = GetIt.asNewInstance();
    profiles = _Profiles();
    container.registerSingleton<OwnProfileReader>(profiles);
  });

  tearDown(() => container.reset());

  group('homeHouseholdFromProfile', () {
    test('answers the profile\'s home for the profile\'s own uid', () {
      profiles.profile = _profile('u1', home: 'hh-1');
      expect(homeHouseholdFromProfile(container)('u1'), 'hh-1');
    });

    test('answers null for any other uid', () {
      profiles.profile = _profile('u1', home: 'hh-1');
      expect(homeHouseholdFromProfile(container)('u2'), isNull);
    });

    test('answers null before the profile loads, and follows it after', () {
      final lookup = homeHouseholdFromProfile(container);
      expect(lookup('u1'), isNull);
      profiles.profile = _profile('u1', home: 'hh-2');
      expect(lookup('u1'), 'hh-2');
    });

    test('answers null with no profile reader registered', () {
      container.unregister<OwnProfileReader>();
      expect(homeHouseholdFromProfile(container)('u1'), isNull);
    });
  });

  group('the repositories are built with the profile\'s home', () {
    setUp(() {
      final flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(false);
      container
        ..registerSingleton<FeatureFlagService>(flags)
        ..registerSingleton<AuthRepository>(_MockAuth())
        ..registerSingleton<FirebaseAuditRepository>(_MockAudit());
      profiles.profile = _profile('u1', home: 'hh-home');
    });

    test('the household week store (WeekPlanRegistrations)', () {
      WeekPlanRegistrations.register(container);

      final store = container<FirebaseHouseholdWeekPlanRepository>();

      expect(store.homeHouseholdFor('u1'), 'hh-home');
      expect(store.homeHouseholdFor('u2'), isNull);
    });

    test('the household repository (SocialModule user scope)', () async {
      await SocialModule().configureUserScope(container);

      final repo =
          container<HouseholdRepository>() as FirebaseHouseholdRepository;

      expect(repo.homeHouseholdFor('u1'), 'hh-home');
      expect(repo.homeHouseholdFor('u2'), isNull);
    });
  });

  group('the signed-in scope', () {
    test('PantryModule registers the scope sync', () async {
      await PantryModule().configureUserScope(container);

      expect(container.isRegistered<HomeHouseholdScopeSync>(), isTrue);
    });
  });

  group('"no household" is remembered for an offline start (BUT-2840)', () {
    late _MockFlags flags;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(true);
    });

    test('by the week scope WeekPlanRegistrations builds', () async {
      container
        ..registerSingleton<FeatureFlagService>(flags)
        ..registerSingleton<AuthRepository>(_SignedIn())
        ..registerSingleton<FirebaseAuditRepository>(_MockAudit());
      WeekPlanRegistrations.register(container);
      final weeks = _Weeks();
      container
        ..unregister<FirebaseHouseholdWeekPlanRepository>()
        ..registerSingleton<FirebaseHouseholdWeekPlanRepository>(weeks);
      final scope = container<HouseholdWeekScope>();
      await scope.householdIdFor('u1');
      await pumpEventQueue();

      weeks.offline = true;
      // As at a start: the kept answer is gone, the membership is the same.
      scope.invalidate(membershipMayHaveChanged: false);

      expect(await scope.householdIdFor('u1'), isNull);
    });

    test('by the pantry scope PantryModule builds', () async {
      GetIt.instance
        ..registerSingleton<FeatureFlagService>(flags)
        ..registerSingleton<AuthRepository>(_SignedIn());
      addTearDown(GetIt.instance.reset);
      await PantryModule().configureUserScope(container);
      final households = _Households();
      container.registerSingleton<HouseholdRepository>(households);
      when(
        () => households.shareStanding('u1'),
      ).thenAnswer((_) async => null);
      final scope = container<HouseholdPantryScope>();
      await scope.householdIdFor('u1');
      await pumpEventQueue();

      when(() => households.shareStanding('u1')).thenAnswer(
        (_) async => throw const HouseholdShareStandingUnknownException(),
      );
      // The start's own profile load, with a home chosen.
      profiles.load(_profile('u1', home: 'hh-left'));

      expect(await scope.householdIdFor('u1'), isNull);
    });
  });

  group('registerHomeHouseholdScopeSync', () {
    late int weekResolves;
    late int pantryReads;

    setUp(() {
      weekResolves = 0;
      pantryReads = 0;
      container
        ..registerSingleton<HouseholdWeekScope>(
          HouseholdWeekScope(
            enabled: () => true,
            resolve: (_) async {
              weekResolves++;
              return 'hh-$weekResolves';
            },
          ),
        )
        ..registerSingleton<HouseholdPantryScope>(
          HouseholdPantryScope(
            weekEnabled: () => true,
            listEnabled: () => true,
            standing: (_) async {
              pantryReads++;
              return null;
            },
          ),
        );
    });

    Future<void> askBoth() async {
      await container<HouseholdWeekScope>().householdIdFor('u1');
      await container<HouseholdPantryScope>().standingFor('u1');
    }

    test('a home arriving with the profile load drops both scopes', () async {
      registerHomeHouseholdScopeSync(container);
      await askBoth();
      await askBoth();
      expect((weekResolves, pantryReads), (1, 1));

      profiles.load(_profile('u1', home: 'hh-home'));
      await askBoth();

      expect((weekResolves, pantryReads), (2, 2));
    });

    test('the household answers follow a new home too', () {
      final households = _MockHouseholds();
      container.registerSingleton<OwnHouseholds>(households);
      registerHomeHouseholdScopeSync(container);
      verifyNever(households.homeHouseholdChanged);

      profiles.load(_profile('u1', home: 'hh-home'));

      verify(households.homeHouseholdChanged).called(1);
    });

    test('a profile load without a home keeps what they hold', () async {
      registerHomeHouseholdScopeSync(container);
      await askBoth();

      profiles.load(_profile('u1'));
      await askBoth();

      expect((weekResolves, pantryReads), (1, 1));
    });

    test('it is registered at once and disposed with its scope', () async {
      registerHomeHouseholdScopeSync(container);
      expect(container.isRegistered<HomeHouseholdScopeSync>(), isTrue);
      await askBoth();

      // The dispose it was registered with runs, as when the scope drops.
      await container.unregister<HomeHouseholdScopeSync>();
      profiles.load(_profile('u1', home: 'hh-home'));
      await askBoth();

      expect((weekResolves, pantryReads), (1, 1));
    });
  });
}
