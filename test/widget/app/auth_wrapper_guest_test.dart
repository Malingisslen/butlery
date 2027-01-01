// BUT-920: how the auth wrapper treats a guest (anonymous) account — no
// e-mail gate, a waiting screen while the guest start runs, and one quiet
// retry of an unfinished upgrade per account.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_auth/firebase_auth.dart' show User, UserMetadata;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/app/auth/auth_wrapper.dart';
import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/account/pending_retention_notice_store.dart';
import 'package:butlery/services/analytics/pending_acquisition.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_start_coordinator.dart';
import 'package:butlery/services/onboarding/onboarding_hold.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/account/pending_deletion_viewmodel.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/viewmodels/profile/profile_viewmodel.dart';
import 'package:butlery/widgets/common/brand/start_splash.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/guest/guest_erasure.dart';

final _sv = AppLocalizationsSv();

class _MockDeletion extends Mock implements AccountDeletionService {}

class _MockProfileVm extends Mock implements ProfileViewModel {}

class _MockAge extends Mock implements AgeVerificationService {}

class _FakeUser extends Fake implements User {
  _FakeUser({required this.isAnonymous, this.created, this.noAddress = false});

  final DateTime? created;

  // A provider account that came without an address (BUT-916 C2).
  final bool noAddress;

  @override
  final bool isAnonymous;

  @override
  String get uid => 'uid-guest';

  @override
  String? get email => isAnonymous || noAddress ? null : 'alice@example.se';

  @override
  bool get emailVerified => noAddress;

  // Created after the verification gate's cut-off, so only the anonymous
  // exemption can keep this account out of the gate.
  @override
  UserMetadata get metadata => UserMetadata(
    (created ?? DateTime(2026, 6, 1)).millisecondsSinceEpoch,
    (created ?? DateTime(2026, 6, 1)).millisecondsSinceEpoch,
  );
}

class _FakeAuth extends Fake with ChangeNotifier implements AuthService {
  _FakeAuth(this._user);

  User? _user;
  int signOuts = 0;
  bool failed = false;

  @override
  User? get currentUser => _user;

  @override
  String? get currentUserId => _user?.uid;

  @override
  bool get hasError => failed;

  void setUser(User? next) {
    _user = next;
    notifyListeners();
  }

  @override
  Future<void> signOut() async => signOuts++;
}

class _FakeUsers extends Fake with ChangeNotifier implements UserService {
  UserProfile? profile;
  bool failed = false;

  @override
  UserProfile? get currentUserProfile => profile;

  @override
  bool get termsPending => false;

  @override
  bool get hasError => failed;

  @override
  String? get error => null;

  @override
  Future<void> retryLoadProfile() async => onRetry?.call();

  Future<void> Function()? onRetry;

  @override
  Future<void> dispose() async => super.dispose();

  void loaded(UserProfile next) {
    profile = next;
    notifyListeners();
  }
}

class _FakeGuestStart extends Fake
    with ChangeNotifier
    implements GuestStartCoordinator {
  bool running = false;

  @override
  bool get isRunning => running;

  void setRunning(bool value) {
    running = value;
    notifyListeners();
  }
}

class _Module implements DIModule {
  _Module({
    required this.auth,
    required this.users,
    required this.deletion,
    required this.guestStart,
    required this.age,
  });

  final AuthService auth;
  final UserService users;
  final AccountDeletionService deletion;
  final GuestStartCoordinator guestStart;
  final AgeVerificationService age;

  @override
  String get name => 'AuthWrapperGuestTestModule';

  @override
  List<Type> get dependencies => const [];

  @override
  List<Type> get provides => const [
    AuthService,
    UserService,
    AccountDeletionService,
    PendingDeletionViewModel,
    PendingRetentionNoticeStore,
    GuestStartCoordinator,
    AgeVerificationService,
    OnboardingViewModel,
  ];

  @override
  Future<void> configure(GetIt container) async {
    container.registerSingleton<AuthService>(auth);
    container.registerSingleton<UserService>(users);
    container.registerSingleton<AccountDeletionService>(deletion);
    container.registerFactory<PendingDeletionViewModel>(
      () => PendingDeletionViewModel(
        accountDeletionService: deletion,
        profileViewModel: _MockProfileVm(),
        noticeStore: PendingRetentionNoticeStore(),
      ),
    );
    container.registerSingleton<PendingRetentionNoticeStore>(
      PendingRetentionNoticeStore(),
    );
    container.registerSingleton<GuestStartCoordinator>(guestStart);
    container.registerSingleton<AgeVerificationService>(age);
    container.registerFactory<OnboardingViewModel>(OnboardingViewModel.new);
  }

  @override
  Future<void> initialize() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

UserProfile _profile({
  String uid = 'uid-guest',
  int? birthYear = 1990,
  bool settingsMerged = true,
}) => UserProfile(
  uid: uid,
  displayName: 'Anna',
  email: '',
  joinedAt: DateTime(2026, 6, 1),
  lastActiveAt: DateTime(2026, 6, 1),
  birthYear: birthYear,
  settingsMerged: settingsMerged,
);

void main() {
  late _FakeUsers users;
  late _FakeGuestStart guestStart;
  late _MockAge age;
  late _FakeAuth auth;

  Future<void> setUpWrapper({
    required bool anonymous,
    DateTime? created,
    bool noAddress = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    users = _FakeUsers();
    guestStart = _FakeGuestStart();
    age = _MockAge();
    when(
      () => age.retryUnfinishedGuestUpgrade(
        birthYear: any(named: 'birthYear'),
      ),
    ).thenAnswer((_) async => true);
    final deletion = _MockDeletion();
    // No claim, so the pending-deletion gate lets the app branch through.
    when(() => deletion.scheduledDeletionAt()).thenAnswer((_) async => null);
    final container = DIContainer();
    await container.reset();
    auth = _FakeAuth(
      _FakeUser(isAnonymous: anonymous, created: created, noAddress: noAddress),
    );
    container.registerModule(
      _Module(
        auth: auth,
        users: users,
        deletion: deletion,
        guestStart: guestStart,
        age: age,
      ),
    );
    await container.initialize();
    ServiceLocator.initialize(container);
  }

  tearDown(() {
    PendingAcquisition.clear();
    return DIContainer().reset();
  });

  Widget host() => const MaterialApp(
    locale: Locale('sv'),
    localizationsDelegates: [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: AuthWrapper(),
  );

  // The plate line animates forever, so settle cannot be used; a few pumps
  // let the pending-deletion gate's claim read finish.
  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(host());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('a waiting recipe link (BUT-681)', () {
    testWidgets('the introduction is not ready for it, the main pages are', (
      tester,
    ) async {
      final builder = AuthWrapper.mainMenuBuilder;
      AuthWrapper.mainMenuBuilder = (_) => const Scaffold(body: Text('hem'));
      addTearDown(() => AuthWrapper.mainMenuBuilder = builder);
      addTearDown(RecipeLinkReadiness.reset);
      await setUpWrapper(anonymous: false, noAddress: true);

      users.profile = _profile();
      await pumpHost(tester);
      expect(RecipeLinkReadiness.isReady('uid-guest'), isFalse);

      users.loaded(_profile().copyWith(hasCompletedOnboarding: true));
      await tester.pump();
      await tester.pump();

      expect(find.text('hem'), findsOneWidget);
      expect(RecipeLinkReadiness.isReady('uid-guest'), isTrue);
    });

    testWidgets('signing out leaves nobody ready', (tester) async {
      addTearDown(RecipeLinkReadiness.reset);
      await setUpWrapper(anonymous: false);
      await pumpHost(tester);
      RecipeLinkReadiness.markReady('uid-guest');

      auth.setUser(null);
      await tester.pump();
      tester.takeException();

      expect(RecipeLinkReadiness.isReady('uid-guest'), isFalse);
    });
  });

  group('campaign channel (BUT-2406)', () {
    testWidgets('signing out drops a channel learned for the person who left', (
      tester,
    ) async {
      await setUpWrapper(anonymous: false);
      await pumpHost(tester);
      auth.notifyListeners();
      await tester.pump();
      PendingAcquisition.rememberIfAbsent(
        AcquisitionChannel.from('tiktok', 'social'),
      );

      auth.setUser(null);
      await tester.pump();
      // The signed-out screen's own dependencies are not registered here; the
      // listener under test has already run when it fails to build.
      tester.takeException();

      expect(PendingAcquisition.current, isNull);
    });

    testWidgets('a channel learned while signed out survives until sign-in', (
      tester,
    ) async {
      await setUpWrapper(anonymous: false);
      await pumpHost(tester);
      auth.setUser(null);
      await tester.pump();
      tester.takeException();
      PendingAcquisition.rememberIfAbsent(
        AcquisitionChannel.from('tiktok', 'social'),
      );

      auth.notifyListeners();
      await tester.pump();
      tester.takeException();

      expect(PendingAcquisition.current?.source, 'tiktok');
    });
  });

  group('e-mail verification gate', () {
    testWidgets('an anonymous, unverified, new account is let into the app', (
      tester,
    ) async {
      await setUpWrapper(anonymous: true);
      // A failed profile load draws the app branch's retry view, which only
      // the code after the gate can draw.
      users.failed = true;

      await pumpHost(tester);

      expect(find.text(_sv.commonRetry), findsOneWidget);
      expect(find.text(_sv.emailVerificationTitle), findsNothing);
    });

    testWidgets('control: a non-anonymous, unverified, new account meets the '
        'gate', (tester) async {
      await setUpWrapper(anonymous: false);
      users.failed = true;

      await pumpHost(tester);

      expect(find.text(_sv.emailVerificationTitle), findsOneWidget);
      expect(find.text(_sv.commonRetry), findsNothing);
    });
  });

  group('profile load error', () {
    testWidgets('an account without an address can sign out from the retry '
        'view', (tester) async {
      await setUpWrapper(anonymous: false, noAddress: true);
      users.failed = true;

      await pumpHost(tester);
      await tester.tap(find.text(_sv.profileLogout));
      await tester.pump();

      expect(auth.signOuts, 1);
    });

    testWidgets('an account with an email address (email or Google) can also '
        'sign out from the retry view (BUT-2782)', (tester) async {
      await setUpWrapper(
        anonymous: false,
        noAddress: false,
        created: DateTime(2020),
      );
      users.failed = true;

      await pumpHost(tester);

      expect(find.text(_sv.commonRetry), findsOneWidget);
      expect(find.text(_sv.profileLogout), findsOneWidget);
      await tester.tap(find.text(_sv.profileLogout));
      await tester.pump();

      expect(auth.signOuts, 1);
    });

    testWidgets('shows a failure notice when sign-out from the retry view '
        'fails for a non-guest account', (tester) async {
      await setUpWrapper(
        anonymous: false,
        noAddress: false,
        created: DateTime(2020),
      );
      users.failed = true;
      auth.failed = true;

      await pumpHost(tester);
      await tester.tap(find.text(_sv.profileLogout));
      await tester.pump();

      expect(auth.signOuts, 1);
      expect(find.textContaining(_sv.errorCouldNotLogOut), findsOneWidget);
    });

    // BUT-2727: "Försök igen" was all a guest had here.
    group('a guest, who cannot sign back in,', () {
      final defaultErase = GuestErasure.erase;
      late List<(String, Duration?)> erasures;
      late bool erased;

      setUp(() {
        erasures = [];
        erased = true;
        GuestErasure.erase = (reason, timeout) async {
          erasures.add((reason, timeout));
          // The real erasure signs out once the server has answered.
          if (erased) auth._user = null;
          return {'cfCompleted': erased};
        };
      });

      tearDown(() => GuestErasure.erase = defaultErase);

      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Future<void> answer(WidgetTester tester, String text) async {
        await tester.tap(
          find.descendant(
            of: find.byType(DestructiveConfirmationDialog),
            matching: find.text(text),
          ),
        );
        await settle(tester);
      }

      Future<void> pressSignOut(WidgetTester tester) async {
        await setUpWrapper(anonymous: true);
        users.failed = true;
        await pumpHost(tester);
        expect(find.text(_sv.commonRetry), findsOneWidget);
        await tester.tap(find.text(_sv.profileLogout));
        await settle(tester);
      }

      testWidgets('is told what is lost, and Avbryt loses nothing', (
        tester,
      ) async {
        await pressSignOut(tester);
        expect(find.text(_sv.guestLogoutBody), findsOneWidget);
        await answer(tester, _sv.commonCancel);

        expect(erasures, isEmpty);
        expect(auth.signOuts, 0);
        expect(find.text(_sv.commonRetry), findsOneWidget);
      });

      testWidgets('is erased by the server after a yes, in bounded time', (
        tester,
      ) async {
        await pressSignOut(tester);
        await answer(tester, _sv.guestLogoutConfirm);

        expect(erasures, [
          ('guest_sign_out', AccountDeletionService.stuckGuestTimeout),
        ]);
        expect(find.text(_sv.guestLogoutAnywayBody), findsNothing);
      });

      testWidgets('is signed out only after a second yes when the server does '
          'not confirm the erasure', (tester) async {
        erased = false;
        await pressSignOut(tester);
        await answer(tester, _sv.guestLogoutConfirm);
        expect(find.text(_sv.guestLogoutAnywayBody), findsOneWidget);
        expect(auth.signOuts, 0);

        await answer(tester, _sv.profileLogout);
        expect(auth.signOuts, 1);
      });

      testWidgets('is told when the sign-out itself failed', (tester) async {
        erased = false;
        await pressSignOut(tester);
        await answer(tester, _sv.guestLogoutConfirm);
        auth.failed = true;
        await answer(tester, _sv.profileLogout);

        expect(find.textContaining(_sv.errorCouldNotLogOut), findsOneWidget);
      });

      testWidgets('is not erased when the profile loads while the question is '
          'open', (tester) async {
        await pressSignOut(tester);
        // The view is swapped for the start screen, as a new load does.
        users.failed = false;
        users.notifyListeners();
        await settle(tester);
        await answer(tester, _sv.guestLogoutConfirm);

        expect(erasures, isEmpty);
        expect(auth.signOuts, 0);
      });
    });
  });

  group('guest start in progress', () {
    testWidgets('a guest waits on the preparing screen, not Hem or the '
        'profile error, until the start is done', (tester) async {
      await setUpWrapper(anonymous: true);
      users.failed = true;
      guestStart.running = true;

      await pumpHost(tester);

      expect(find.text(_sv.guestStartPreparing), findsOneWidget);
      expect(find.text(_sv.commonRetry), findsNothing);

      guestStart.setRunning(false);
      await tester.pump();

      expect(find.text(_sv.guestStartPreparing), findsNothing);
      expect(find.text(_sv.commonRetry), findsOneWidget);
    });

    testWidgets('control: a non-guest is never held on the preparing screen', (
      tester,
    ) async {
      await setUpWrapper(anonymous: false);
      users.failed = true;
      guestStart.running = true;

      await pumpHost(tester);

      expect(find.text(_sv.guestStartPreparing), findsNothing);
    });
  });

  group('unfinished guest upgrade retry', () {
    testWidgets('a profile loaded at startup retries once with its birth '
        'year, and a later profile change for the same account does not '
        'retry again', (tester) async {
      await setUpWrapper(anonymous: false);
      users.profile = _profile(birthYear: 1990);

      await pumpHost(tester);

      verify(() => age.retryUnfinishedGuestUpgrade(birthYear: 1990)).called(1);

      users.loaded(_profile(birthYear: 1990));
      await tester.pump();

      // The first call is already verified above, so only a new one counts.
      verifyNever(
        () => age.retryUnfinishedGuestUpgrade(
          birthYear: any(named: 'birthYear'),
        ),
      );
    });

    testWidgets('a profile that loads later retries once, and a different '
        'account retries again', (tester) async {
      await setUpWrapper(anonymous: false);

      await pumpHost(tester);
      verifyNever(
        () => age.retryUnfinishedGuestUpgrade(
          birthYear: any(named: 'birthYear'),
        ),
      );

      users.loaded(_profile(uid: 'uid-a', birthYear: 1985));
      users.loaded(_profile(uid: 'uid-a', birthYear: 1985));
      await tester.pump();
      verify(
        () => age.retryUnfinishedGuestUpgrade(
          birthYear: any(named: 'birthYear'),
        ),
      ).called(1);

      users.loaded(_profile(uid: 'uid-b', birthYear: 1970));
      await tester.pump();
      verify(() => age.retryUnfinishedGuestUpgrade(birthYear: 1970)).called(1);
    });
  });

  group('unread settings (BUT-2817)', () {
    testWidgets('give an error to retry, never the introduction', (
      tester,
    ) async {
      final builder = AuthWrapper.mainMenuBuilder;
      AuthWrapper.mainMenuBuilder = (_) => const Scaffold(body: Text('hem'));
      addTearDown(() => AuthWrapper.mainMenuBuilder = builder);
      addTearDown(RecipeLinkReadiness.reset);
      await setUpWrapper(anonymous: false, noAddress: true);
      users.profile = _profile(settingsMerged: false);
      final read = Completer<void>();
      users.onRetry = () async {
        await read.future;
        users.loaded(_profile().copyWith(hasCompletedOnboarding: true));
      };

      await pumpHost(tester);
      expect(
        find.byKey(const ValueKey('onboarding_uid-guest')),
        findsNothing,
      );

      await tester.tap(find.text('Försök igen'));
      await tester.pump();
      expect(find.byType(StartSplash), findsOneWidget);

      read.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('hem'), findsOneWidget);
    });

    testWidgets('a retry that still reads no settings gives the error again, '
        'not an endless start screen', (tester) async {
      await setUpWrapper(anonymous: false, noAddress: true);
      users.profile = _profile(settingsMerged: false);
      var retries = 0;
      users.onRetry = () async {
        retries++;
        users.loaded(_profile(settingsMerged: false));
      };

      await pumpHost(tester);
      await tester.tap(find.text(_sv.commonRetry));
      await tester.pump();

      expect(retries, 1);
      expect(find.byType(StartSplash), findsNothing);
      expect(find.text(_sv.commonRetry), findsOneWidget);
      expect(
        find.byKey(const ValueKey('onboarding_uid-guest')),
        findsNothing,
      );
    });
  });

  group('onboarding hold', () {
    testWidgets('the onboarding subtree stays up while the completion write '
        'flips the profile, so the last onboarding screen can be shown', (
      tester,
    ) async {
      await setUpWrapper(anonymous: true);
      users.profile = _profile();
      addTearDown(() => OnboardingHold.active.value = false);

      await pumpHost(tester);
      final onboarding = find.byKey(const ValueKey('onboarding_uid-guest'));
      expect(onboarding, findsOneWidget);

      OnboardingHold.active.value = true;
      users.loaded(_profile().copyWith(hasCompletedOnboarding: true));
      await tester.pump();

      expect(onboarding, findsOneWidget);
    });

    testWidgets('a fresh signup keeps the same wizard once the five seconds '
        'are over, so the write that follows does not remount it', (
      tester,
    ) async {
      var now = DateTime(2026, 10, 11, 12);
      await withClock(Clock(() => now), () async {
        await setUpWrapper(anonymous: true, created: now);
        users.profile = _profile();
        addTearDown(() => OnboardingHold.active.value = false);

        await pumpHost(tester);
        final onboarding = find.byKey(const ValueKey('onboarding_uid-guest'));
        final first = tester.element(onboarding).widget;

        now = now.add(const Duration(seconds: 30));
        OnboardingHold.active.value = true;
        await tester.pump();
        expect(tester.element(onboarding).widget, same(first));

        users.loaded(_profile().copyWith(hasCompletedOnboarding: true));
        await tester.pump();
        expect(tester.element(onboarding).widget, same(first));
      });
    });
  });
}
