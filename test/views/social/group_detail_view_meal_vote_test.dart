/// "Fråga vad vi ska äta" is offered to every member, a teen in a household
/// group included (H-23, Malin 2026-12-21: teens are limited only where law or
/// the app stores require it). A teen's closed poll leaves the winner for an
/// adult to add to the week.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/group_invitation.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/group_shared_content_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social/ping_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/social/group_detail_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../helpers/view_test_helpers.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockPingService extends Mock implements PingService {}

class _MockSharedContent extends Mock implements GroupSharedContentService {}

class _OwnerPermissionService extends FakePermissionService {
  @override
  bool isOwner(String ownerId) => ownerId == currentUserId;

  @override
  bool canInviteToGroup(String groupId) => true;
}

const _groupId = 'group-1';
const _me = 'test-user-123';

void main() {
  late MockUnifiedFriendsService friendsService;
  late _MockFlags flags;
  late MockUserService userService;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    friendsService = MockUnifiedFriendsService();
    flags = _MockFlags();
    userService = MockUserService();
    when(() => friendsService.refresh()).thenAnswer((_) async {});
    when(
      () => friendsService.sentInvitations,
    ).thenReturn(const <GroupInvitation>[]);
    when(() => flags.isEnabled(any())).thenReturn(false);
    TestServiceLocator.registerMock<UnifiedFriendsService>(friendsService);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<UserService>(userService);
    final pings = _MockPingService();
    when(() => pings.watchGroup(any())).thenAnswer((_) => const Stream.empty());
    TestServiceLocator.registerMock<PingService>(pings);
    final shared = _MockSharedContent();
    when(
      () => shared.streamSharedRecipes(any()),
    ).thenAnswer((_) => Stream.value(const []));
    when(
      () => shared.streamSharedMenus(any()),
    ).thenAnswer((_) => Stream.value(const []));
    when(
      () => shared.streamSharedShoppingLists(any()),
    ).thenAnswer((_) => Stream.value(const []));
    TestServiceLocator.registerMock<GroupSharedContentService>(shared);
    final permissions = _OwnerPermissionService()
      ..setPermissionState(currentUserId: _me);
    TestServiceLocator.registerMock<PermissionService>(permissions);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  UserProfile profile({bool isMinor = false}) => UserProfile(
    uid: _me,
    displayName: 'Anna',
    email: 'anna@example.com',
    joinedAt: DateTime(2020),
    lastActiveAt: DateTime(2020),
    isMinor: isMinor,
  );

  Future<void> pumpGroup(
    WidgetTester tester, {
    required bool weekFlag,
    UserProfile? me,
    bool isHousehold = true,
  }) async {
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdWeek),
    ).thenReturn(weekFlag);
    when(() => userService.currentUserProfile).thenReturn(me);
    when(() => friendsService.getCategoryById(_groupId)).thenReturn(
      FriendCategory(
        id: _groupId,
        ownerId: _me,
        name: 'Hemma',
        friendUserIds: const ['u2'],
        isHousehold: isHousehold,
      ),
    );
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
        home: const GroupDetailView(groupId: _groupId),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    // Premise for every "absent" below: the loaded body is on screen.
    expect(find.byKey(const ValueKey('groupDetail.share')), findsOneWidget);
  }

  final whatToEat = find.byKey(const ValueKey('groupDetail.whatToEat'));

  testWidgets('a teen in a household group is offered the meal vote '
      'while the household week is on', (tester) async {
    await pumpGroup(tester, weekFlag: true, me: profile(isMinor: true));

    expect(whatToEat, findsOneWidget);
  });

  testWidgets('an adult in a household group is offered it', (tester) async {
    await pumpGroup(tester, weekFlag: true, me: profile());

    expect(whatToEat, findsOneWidget);
  });

  testWidgets('with the household week off a teen is offered it as before', (
    tester,
  ) async {
    await pumpGroup(tester, weekFlag: false, me: profile(isMinor: true));

    expect(whatToEat, findsOneWidget);
  });

  testWidgets('a group that is not a household is offered it to a teen too', (
    tester,
  ) async {
    await pumpGroup(
      tester,
      weekFlag: true,
      me: profile(isMinor: true),
      isHousehold: false,
    );

    expect(whatToEat, findsOneWidget);
  });

  testWidgets('with the flag on and no profile loaded, it is offered', (
    tester,
  ) async {
    await pumpGroup(tester, weekFlag: true);

    expect(whatToEat, findsOneWidget);
  });
}
