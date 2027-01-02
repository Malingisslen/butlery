// BUT-2764: what the household switch asks and tells an owner under 18, and
// what it shows when the change is not saved.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/group_invitation.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/group_shared_content_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/social/group_detail_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/child_warning_fixture.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../helpers/view_test_helpers.dart';

class _OwnerPermissionService extends FakePermissionService {
  @override
  bool canInviteToGroup(String groupId) => true;

  @override
  bool isOwner(String ownerId) => ownerId == currentUserId;
}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockSharedContent extends Mock implements GroupSharedContentService {}

FriendCategory _group(
  String id, {
  required bool isHousehold,
  List<String> members = const ['me', 'erik'],
  String ownerId = 'me',
}) => FriendCategory(
  id: id,
  ownerId: ownerId,
  name: 'Hemma',
  friendUserIds: members,
  isHousehold: isHousehold,
);

void main() {
  final sv = AppLocalizationsSv();
  late MockUnifiedFriendsService friends;
  late MockFriendsCategoriesOperations categories;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    friends = MockUnifiedFriendsService();
    categories = MockFriendsCategoriesOperations();
    friends.setFriendsState(categories: categories);
    when(() => friends.refresh()).thenAnswer((_) async {});
    when(
      () => friends.sentInvitations,
    ).thenReturn(const <GroupInvitation>[]);
    when(
      () => categories.toggleHousehold(any(), any()),
    ).thenAnswer((_) async => HouseholdChange.saved);
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    final shared = _MockSharedContent();
    when(
      () => shared.streamSharedRecipes(any()),
    ).thenAnswer((_) => Stream.value(const []));
    when(
      () => shared.streamSharedMenus(any()),
    ).thenAnswer((_) => Stream.value(const []));
    TestServiceLocator.registerMock<UnifiedFriendsService>(friends);
    TestServiceLocator.registerMock<FriendsActions>(friends);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<UserService>(MockUserService());
    TestServiceLocator.registerMock<GroupSharedContentService>(shared);
    TestServiceLocator.registerMock<PermissionService>(
      _OwnerPermissionService()..setPermissionState(currentUserId: 'me'),
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  /// Opens group 'g1' and taps its household switch.
  Future<ChildWarningFixture> flip(
    WidgetTester tester, {
    required bool isHousehold,
    bool adult = false,
    bool loaded = true,
    List<String> members = const ['me', 'erik'],
    List<FriendCategory> others = const [],
  }) async {
    final group = _group('g1', isHousehold: isHousehold, members: members);
    when(() => friends.getCategoryById('g1')).thenReturn(group);
    when(() => categories.categoriesList).thenReturn([group, ...others]);
    final fixture = ChildWarningFixture(adult: adult)
      ..register(permission: false);
    if (!loaded) {
      when(() => fixture.profiles.currentUserProfile).thenReturn(null);
    }
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: const GroupDetailView(groupId: 'g1'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text(sv.householdToggle));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    return fixture;
  }

  Future<void> answer(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  void expectNoQuestion() {
    expect(find.text(sv.householdCannotEndTitle), findsNothing);
    expect(find.text(sv.householdMarkTitle), findsNothing);
  }

  testWidgets('a minor cannot switch off a household others are in', (
    tester,
  ) async {
    final fixture = await flip(tester, isHousehold: true);
    expect(find.text(sv.householdCannotEndTitle), findsOneWidget);
    expect(find.text(sv.householdCannotEndMessage), findsOneWidget);
    await answer(tester, sv.commonClose);
    verifyNever(() => categories.toggleHousehold(any(), any()));
    verifyNever(() => fixture.households.getForUser(any()));
  });

  testWidgets('a minor alone in the household switches it off', (tester) async {
    await flip(tester, isHousehold: true, members: ['me']);
    expectNoQuestion();
    verify(() => categories.toggleHousehold('g1', false)).called(1);
  });

  testWidgets('a minor is asked before marking a group with others, and '
      'Avbryt changes nothing', (tester) async {
    await flip(tester, isHousehold: false);
    expect(find.text(sv.householdMarkTitle), findsOneWidget);
    expect(find.text(sv.householdMarkMessage), findsOneWidget);
    await answer(tester, sv.commonCancel);
    verifyNever(() => categories.toggleHousehold(any(), any()));
    await answer(tester, sv.householdToggle);
    expect(find.text(sv.householdMarkTitle), findsOneWidget);
    await answer(tester, sv.householdMarkConfirm);
    verify(() => categories.toggleHousehold('g1', true)).called(1);
  });

  testWidgets('a second tap while the change is being saved saves once', (
    tester,
  ) async {
    final saving = Completer<HouseholdChange>();
    when(
      () => categories.toggleHousehold(any(), any()),
    ).thenAnswer((_) => saving.future);
    await flip(tester, isHousehold: true, adult: true);
    await tester.tap(find.text(sv.householdToggle));
    await tester.pump(const Duration(milliseconds: 300));
    verify(() => categories.toggleHousehold('g1', false)).called(1);
    saving.complete(HouseholdChange.saved);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('a minor marking a group with nobody else is not asked', (
    tester,
  ) async {
    await flip(tester, isHousehold: false, members: ['me']);
    expectNoQuestion();
    verify(() => categories.toggleHousehold('g1', true)).called(1);
  });

  testWidgets('a minor cannot mark a group when that would end a household '
      'others are in', (tester) async {
    await flip(
      tester,
      isHousehold: false,
      members: ['me'],
      others: [_group('g2', isHousehold: true)],
    );
    expect(find.text(sv.householdCannotEndTitle), findsOneWidget);
    await answer(tester, sv.commonClose);
    verifyNever(() => categories.toggleHousehold(any(), any()));
  });

  for (final (name, other) in [
    (
      'their own with nobody else',
      _group(
        'g2',
        isHousehold: true,
        members: [
          'me',
        ],
      ),
    ),
    ('another person\'s', _group('g2', isHousehold: true, ownerId: 'erik')),
  ]) {
    testWidgets('a household that is $name does not stop a mark', (
      tester,
    ) async {
      await flip(tester, isHousehold: false, others: [other]);
      expect(find.text(sv.householdCannotEndTitle), findsNothing);
      expect(find.text(sv.householdMarkTitle), findsOneWidget);
    });
  }

  for (final (name, adult, loaded) in [
    ('an adult owner', true, true),
    ('an owner whose profile is not loaded', false, false),
  ]) {
    testWidgets('$name is asked nothing', (tester) async {
      await flip(tester, isHousehold: true, adult: adult, loaded: loaded);
      expectNoQuestion();
      verify(() => categories.toggleHousehold('g1', false)).called(1);
    });
  }

  for (final (change, words) in [
    (HouseholdChange.notSaved, sv.householdChangeFailed),
    (HouseholdChange.offline, sv.errorNetwork),
  ]) {
    testWidgets('a change that ends ${change.name} says so and the switch '
        'stays on', (tester) async {
      when(
        () => categories.toggleHousehold(any(), any()),
      ).thenAnswer((_) async => change);
      await flip(tester, isHousehold: true, adult: true);
      expect(find.textContaining(words), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Switch && w.value),
        findsOneWidget,
      );
    });
  }

  // BUT-2840: the server makes or ends the household from the switch.
  for (final (change, again) in [
    (HouseholdChange.saved, 2),
    (HouseholdChange.notSaved, 1),
  ]) {
    testWidgets('a change that is ${change.name} leaves the week and pantry '
        'asked about $again time(s)', (tester) async {
      when(
        () => categories.toggleHousehold(any(), any()),
      ).thenAnswer((_) async => change);
      var weeks = 0;
      var pantries = 0;
      final week = HouseholdWeekScope(
        enabled: () => true,
        resolve: (_) async {
          weeks++;
          return null;
        },
      );
      final pantry = HouseholdPantryScope(
        weekEnabled: () => true,
        listEnabled: () => false,
        standing: (_) async {
          pantries++;
          return null;
        },
      );
      TestServiceLocator.registerMock<HouseholdWeekScope>(week);
      TestServiceLocator.registerMock<HouseholdPantryScope>(pantry);
      await week.householdIdFor('me');
      await pantry.standingFor('me');

      await flip(tester, isHousehold: true, adult: true);
      await week.householdIdFor('me');
      await pantry.standingFor('me');

      expect((weeks, pantries), (again, again));
    });
  }
}
