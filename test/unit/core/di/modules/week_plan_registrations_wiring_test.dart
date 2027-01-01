/// BUT-2561: `WeekPlanRegistrations` binds the household-week scope to the
/// feature flag, the household store's lookup and start, and the signed-in
/// account's age. The resolver suite injects its own lambdas, so only these
/// tests see whether the container binds the right ones.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/week_plan_registrations.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockUserService extends Mock implements UserService {}

class _SignedIn extends Mock implements AuthRepository {
  @override
  String? get currentUserId => 'u1';
}

class _FakeOwnWeeksStore extends Fake
    implements FirebaseWeeklyMenuPlanRepository {}

/// Answers the lookup with a household, and records what it was asked.
class _FakeHouseholdWeeks extends Fake
    implements FirebaseHouseholdWeekPlanRepository {
  _FakeHouseholdWeeks({required this.started});

  final bool started;
  final List<String> looked = [];
  final List<String> startedFor = [];

  @override
  Future<HouseholdWeekOwner?> householdWeekOwner(String userId) async {
    looked.add(userId);
    return (householdId: 'hh-from-lookup', started: started);
  }

  @override
  Future<void> startHouseholdWeek(String householdId) async {
    startedFor.add(householdId);
  }
}

/// No household week applies to the person: the lookup answers null.
class _NoHouseholdWeeks extends Fake
    implements FirebaseHouseholdWeekPlanRepository {
  @override
  Future<HouseholdWeekOwner?> householdWeekOwner(String userId) async => null;
}

class _UnusedTrips extends Fake implements HouseholdTripRepository {}

/// Counts the drops of the own trip's device copy.
class _RecordingTrips extends HouseholdTripService {
  _RecordingTrips()
    : super(repository: _UnusedTrips(), currentUserId: () => 'u1');

  int forgotten = 0;

  @override
  void forgetHousehold() => forgotten++;
}

void main() {
  late GetIt container;
  late _MockFlags flags;
  late _MockUserService users;

  setUp(() {
    container = GetIt.asNewInstance();
    flags = _MockFlags();
    users = _MockUserService();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(() => users.currentUserProfile).thenReturn(null);
    container
      ..registerSingleton<FeatureFlagService>(flags)
      ..registerSingleton<UserService>(users)
      ..registerSingleton<AuthRepository>(_SignedIn());
    // The production role binding, so the scope reads the profile the way
    // the app does.
    registerUserServiceRoles(container);
    // The real stores need Firebase; the scope only needs the household one.
    WeekPlanRegistrations.register(container);
  });

  tearDown(() => container.reset());

  _FakeHouseholdWeeks useStore({required bool started}) {
    final store = _FakeHouseholdWeeks(started: started);
    container
      ..unregister<FirebaseHouseholdWeekPlanRepository>()
      ..registerSingleton<FirebaseHouseholdWeekPlanRepository>(store);
    return store;
  }

  UserProfile profile({int? birthYear, bool isMinor = false}) => UserProfile(
    uid: 'u1',
    displayName: 'Anna',
    email: 'a@example.com',
    joinedAt: DateTime(2020),
    lastActiveAt: DateTime(2020),
    birthYear: birthYear,
    isMinor: isMinor,
  );

  void flagOn() => when(
    () => flags.isEnabled(FeatureFlags.enableHouseholdWeek),
  ).thenReturn(true);

  Future<String?> householdFor() =>
      container<HouseholdWeekScope>().householdIdFor('u1');

  test('with the household-week flag off the scope answers null without '
      'looking anything up', () async {
    final store = useStore(started: false);
    when(() => users.currentUserProfile).thenReturn(profile());

    expect(await householdFor(), isNull);
    expect(store.looked, isEmpty);
    expect(store.startedFor, isEmpty);
  });

  test('the flag is read when asked, not when the scope was built', () async {
    final store = useStore(started: true);
    final scope = container<HouseholdWeekScope>();
    flagOn();

    expect(await scope.householdIdFor('u1'), 'hh-from-lookup');
    expect(store.looked, ['u1']);
  });

  test('an adult on a household not yet started starts it with the id the '
      'lookup returned', () async {
    flagOn();
    final store = useStore(started: false);
    when(() => users.currentUserProfile).thenReturn(profile());

    expect(await householdFor(), 'hh-from-lookup');
    expect(store.looked, ['u1']);
    expect(store.startedFor, ['hh-from-lookup']);
  });

  test('a household already started is not started again', () async {
    flagOn();
    final store = useStore(started: true);
    when(() => users.currentUserProfile).thenReturn(profile());

    expect(await householdFor(), 'hh-from-lookup');
    expect(store.startedFor, isEmpty);
  });

  test('a teen (isMinor, no birth year) never starts the week but still '
      'gets the household', () async {
    flagOn();
    final store = useStore(started: false);
    when(() => users.currentUserProfile).thenReturn(profile(isMinor: true));

    expect(await householdFor(), 'hh-from-lookup');
    expect(store.startedFor, isEmpty);
  });

  test('the birth year decides over isMinor, as the rules do: a 16-year-old '
      'with isMinor false does not start it', () async {
    await withClock(Clock.fixed(DateTime(2026, 12, 7)), () async {
      flagOn();
      final store = useStore(started: false);
      when(
        () => users.currentUserProfile,
      ).thenReturn(profile(birthYear: 2010, isMinor: false));

      expect(await householdFor(), 'hh-from-lookup');
      expect(store.startedFor, isEmpty);
    });
  });

  test('with no profile loaded the week is not started', () async {
    flagOn();
    final store = useStore(started: false);

    expect(await householdFor(), 'hh-from-lookup');
    expect(store.startedFor, isEmpty);
  });

  // Hushållet del 5b: the scope's answer is where the app learns that no
  // household week applies any more, and the own trip's copy goes with it.
  _RecordingTrips useTrips() {
    final trips = _RecordingTrips();
    container
      ..unregister<HouseholdTripService>()
      ..registerSingleton<HouseholdTripService>(trips);
    return trips;
  }

  test('no household week for the person drops the own trip copy', () async {
    flagOn();
    container
      ..unregister<FirebaseHouseholdWeekPlanRepository>()
      ..registerSingleton<FirebaseHouseholdWeekPlanRepository>(
        _NoHouseholdWeeks(),
      );
    final trips = useTrips();

    expect(await householdFor(), isNull);
    expect(trips.forgotten, 1);
  });

  test('a household week keeps the own trip copy', () async {
    flagOn();
    useStore(started: true);
    final trips = useTrips();

    expect(await householdFor(), 'hh-from-lookup');
    expect(trips.forgotten, 0);
  });

  test('with the flag off nothing is looked up and the copy stays', () async {
    final store = useStore(started: true);
    final trips = useTrips();

    expect(await householdFor(), isNull);
    expect(store.looked, isEmpty);
    expect(trips.forgotten, 0);
  });

  test('the own-weeks reader is the person\'s own store', () {
    final store = _FakeOwnWeeksStore();
    container
      ..unregister<FirebaseWeeklyMenuPlanRepository>()
      ..registerSingleton<FirebaseWeeklyMenuPlanRepository>(store);

    final reader = container<OwnUpcomingWeeksReader>();

    expect(identical(reader, store), isTrue);
  });
}
