/// A deleted diner leaves "Vilka äter?" and the lunchbox sheet without the
/// week menu being built again (BUT-2729), in the three places the roster is
/// kept: the top row, the calendar and the trips laid over the week.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_sheet.dart';
import 'package:butlery/widgets/menu/calendar/read_household_roster.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

class _Households extends Mock implements HouseholdRepository {}

class _Rosters extends Mock implements HouseholdRosterService {}

class _Permission extends Mock implements PermissionService {}

class _Trips implements HouseholdTripRepository {
  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async => [
    HouseholdTrip(
      uid: 'erik',
      from: DateTime(2026, 12, 10),
      to: DateTime(2026, 12, 10),
    ),
  ];

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

HouseholdRosterMember _user(String id, String name) =>
    HouseholdRosterMember.fromUser(userId: id, displayName: name);

final _malin = _user('me', 'Malin');
final _erik = _user('erik', 'Erik');
final _elsa = HouseholdRosterMember.fromDinerProfile(
  DinerProfile.create(
    householdId: 'hh1',
    name: 'Elsa',
    ageBand: DinerAgeBand.child,
    createdBy: 'me',
  ),
);

void main() {
  late List<HouseholdRosterMember>? answer;
  late StreamController<void> diners;

  setUpAll(() => registerFallbackValue(hhMonday));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    answer = [_malin, _erik, _elsa];
    diners = StreamController<void>.broadcast();
    addTearDown(diners.close);
  });

  Future<void> onWeek(
    WidgetTester tester,
    Future<void> Function(HouseholdWeekRig rig) body, {
    Future<List<HouseholdRosterMember>?> Function()? loadRoster,
  }) => withClock(Clock.fixed(hhNow), () async {
    final rig = await pumpHouseholdCalendar(
      tester,
      hhWeek(
        [hhDish('a', DayOfWeek.wed, 'Pasta')],
        lunchboxes: {
          BoxSlots.lunch(DayOfWeek.thu): const Lunchbox(
            source: LunchboxSource.prepDay,
            recipeId: 'r-soppa',
            recipeTitle: 'Soppa',
          ),
        },
      ),
      loadRoster: loadRoster ?? () async => answer,
      dinersChanged: diners.stream,
      trips: HouseholdTripService(
        repository: _Trips(),
        currentUserId: () => 'me',
      ),
    );
    await body(rig);
    await hhLeave(tester);
  });

  Future<void> openEaters(WidgetTester tester) async {
    await tester.tap(find.text('Pasta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vilka äter?'));
    await tester.pumpAndSettle();
  }

  Set<String> travellers(HouseholdWeekRig rig) => rig.vm.tripOverlay
      .travellersOn(rig.vm.plan, DayOfWeek.thu, MealSlot.middag);

  testWidgets('one gone since the week opened is not a choice, in all three '
      'places', (tester) async {
    await onWeek(tester, (rig) async {
      expect(rig.household.memberNames, ['Malin', 'Erik', 'Elsa']);
      await rig.vm.refreshTrips();
      expect(travellers(rig), {'erik'}, reason: 'premise');

      answer = [_malin, _elsa];
      await openEaters(tester);

      expect(find.text('Elsa'), findsOneWidget);
      expect(find.text('Erik'), findsNothing);
      expect(rig.household.memberNames, ['Malin', 'Elsa']);
      expect(travellers(rig), isEmpty);
    });
  });

  testWidgets('a failed read keeps everyone', (tester) async {
    await onWeek(tester, (rig) async {
      answer = null;
      await openEaters(tester);
      for (final name in ['Malin', 'Erik', 'Elsa']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(rig.household.memberNames, ['Malin', 'Erik', 'Elsa']);
      expect(travellers(rig), {'erik'});
    });
  });

  testWidgets('a read that does not answer opens the sheet on those known', (
    tester,
  ) async {
    var reads = 0;
    await onWeek(
      tester,
      (rig) async {
        await tester.tap(find.text('Pasta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vilka äter?'));
        await tester.pump(rosterPatience);
        await tester.pumpAndSettle();
        expect(reads, 2);
        expect(find.text('Elsa'), findsOneWidget);
      },
      loadRoster: () => ++reads == 1
          ? Future.value(answer)
          : Completer<List<HouseholdRosterMember>?>().future,
    );
  });

  testWidgets('a diner deleted in Mitt hushåll leaves at once', (tester) async {
    await onWeek(tester, (rig) async {
      answer = [_malin, _erik];
      diners.add(null);
      await tester.pumpAndSettle();
      expect(rig.household.memberNames, ['Malin', 'Erik']);

      // Nothing more to read for the sheet: the calendar already knows.
      answer = null;
      await openEaters(tester);
      expect(find.text('Elsa'), findsNothing);
      expect(find.text('Erik'), findsOneWidget);
    });
  });

  testWidgets('the lunchbox sheet lists those there now', (tester) async {
    await onWeek(tester, (rig) async {
      answer = [_malin, _erik];
      when(() => rig.recipes.recipes).thenReturn(const []);
      await tester.tap(find.text('Soppa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ändra lådan'));
      await tester.pumpAndSettle();
      expect(find.byType(LunchboxSheet), findsOneWidget);
      expect(find.text('Erik'), findsOneWidget);
      expect(find.text('Elsa'), findsNothing);
    });
  });

  group('readHouseholdRoster', () {
    late _Rosters rosters;

    setUp(() async {
      await BaseUnitTest.setupUnitWithProductionLocator();
      Household hh(String id, String createdBy) => Household(
        id: id,
        name: Household.defaultName,
        members: const [],
        createdBy: createdBy,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final households = _Households();
      when(
        () => households.getActiveForUser('me'),
      ).thenAnswer((_) async => hh('joined', 'erik'));
      when(
        () => households.getForUser('me'),
      ).thenAnswer((_) async => [hh('joined', 'erik'), hh('own', 'me')]);
      final permission = _Permission();
      when(() => permission.currentUserId).thenReturn('me');
      rosters = _Rosters();
      when(
        () => rosters.tryGetRoster('joined'),
      ).thenAnswer((_) async => [_erik, _malin]);
      TestServiceLocator.registerSingleton<HouseholdRepository>(households);
      TestServiceLocator.registerSingleton<PermissionService>(permission);
      TestServiceLocator.registerSingleton<HouseholdRosterService>(rosters);
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      prod_di.ServiceLocator.reset();
    });

    test('both households read: everyone', () async {
      when(
        () => rosters.tryGetRoster('own'),
      ).thenAnswer((_) async => [_malin, _elsa]);
      expect(await readHouseholdRoster(), [_erik, _malin, _elsa]);
    });

    test('the week menu\'s view model reads again when this device saves or '
        'deletes a diner', () async {
      final changed = StreamController<void>.broadcast();
      addTearDown(changed.close);
      when(() => rosters.dinersChanged).thenAnswer((_) => changed.stream);
      var own = [_malin, _elsa];
      when(() => rosters.tryGetRoster('own')).thenAnswer((_) async => own);
      final household = createHouseholdWeekViewModel();
      addTearDown(household.dispose);
      await household.sharedRoster();
      expect(household.memberNames, ['Erik', 'Malin', 'Elsa']);

      own = [_malin];
      changed.add(null);
      await pumpEventQueue();

      expect(household.memberNames, ['Erik', 'Malin']);
    });

    test('one household unread: nothing, never a part of it', () async {
      when(() => rosters.tryGetRoster('own')).thenAnswer((_) async => null);
      expect(await readHouseholdRoster(), isNull);
    });
  });
}
