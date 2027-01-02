// test/widget/social/friend_requests_selection_lock_test.dart
//
// The decisions that live in the VIEW rather than in the action handler:
// which ids leave the selection, whether the batch controls can be pressed
// again while one is running, and what a running batch shows and announces.
// The handler only reports what landed; `FriendRequestsView` decides the
// rest, pinned here against the real view over a real ViewModel and a
// mocked service.

library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/friend_request.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/views/social/friend_requests/friend_requests_view.dart';
import 'package:butlery/widgets/common/indicators/batch_activity_bar.dart';
import 'package:butlery/widgets/common/navigation/butlery_bottom_navigation.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/theme/app_mode_colors.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';

Finder get _bulkAccept =>
    find.byKey(const ValueKey('friendRequests.bulkAccept'));
Finder get _bulkCancel =>
    find.byKey(const ValueKey('friendRequests.bulkCancel'));

void main() {
  late MockUnifiedFriendsService mockFriendsService;
  late MockFriendsManagementOperations mockManagement;

  const currentUserId = 'test-user-123';
  final requestIds = ['req-1', 'req-2'];

  /// The screen's single loading signal, ACTIVE. `byType` alone would match the
  /// bar in either state, since it renders an empty box when idle.
  Finder activeBar() => find.descendant(
    of: find.byType(BatchActivityBar),
    matching: find.byType(PlateLine),
  );

  /// The RegExp form is the portable one: a host that merges its descendants'
  /// labels answers 0 to an exact match (measured on the accept FAB).
  Finder loadingLabel(AppLocalizations l10n) =>
      find.bySemanticsLabel(RegExp(RegExp.escape(l10n.a11yLoading)));

  FriendRequest incoming(String id, {String? message}) => FriendRequest(
    id: id,
    fromUserId: 'sender-$id',
    toUserId: currentUserId,
    status: FriendRequestStatus.pending,
    sentAt: DateTime(2026, 9, 1),
    message: message,
  );

  FriendRequest outgoing(String id) => FriendRequest(
    id: id,
    fromUserId: currentUserId,
    toUserId: 'recipient-$id',
    status: FriendRequestStatus.pending,
    sentAt: DateTime(2026, 9, 1),
  );

  final sentIds = ['sent-1', 'sent-2'];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    Provider.debugCheckInvalidValueType = null;
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    // The page is behind the sign-in, and its tab bar with it.
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(isAuthenticated: true),
    );

    mockFriendsService = MockFactory.createUnifiedFriendsService();
    mockManagement = MockFriendsManagementOperations();

    final permissionService = FakePermissionService()
      ..setPermissionState(
        currentUserId: currentUserId,
        isAuthenticated: true,
      );
    final mockUserService = MockUserService()
      ..setUserState(
        currentUser: null,
        users: {},
        isLoading: false,
        error: null,
      );

    mockFriendsService.setFriendsState(
      friends: [],
      incomingRequests: requestIds.map(incoming).toList(),
      outgoingRequests: sentIds.map(outgoing).toList(),
      categoriesList: [],
      isLoading: false,
      error: null,
      isInitialized: true,
      management: mockManagement,
    );
    mockManagement.setManagementState(
      friends: [],
      incomingRequests: requestIds.map(incoming).toList(),
      outgoingRequests: sentIds.map(outgoing).toList(),
      shouldSucceed: true,
      failingRequestIds: {},
      throwingRequestIds: {},
    );

    TestServiceLocator.registerMock<UnifiedFriendsService>(mockFriendsService);
    TestServiceLocator.registerMock<UserService>(mockUserService);
    final offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offlineService);
    TestServiceLocator.registerMock<FriendsViewModel>(
      FriendsViewModel(
        authRepository: FakeAuthRepository(),
        maturityHelper: FakeMaturedAccountHelper(),
        friendsService: mockFriendsService,
        userService: mockUserService,
        analyticsService: MockAnalyticsService(),
        permissionService: permissionService,
      ),
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
    // After the cleanups: a failing expect throws.
    expect(
      mockManagement.hasOutstandingRequestGate,
      isFalse,
      reason: 'a paused request gate was never released',
    );
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  /// [pushed] mounts the view as a pushed route: the top bar draws its back
  /// arrow only when the route can pop.
  Future<void> pumpView(
    WidgetTester tester, {
    ThemeData? theme,
    bool pushed = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: pushed ? const SizedBox() : const FriendRequestsView(),
      ),
    );
    if (pushed) {
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                builder: (_) => const FriendRequestsView(),
              ),
            ),
      );
    }
    await tester.pumpAndSettle();
  }

  /// Selects both pending requests. The cards render a display name resolved
  /// from a profile this suite does not stub, so the checkbox is the stable
  /// handle rather than any text.
  Future<void> selectBoth(WidgetTester tester) async {
    final l10n = AppLocalizations.of(
      tester.element(find.byType(FriendRequestsView)),
    );
    await tester.tap(find.text(l10n.socialRequestsSelect));
    await tester.pump();
    // Two incoming and two sent rows, each with a checkbox, incoming first.
    expect(find.byType(Checkbox), findsNWidgets(4));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byType(Checkbox).at(i));
      await tester.pump();
    }
  }

  /// Chooses the two sent requests, which sit after the incoming rows.
  Future<void> selectSent(WidgetTester tester) async {
    final l10n = AppLocalizations.of(
      tester.element(find.byType(FriendRequestsView)),
    );
    if (find.text(l10n.socialRequestsSelect).evaluate().isNotEmpty) {
      await tester.tap(find.text(l10n.socialRequestsSelect));
      await tester.pump();
    }
    for (var i = 2; i < 4; i++) {
      await tester.tap(find.byType(Checkbox).at(i));
      await tester.pump();
    }
  }

  /// Bounded instead of `pumpAndSettle`: `BatchActivityBar` animates for as
  /// long as a batch is paused, so settling would never return.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<AppLocalizations> confirmAcceptAll(WidgetTester tester) async {
    final l10n = AppLocalizations.of(
      tester.element(find.byType(FriendRequestsView)),
    );

    await tester.tap(_bulkAccept);
    await settle(tester);
    await tester.tap(find.text(l10n.socialAcceptAll));
    return l10n;
  }

  VoidCallback? bulkAcceptPress(WidgetTester tester) => tester
      .widget<FilledButton>(
        find.descendant(
          of: _bulkAccept,
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      )
      .onPressed;

  /// The decline action is the second way into a batch, and it locks
  /// separately from the accept — a lock on one of them is not a lock.
  bool declineEnabled(WidgetTester tester) =>
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('friendRequests.bulkDecline')),
          )
          .onPressed !=
      null;

  testWidgets('the top bar names the page and the page it returns to, above '
      'the detail bottom nav', (tester) async {
    await pumpView(tester, pushed: true);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(FriendRequestsView)),
    );

    final bar = find.byType(ButleryTopBar);
    expect(
      find.descendant(
        of: bar,
        matching: find.text(l10n.socialFriendRequestsTitle),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: bar,
        matching: find.byTooltip(
          l10n.commonBackTo(l10n.socialFriendsAndGroups),
        ),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).bottomNavigationBar,
      isA<ButleryBottomNavigation>(),
    );
  });

  // PQ-18 = A (produktbeslut 2026-09-23, after the prototype): every
  // incoming row keeps a saffron "Acceptera"
  // A deliberate exception to one saffron action per view.
  testWidgets('every incoming row offers the saffron Acceptera', (
    tester,
  ) async {
    await pumpView(tester);

    final heroes = find.byType(HeroButton);
    expect(heroes, findsNWidgets(requestIds.length));
    for (final id in requestIds) {
      final accept = find.byKey(ValueKey('friendRequest.accept.$id'));
      expect(accept, findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.descendant(
          of: accept,
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(
        button.style!.backgroundColor!.resolve({}),
        AppModeColors.actionPrimary(Brightness.light),
      );
    }
  });

  testWidgets('a partial batch leaves the ids that failed selected', (
    tester,
  ) async {
    mockManagement.setManagementState(failingRequestIds: {'req-2'});

    await pumpView(tester);
    await selectBoth(tester);
    final l10n = await confirmAcceptAll(tester);
    await settle(tester);

    // The FAB counts the selection, so it is the observable. A count of 1
    // does not say WHICH id survived; that the survivor is the failed one is
    // pinned by `an id that vanished while the batch ran stops being counted`,
    // where keeping the landed id instead would leave the FAB on screen.
    expect(find.text(l10n.socialAcceptCount(1)), findsOneWidget);
    expect(find.text(l10n.socialAcceptCount(2)), findsNothing);
  });

  testWidgets('a batch that fully lands empties the selection', (tester) async {
    await pumpView(tester);
    await selectBoth(tester);
    await confirmAcceptAll(tester);
    await settle(tester);

    // Nothing left to act on, so the batch controls are gone entirely.
    expect(_bulkAccept, findsNothing);
  });

  testWidgets('the batch controls are locked while a batch runs and usable '
      'again afterwards', (tester) async {
    mockManagement
      ..setManagementState(failingRequestIds: {'req-2'})
      ..pauseRequests();

    await pumpView(tester);
    await selectBoth(tester);
    await confirmAcceptAll(tester);
    await tester.pump();

    expect(
      bulkAcceptPress(tester),
      isNull,
      reason: 'locked while the batch runs',
    );
    expect(declineEnabled(tester), isFalse);
    expect(activeBar(), findsOneWidget);
    // The screen-level count, which `activeBar()` cannot carry: that finder is
    // scoped to the bar's own subtree, so a loading line put back into a
    // control is invisible to it. BUT-2041 made the bar the batch's only
    // signal, and a control that grows its own again puts a second live region
    // on screen for one batch. The one plate line on screen is the bar's.
    expect(find.byType(PlateLine), findsOneWidget);

    mockManagement.releaseRequests();
    await settle(tester);

    // req-2 failed, so a control is still on screen — and pressable again.
    expect(
      bulkAcceptPress(tester),
      isNotNull,
      reason: 'unlocked once it finishes',
    );
    expect(declineEnabled(tester), isTrue);
    expect(activeBar(), findsNothing);
  });

  testWidgets('a batch where every id throws still unlocks the controls', (
    tester,
  ) async {
    mockManagement
      ..setManagementState(throwingRequestIds: {'req-1', 'req-2'})
      ..pauseRequests();

    await pumpView(tester);
    await selectBoth(tester);
    final l10n = await confirmAcceptAll(tester);
    await tester.pump();

    expect(bulkAcceptPress(tester), isNull);

    mockManagement.releaseRequests();
    await settle(tester);

    // Nothing landed and both requests are still open, so the reconcile
    // keeps them and the whole selection stays — and the controls work.
    // The throws are swallowed per id inside the ViewModel, so they never
    // reach `_runLocked`: this does not exercise its `finally`, and a probe
    // that moves the unlock out of it stays green. Nothing pins that clause.
    expect(bulkAcceptPress(tester), isNotNull);
    expect(declineEnabled(tester), isTrue);
    expect(find.text(l10n.socialAcceptCount(2)), findsOneWidget);
  });

  testWidgets('the controls do not lock while the confirmation is still '
      'asking', (tester) async {
    mockManagement.pauseRequests();

    await pumpView(tester);
    await selectBoth(tester);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(FriendRequestsView)),
    );
    await tester.tap(_bulkAccept);
    await settle(tester);

    // The dialog is open and nothing has been written, so a bar here would
    // claim work that has not started — and would have to be taken back if the
    // user cancels.
    expect(mockManagement.acceptCalls, isEmpty);
    expect(activeBar(), findsNothing);

    await tester.tap(find.text(l10n.socialAcceptAll));
    await tester.pump();

    expect(activeBar(), findsOneWidget);
    mockManagement.releaseRequests();
    await settle(tester);
  });

  testWidgets('an id that vanished while the batch ran stops being counted', (
    tester,
  ) async {
    // req-2 fails AND disappears from the service mid-batch, which is what a
    // request cancelled from another device looks like. Keeping it selected
    // would leave the controls counting a request that is no longer a card.
    //
    // `landed` is NON-EMPTY here: the vanished id has to survive removeAll and
    // then be caught by retainWhere. The empty side of that boundary is
    // `a batch where EVERY id vanished still stops counting them`.
    mockManagement
      ..setManagementState(failingRequestIds: {'req-2'})
      ..pauseRequests();

    await pumpView(tester);
    await selectBoth(tester);
    await confirmAcceptAll(tester);
    await tester.pump();

    mockFriendsService.setFriendsState(
      incomingRequests: [incoming('req-1')],
      isInitialized: true,
      management: mockManagement,
    );
    mockManagement.releaseRequests();
    await settle(tester);

    expect(_bulkAccept, findsNothing);
  });

  testWidgets('a batch where EVERY id vanished still stops counting them', (
    tester,
  ) async {
    // The worst case, and the one the reconcile was built for: both requests
    // were cancelled from another device, so nothing lands.
    //
    // `landed` is EMPTY here, so retainWhere does all the work alone. The
    // non-empty side of that boundary is
    // `an id that vanished while the batch ran stops being counted`.
    mockManagement
      ..setManagementState(shouldSucceed: false)
      ..pauseRequests();

    await pumpView(tester);
    await selectBoth(tester);
    await confirmAcceptAll(tester);
    await tester.pump();

    mockFriendsService.setFriendsState(
      incomingRequests: [],
      isInitialized: true,
      management: mockManagement,
    );
    mockManagement.releaseRequests();
    await settle(tester);

    expect(_bulkAccept, findsNothing);
  });

  // BUT-2041. Both controls that could show a batch are conditional on a
  // SELECTION. The bar is mounted in
  // the view's own column, outside the TabBarView.
  testWidgets('clearing the selection mid-batch does not hide the batch', (
    tester,
  ) async {
    mockManagement.pauseRequests();

    await pumpView(tester);
    await selectBoth(tester);
    final l10n = await confirmAcceptAll(tester);
    await settle(tester);

    await tester.tap(find.text(l10n.commonDone));
    await settle(tester);

    // The controls are gone with the selection — that part is unchanged.
    expect(_bulkAccept, findsNothing);
    expect(activeBar(), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BatchActivityBar),
        matching: loadingLabel(l10n),
      ),
      findsOneWidget,
    );

    mockManagement.releaseRequests();
    await settle(tester);
    expect(activeBar(), findsNothing);
  });

  // BUT-2042: only leaving "Välj" drops the selection; a refresh keeps it.
  group('the selection survives', () {
    Finder acceptBar(AppLocalizations l10n, int count) => find.descendant(
      of: _bulkAccept,
      matching: find.text(l10n.socialAcceptCount(count)),
    );

    testWidgets('a refresh, minus a request answered elsewhere', (
      tester,
    ) async {
      await pumpView(tester);
      await selectBoth(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(FriendRequestsView)),
      );
      expect(acceptBar(l10n, 2), findsOneWidget);

      mockFriendsService.setFriendsState(
        incomingRequests: [incoming('req-1')],
      );
      await tester.fling(
        find.byType(RefreshIndicator).first,
        const Offset(0, 400),
        1500,
      );
      await tester.pumpAndSettle();

      expect(acceptBar(l10n, 1), findsOneWidget);
    });

    testWidgets('"Klar" drops both selections and the batch controls', (
      tester,
    ) async {
      await pumpView(tester);
      await selectBoth(tester);
      await selectSent(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(FriendRequestsView)),
      );
      expect(acceptBar(l10n, 2), findsOneWidget);
      expect(_bulkCancel, findsOneWidget);

      await tester.tap(find.text(l10n.commonDone));
      await tester.pumpAndSettle();
      expect(_bulkAccept, findsNothing);
      expect(_bulkCancel, findsNothing);

      // Choosing again starts from nothing, not from the old selection.
      await tester.tap(find.text(l10n.socialRequestsSelect));
      await tester.pumpAndSettle();
      expect(_bulkAccept, findsNothing);
    });
  });

  group('the sent requests', () {
    /// The three handlers are copies, and only the sent one reads
    /// `_selectedSent`. Driving the incoming rows alone lets a handler that
    /// clears the wrong set survive the whole repo.
    Future<AppLocalizations> selectBothSent(WidgetTester tester) async {
      await pumpView(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(FriendRequestsView)),
      );
      await selectSent(tester);
      return l10n;
    }

    Finder cancelLabel(AppLocalizations l10n, int count) => find.descendant(
      of: _bulkCancel,
      matching: find.text(l10n.socialCancelCount(count)),
    );

    bool cancelEnabled(WidgetTester tester) =>
        tester.widget<OutlinedButton>(_bulkCancel).onPressed != null;

    testWidgets('a partial cancel keeps the failed SENT id selected', (
      tester,
    ) async {
      mockManagement.setManagementState(failingRequestIds: {'sent-2'});

      final l10n = await selectBothSent(tester);
      await tester.tap(_bulkCancel);
      await settle(tester);
      await tester.tap(find.text(l10n.socialCancelAll));
      await settle(tester);

      // The count going 2 -> 1 is also what kills a handler that drops the
      // landed ids from `_selectedIncoming` instead: the sent selection would
      // still read 2.
      expect(cancelLabel(l10n, 1), findsOneWidget);
    });

    testWidgets('a refresh drops a sent request cancelled elsewhere', (
      tester,
    ) async {
      final l10n = await selectBothSent(tester);

      mockFriendsService.setFriendsState(
        outgoingRequests: [outgoing('sent-1')],
      );
      await tester.fling(
        find.byType(RefreshIndicator).first,
        const Offset(0, 400),
        1500,
      );
      await tester.pumpAndSettle();

      expect(cancelLabel(l10n, 1), findsOneWidget);
    });

    testWidgets('the cancel control locks while its batch runs', (
      tester,
    ) async {
      mockManagement
        ..setManagementState(failingRequestIds: {'sent-2'})
        ..pauseRequests();

      final handle = tester.ensureSemantics();
      final l10n = await selectBothSent(tester);
      await tester.tap(_bulkCancel);
      await settle(tester);
      await tester.tap(find.text(l10n.socialCancelAll));
      await tester.pump();
      // The confirmation route is still popping, and its barrier BLOCKS the
      // semantics of everything under it — a single pump reads a screen whose
      // announcements are all suppressed. Bounded, not `pumpAndSettle`: the
      // bar animates for as long as the batch runs, so settling never returns.
      await tester.pump(const Duration(milliseconds: 400));

      expect(cancelEnabled(tester), isFalse, reason: 'locked while it runs');
      // Inert alone would leave the page silent about work in flight; the bar
      // is what says so, and it lives in the screen rather than in a control.
      expect(activeBar(), findsOneWidget);
      // The screen-level count: a loading line put back into the control is
      // invisible to every other assertion here.
      expect(find.byType(PlateLine), findsOneWidget);
      // The announcement, not only the widget. Scoped to the bar WIDGET: the
      // request rows render an unstubbed display name starting with the same
      // word, so an unscoped finder matches them too.
      expect(
        find.descendant(
          of: find.byType(BatchActivityBar),
          matching: loadingLabel(l10n),
        ),
        findsOneWidget,
        reason: 'a running batch announces itself to a screen reader',
      );

      mockManagement.releaseRequests();
      await settle(tester);

      // sent-2 failed, so one request is still selected and the control is
      // pressable again.
      expect(cancelLabel(l10n, 1), findsOneWidget);
      expect(cancelEnabled(tester), isTrue);
      expect(activeBar(), findsNothing);
      handle.dispose();
    });
  });
}
