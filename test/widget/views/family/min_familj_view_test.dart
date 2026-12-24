/// "Min familj" shows account holders and family members in two sections but
/// tells people apart across both: two people who would otherwise share
/// initials get different avatars even when one is an account and the other a
/// family member. Drives the real view and ViewModel; only the repositories
/// and the roster service behind them are stubbed.
library;

import 'package:flutter/widgets.dart' show UniqueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/family/household_recipe_share_section.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/views/family/min_familj_view.dart';
import 'package:butlery/widgets/family/leave_household_row.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/home_household_fixtures.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _MockRoster extends Mock implements HouseholdRosterService {}

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockProfile extends Mock implements OwnProfileReader {}

class _MockDinerRepo extends Mock implements DinerProfileRepository {}

/// "Mitt hem" is built with the view; with no households read it draws nothing.
void _registerHomeRowDeps({bool withReader = true}) {
  final service = MockHouseholdService();
  when(() => service.householdsForCurrentUser()).thenAnswer((_) async => null);
  when(() => service.hasHousehold).thenReturn(false);
  TestServiceLocator.registerSingleton<HouseholdService>(service);
  TestServiceLocator.registerSingleton<OwnProfileEditor>(
    MockOwnProfileEditor(),
  );
  if (withReader) {
    TestServiceLocator.registerSingleton<OwnProfileReader>(
      MockOwnProfileReader(),
    );
  }
}

void main() {
  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  testWidgets('an account and a family member with the same initials get '
      'different avatars', (tester) async {
    final roster = _MockRoster();
    when(() => roster.getRoster(any())).thenAnswer(
      (_) async => [
        HouseholdRosterMember.fromUser(userId: 'u1', displayName: 'Test 16'),
      ],
    );
    final dinerRepo = _MockDinerRepo();
    when(() => dinerRepo.getByHousehold(any())).thenAnswer(
      (_) async => [
        DinerProfile.create(
          householdId: 'hh-1',
          name: 'Test 17',
          ageBand: DinerAgeBand.child,
          createdBy: 'u1',
        ),
      ],
    );
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    _registerHomeRowDeps();

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MinFamiljView(),
      ),
    );
    await tester.pumpAndSettle();

    // Account row and family row each show their own distinct chip.
    expect(find.text('Test 16'), findsOneWidget);
    expect(find.text('Test 17'), findsOneWidget);
    expect(find.text('T6'), findsOneWidget);
    expect(find.text('T7'), findsOneWidget);
    expect(find.text('T1'), findsNothing);
  });

  testWidgets('only the signed-in account is marked "Du"', (tester) async {
    final roster = _MockRoster();
    when(() => roster.getRoster(any())).thenAnswer(
      (_) async => [
        HouseholdRosterMember.fromUser(userId: 'u1', displayName: 'Malin'),
        HouseholdRosterMember.fromUser(userId: 'u2', displayName: 'Johan'),
      ],
    );
    final dinerRepo = _MockDinerRepo();
    when(() => dinerRepo.getByHousehold(any())).thenAnswer((_) async => []);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    _registerHomeRowDeps();
    TestServiceLocator.registerSingleton<PermissionService>(
      MockFactory.createPermissionService(currentUserId: 'u2'),
    );

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MinFamiljView(),
      ),
    );
    await tester.pumpAndSettle();

    final johanRow = find.ancestor(
      of: find.text('Johan'),
      matching: find.byType(FamilyAccountRow),
    );
    final malinRow = find.ancestor(
      of: find.text('Malin'),
      matching: find.byType(FamilyAccountRow),
    );
    expect(tester.widget<FamilyAccountRow>(johanRow).isCurrentUser, isTrue);
    expect(tester.widget<FamilyAccountRow>(malinRow).isCurrentUser, isFalse);
    expect(
      find.descendant(of: johanRow, matching: find.textContaining('Du')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: malinRow, matching: find.textContaining('Du')),
      findsNothing,
    );
  });

  testWidgets('Back is named after where the caller says it leads', (
    tester,
  ) async {
    final roster = _MockRoster();
    when(() => roster.getRoster(any())).thenAnswer((_) async => []);
    final dinerRepo = _MockDinerRepo();
    when(() => dinerRepo.getByHousehold(any())).thenAnswer((_) async => []);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    _registerHomeRowDeps();

    Future<ButleryTopBar> bar(String? backTo) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: MinFamiljView(key: UniqueKey(), backTo: backTo),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<ButleryTopBar>(find.byType(ButleryTopBar));
    }

    // Another group's name, so the label cannot come from a fixed string.
    expect((await bar('Fredagsmiddag')).backTo, 'Fredagsmiddag');
    expect((await bar(null)).backTo, isNull);
  });

  testWidgets('Mitt hushåll shows "Mitt hem" with the current home when the '
      'person is in two households', (tester) async {
    final roster = _MockRoster();
    when(() => roster.getRoster(any())).thenAnswer((_) async => []);
    final dinerRepo = _MockDinerRepo();
    when(() => dinerRepo.getByHousehold(any())).thenAnswer((_) async => []);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    _registerHomeRowDeps();
    final service = TestServiceLocator.get<HouseholdService>();
    when(() => service.householdsForCurrentUser()).thenAnswer(
      (_) async => [
        homeTestHousehold('a', 'Hemma hos oss', sharedWeek: true),
        homeTestHousehold('b', 'Pappas hus'),
      ],
    );
    final reader = TestServiceLocator.get<OwnProfileReader>();
    when(
      () => reader.currentUserProfile,
    ).thenReturn(MockFactory.createUserProfile(userId: homeTestUid));

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MinFamiljView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mitt hem'), findsWidgets);
    expect(find.text('Hemma hos oss'), findsOneWidget);
  });

  for (final (name, sourceGroupId, ownerId, memberIds, shown) in [
    ('a group and two accounts', 'g1', 'u1', ['u1', 'u2'], true),
    ('no group', null, null, ['u1', 'u2'], false),
    ('a link another person wrote', 'g1', 'u2', ['u1', 'u2'], false),
    ('one account', 'g1', 'u1', ['u1'], false),
  ]) {
    testWidgets('"Lämna hushållet" in a household with $name: '
        '${shown ? 'last on the page' : 'not there'} (H-66)', (tester) async {
      final roster = _MockRoster();
      when(() => roster.getRoster(any())).thenAnswer(
        (_) async => [
          for (final id in memberIds)
            HouseholdRosterMember.fromUser(userId: id, displayName: id),
        ],
      );
      final dinerRepo = _MockDinerRepo();
      when(() => dinerRepo.getByHousehold(any())).thenAnswer((_) async => []);
      final households = _MockHouseholds();
      when(() => households.ensureForUser(any())).thenAnswer(
        (_) async => Household(
          id: 'h1',
          name: 'Vi',
          members: [
            for (final id in memberIds)
              HouseholdMember(
                userId: id,
                permission: SharedListPermission.edit,
                addedAt: DateTime(2026),
              ),
          ],
          createdBy: 'u1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          sourceGroupId: sourceGroupId,
          sourceGroupOwnerId: ownerId,
        ),
      );
      TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
      TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
      _registerHomeRowDeps(withReader: false);
      TestServiceLocator.registerSingleton<HouseholdRepository>(households);

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const MinFamiljView(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Lämna hushållet', skipOffstage: false),
        shown ? findsOneWidget : findsNothing,
      );
      if (shown) {
        final row = tester.widget<LeaveHouseholdRow>(
          find.byType(LeaveHouseholdRow, skipOffstage: false),
        );
        expect(row.groupId, 'g1', reason: 'the group, not the household');
      }
    });
  }

  testWidgets('Mitt hushåll offers recipe sharing to an adult who plans in a '
      'household week', (tester) async {
    final roster = _MockRoster();
    when(() => roster.getRoster(any())).thenAnswer((_) async => []);
    final dinerRepo = _MockDinerRepo();
    when(() => dinerRepo.getByHousehold(any())).thenAnswer((_) async => []);
    final households = _MockHouseholds();
    final household = Household(
      id: 'h1',
      name: 'Vi',
      members: [
        HouseholdMember(
          userId: 'u1',
          permission: SharedListPermission.edit,
          addedAt: DateTime(2026),
        ),
      ],
      createdBy: 'u1',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    when(() => households.read('h1')).thenAnswer((_) async => household);
    when(
      () => households.ensureForUser(any()),
    ).thenAnswer((_) async => household);
    final profile = _MockProfile();
    when(
      () => profile.currentUserProfile,
    ).thenReturn(MockFactory.createUserProfile(userId: 'u1'));
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    _registerHomeRowDeps(withReader: false);
    TestServiceLocator.registerSingleton<HouseholdRepository>(households);
    TestServiceLocator.registerSingleton<OwnProfileReader>(profile);
    TestServiceLocator.registerSingleton<HouseholdWeekScope>(
      HouseholdWeekScope(enabled: () => true, resolve: (_) async => 'h1'),
    );

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MinFamiljView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HouseholdRecipeShareSection), findsOneWidget);
    expect(
      find.text('Dela mina recept med hushållet'),
      findsNothing,
      reason: 'the switch is behind the fold until it is opened',
    );
    await tester.tap(find.text('Dina recept'));
    await tester.pumpAndSettle();
    expect(find.text('Dela mina recept med hushållet'), findsOneWidget);
  });
}
