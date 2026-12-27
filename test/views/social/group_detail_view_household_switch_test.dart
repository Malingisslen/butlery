// BUT-2764: a minor is asked before the household switch unmarks a group that
// holds a child's diner profile.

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
import 'package:butlery/models/household.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/group_shared_content_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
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

FriendCategory _group(String id, {required bool isHousehold}) => FriendCategory(
  id: id,
  ownerId: 'me',
  name: 'Hemma',
  friendUserIds: const ['erik'],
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
    ).thenAnswer((_) async => true);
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
  Future<void> flip(
    WidgetTester tester, {
    required bool isHousehold,
    bool adult = false,
    bool child = true,
    List<FriendCategory> others = const [],
    Completer<List<Household>>? held,
  }) async {
    final group = _group('g1', isHousehold: isHousehold);
    when(() => friends.getCategoryById('g1')).thenReturn(group);
    when(() => categories.categoriesList).thenReturn([group, ...others]);
    final fixture = ChildWarningFixture(
      adult: adult,
      child: child,
      groupOwnerId: 'me',
    )..register(permission: false);
    if (held != null) {
      when(
        () => fixture.households.getForUser(any()),
      ).thenAnswer((_) => held.future);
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
  }

  Future<void> answer(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a minor unmarking is asked, and Avbryt changes nothing', (
    tester,
  ) async {
    await flip(tester, isHousehold: true);
    expect(find.text(sv.householdUnmarkTitle), findsOneWidget);
    expect(
      find.textContaining(sv.childProfilesDeletedIfNoAdultLeft),
      findsOneWidget,
    );
    await answer(tester, sv.commonCancel);
    verifyNever(() => categories.toggleHousehold(any(), any()));
  });

  testWidgets('after Avbryt the switch asks again', (tester) async {
    await flip(tester, isHousehold: true);
    await answer(tester, sv.commonCancel);
    await answer(tester, sv.householdToggle);
    expect(find.text(sv.householdUnmarkTitle), findsOneWidget);
  });

  // The read is held open, so both taps fall inside it.
  testWidgets('a double tap on the switch asks once', (tester) async {
    final read = Completer<List<Household>>();
    await flip(tester, isHousehold: true, held: read);
    await tester.tap(find.text(sv.householdToggle));
    read.complete([warningHousehold(groupOwnerId: 'me')]);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(sv.householdUnmarkTitle), findsOneWidget);
  });

  testWidgets('a minor who confirms unmarks', (tester) async {
    await flip(tester, isHousehold: true);
    await answer(tester, sv.householdUnmarkConfirm);
    verify(() => categories.toggleHousehold('g1', false)).called(1);
  });

  testWidgets('an adult owner sees no dialog', (tester) async {
    await flip(tester, isHousehold: true, adult: true);
    expect(find.text(sv.householdUnmarkTitle), findsNothing);
    verify(() => categories.toggleHousehold('g1', false)).called(1);
  });

  testWidgets('a minor with no child profile sees no dialog', (tester) async {
    await flip(tester, isHousehold: true, child: false);
    expect(find.text(sv.householdUnmarkTitle), findsNothing);
    verify(() => categories.toggleHousehold('g1', false)).called(1);
  });

  testWidgets('marking another group asks about the one it unmarks', (
    tester,
  ) async {
    // The fixture's household is linked to 'g1', here the other group.
    final marked = _group('g2', isHousehold: false);
    final unmarked = _group('g1', isHousehold: true);
    when(() => friends.getCategoryById('g2')).thenReturn(marked);
    when(() => categories.categoriesList).thenReturn([marked, unmarked]);
    ChildWarningFixture(
      adult: false,
      groupOwnerId: 'me',
    ).register(permission: false);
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
        home: const GroupDetailView(groupId: 'g2'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text(sv.householdToggle));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(sv.householdUnmarkTitle), findsOneWidget);
    await answer(tester, sv.commonCancel);
    verifyNever(() => categories.toggleHousehold(any(), any()));
  });
}
