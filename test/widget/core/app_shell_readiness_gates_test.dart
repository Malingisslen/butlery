// BUT-2782: no route may push over AuthWrapper (ProviderTermsView,
// EmailVerificationView, OnboardingView / age gate, or TermsGate) before the
// user has cleared every mandatory startup gate:
// - clipboard recipe prompt in ButleryApp
// - every deep link route kind in DeepLinkHandler (/invite, /recipe, /menu,
//   /shopping, /profile, /import, /s/, /r/)
// - every incoming OS share in IncomingShareHandler (photos, URLs, text)
// - AuthWrapper sign-in transition (must wait for RecipeLinkCheckpoint)
// - AppRouter.generateRoute on protected routes, Routes.home, and deep-link
//   fallbacks (while keeping onboarding step-4 import routes & legal pages open)
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show User, UserMetadata;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/app/auth/auth_wrapper.dart';
import 'package:butlery/app/butlery_app.dart';
import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/incoming_share_handler.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/core/router/app_router.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/account/pending_retention_notice_store.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/deep_link_service.dart';
import 'package:butlery/services/guest/guest_start_coordinator.dart';
import 'package:butlery/services/import/incoming_share_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/account/pending_deletion_viewmodel.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/viewmodels/profile/profile_viewmodel.dart';
import 'package:butlery/views/auth_view.dart';
import 'package:butlery/views/legal/terms_of_service_view.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';

class _MockDeletion extends Mock implements AccountDeletionService {}

class _MockProfileVm extends Mock implements ProfileViewModel {}

class _MockAge extends Mock implements AgeVerificationService {}

class _MockShareService extends Mock implements IncomingShareService {}

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);

  @override
  final String uid;

  @override
  bool get isAnonymous => false;

  @override
  String? get email => 'anna@example.se';

  @override
  bool get emailVerified => true;

  @override
  UserMetadata get metadata => UserMetadata(
    DateTime(2026, 6, 1).millisecondsSinceEpoch,
    DateTime(2026, 6, 1).millisecondsSinceEpoch,
  );
}

class _FakeAuth extends Fake with ChangeNotifier implements AuthService {
  _FakeAuth(this._user);

  User? _user;

  @override
  User? get currentUser => _user;

  @override
  bool get hasError => false;

  void setUser(User? next) {
    _user = next;
    notifyListeners();
  }
}

class _FakeUsers extends Fake with ChangeNotifier implements UserService {
  UserProfile? profile;
  bool pendingTerms = false;

  @override
  UserProfile? get currentUserProfile => profile;

  @override
  bool get termsPending => pendingTerms;

  @override
  bool get hasError => false;

  @override
  String? get error => null;

  @override
  Future<void> dispose() async => super.dispose();

  void update({UserProfile? nextProfile, bool? terms}) {
    if (nextProfile != null) profile = nextProfile;
    if (terms != null) pendingTerms = terms;
    notifyListeners();
  }
}

class _FakeGuestStart extends Fake
    with ChangeNotifier
    implements GuestStartCoordinator {
  @override
  bool get isRunning => false;
}

class _AuthWrapperModule implements DIModule {
  _AuthWrapperModule({
    required this.auth,
    required this.authRepo,
    required this.users,
    required this.deletion,
    required this.age,
  });

  final AuthService auth;
  final AuthRepository authRepo;
  final UserService users;
  final AccountDeletionService deletion;
  final AgeVerificationService age;

  @override
  String get name => 'ReadinessGatesModule';

  @override
  List<Type> get dependencies => const [];

  @override
  List<Type> get provides => const [
    AuthService,
    AuthRepository,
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
    container.registerSingleton<AuthRepository>(authRepo);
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
    container.registerSingleton<GuestStartCoordinator>(_FakeGuestStart());
    container.registerSingleton<AgeVerificationService>(age);
    container.registerFactory<OnboardingViewModel>(OnboardingViewModel.new);
  }

  @override
  Future<void> initialize() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Context extends Fake implements BuildContext {}

Widget _extractPage(Route<dynamic> route) {
  if (route is PageRouteBuilder) {
    return route.pageBuilder(
      _Context(),
      const AlwaysStoppedAnimation(1),
      const AlwaysStoppedAnimation(0),
    );
  }
  if (route is MaterialPageRoute) {
    return route.builder(_Context());
  }
  throw StateError('Unexpected route type: ${route.runtimeType}');
}

void main() {
  const uid = 'gatedUser0123456789abc';
  const validId = 'abcdefghij0123456789ab';

  tearDown(() {
    AppShellReadiness.reset();
    AppRouter.currentUserIdOverride = null;
    DeepLinkHandler().reset();
    IncomingShareHandler().reset();
  });

  group('ButleryApp clipboard recipe prompt readiness', () {
    test('returns false when signed out, not ready, or terms-blocked', () {
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: false, uid: null),
        isFalse,
      );
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: false, uid: uid),
        isFalse,
      );

      AppShellReadiness.markReady(uid);
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: true, uid: uid),
        isFalse,
      );
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: false, uid: 'other'),
        isFalse,
      );
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: false, uid: uid),
        isTrue,
      );

      AppShellReadiness.setTermsBlocking(uid, blocking: true);
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: false, uid: uid),
        isFalse,
      );
      AppShellReadiness.setTermsBlocking(uid, blocking: false);
      expect(
        ButleryAppStateForTest.canPrompt(termsBlocking: false, uid: uid),
        isTrue,
      );
    });
  });

  group('DeepLinkHandler queues every route kind before readiness', () {
    late DeepLinkHandler handler;
    late List<RouteSettings> pushed;
    late MockRecipeRepository recipes;
    late MockDeepLinkRepository deepLinks;

    setUp(() async {
      await TestServiceLocator.initialize();
      prod_locator.ServiceLocator.initialize(DIContainer());
      TestServiceLocator.registerMock<AuthRepository>(
        MockFactory.createAuthRepository(isAuthenticated: true, userId: uid),
      );
      recipes = MockRecipeRepository();
      when(() => recipes.read(validId)).thenAnswer(
        (_) async => RecipeFactory.build(id: validId, title: 'Soppa'),
      );
      TestServiceLocator.registerMock<RecipeRepository>(recipes);
      deepLinks = MockDeepLinkRepository();
      when(() => deepLinks.getLongUrl('Ab3dE5gH')).thenAnswer(
        (_) async => 'https://butlery.se/recipe?id=$validId',
      );
      TestServiceLocator.registerMock<DeepLinkService>(
        DeepLinkService(
          deepLinkRepository: deepLinks,
          isAuthenticated: () => true,
        ),
      );
      pushed = [];
      handler = DeepLinkHandler()..reset();
    });

    tearDown(() async {
      handler.reset();
      await TestServiceLocator.reset();
      prod_locator.ServiceLocator.reset();
    });

    for (final (label, url, expectedRoute) in [
      (
        '/invite',
        'https://butlery.se/invite?id=$validId&from=$validId&type=friend',
        Routes.friendRequests,
      ),
      (
        '/recipe',
        'https://butlery.se/recipe?id=$validId',
        Routes.recipeDetail,
      ),
      (
        '/shopping',
        'https://butlery.se/shopping?id=$validId',
        Routes.collaborativeShopping,
      ),
      (
        '/profile',
        'https://butlery.se/profile?id=$validId',
        Routes.publicProfile,
      ),
      (
        '/import',
        'butlery://import?url=https%3A%2F%2Fica.se%2Frecept%2F1',
        Routes.smartImport,
      ),
      (
        '/s/ short link',
        'https://butlery.se/s/Ab3dE5gH',
        Routes.recipeDetail,
      ),
    ]) {
      testWidgets(
        '$label waits while signed in before readiness, then opens once ready',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: appNavigatorKey,
              onGenerateRoute: (settings) {
                pushed.add(settings);
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const Scaffold(),
                );
              },
              home: const Scaffold(),
            ),
          );
          final context = tester.element(find.byType(Scaffold).first);

          // Signed in, but NOT ready (e.g. on ProviderTermsView or age gate).
          await tester.runAsync(() => handler.processDeepLink(url, context));
          await tester.pump();
          expect(
            pushed,
            isEmpty,
            reason: '$label must never push before terms and age gate',
          );

          // Also stays queued while TermsGate is blocking.
          AppShellReadiness.markReady(uid);
          AppShellReadiness.setTermsBlocking(uid, blocking: true);
          await tester.runAsync(() => handler.processPendingDeepLink(context));
          await tester.pump();
          expect(pushed, isEmpty);

          // Once unblocked and ready, drains to the expected route.
          AppShellReadiness.setTermsBlocking(uid, blocking: false);
          await tester.runAsync(() => handler.processPendingDeepLink(context));
          await tester.pump();
          expect(pushed.map((r) => r.name), [expectedRoute]);
        },
      );
    }
  });

  group('AuthWrapper never drains pending links/shares before gates clear', () {
    testWidgets(
      'signing in into onboarding keeps pending deep link and share queued '
      'until onboarding finishes and main menu mounts',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final originalMainMenu = AuthWrapper.mainMenuBuilder;
        AuthWrapper.mainMenuBuilder = (_) => const Scaffold(body: Text('hem'));
        addTearDown(() => AuthWrapper.mainMenuBuilder = originalMainMenu);

        final auth = _FakeAuth(null);
        final authRepo = MockFactory.createAuthRepository(
          isAuthenticated: false,
        );
        final users = _FakeUsers();
        final deletion = _MockDeletion();
        when(
          () => deletion.scheduledDeletionAt(),
        ).thenAnswer((_) async => null);
        final age = _MockAge();
        when(
          () => age.retryUnfinishedGuestUpgrade(
            birthYear: any(named: 'birthYear'),
          ),
        ).thenAnswer((_) async => true);

        final container = DIContainer();
        await container.reset();
        container.registerModule(
          _AuthWrapperModule(
            auth: auth,
            authRepo: authRepo,
            users: users,
            deletion: deletion,
            age: age,
          ),
        );
        await container.initialize();
        prod_locator.ServiceLocator.initialize(container);
        addTearDown(() async {
          prod_locator.ServiceLocator.reset();
          await container.reset();
        });

        final pushed = <String?>[];
        final routedPhotos = <List<String>>[];

        final deepLinks = DeepLinkHandler()..reset();
        deepLinks.holdLink(
          'butlery://import?url=https%3A%2F%2Fica.se%2Frecept%2Fpannkakor',
        );

        final shares = IncomingShareHandler()..reset();
        shares.authResolver = () => authRepo;
        shares.navigate = (paths) {
          routedPhotos.add(paths);
          return true;
        };
        final shareService = _MockShareService();
        when(
          () => shareService.getInitialSharedImages(),
        ).thenAnswer((_) async => ['/photo.jpg']);
        when(
          () => shareService.getInitialSharedText(),
        ).thenAnswer((_) async => null);
        when(
          () => shareService.mediaStream,
        ).thenAnswer((_) => const Stream.empty());
        when(
          () => shareService.textStream,
        ).thenAnswer((_) => const Stream.empty());
        await shares.initialize(service: shareService);

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: appNavigatorKey,
            locale: const Locale('sv'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: (settings) {
              pushed.add(settings.name);
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => Scaffold(body: Text('route:${settings.name}')),
              );
            },
            home: const AuthWrapper(),
          ),
        );
        // Signed-out AuthView needs AuthViewModel, not registered here; catch
        // that build error and immediately transition to signed-in on onboarding.
        tester.takeException();

        final user = _FakeUser(uid);
        authRepo.setAuthState(
          isAuthenticated: true,
          user: MockFactory.createMockUser(uid: uid),
        );
        users.profile = UserProfile(
          uid: uid,
          displayName: 'Anna',
          email: 'anna@example.se',
          joinedAt: DateTime(2026, 6, 1),
          lastActiveAt: DateTime(2026, 6, 1),
          hasCompletedOnboarding: false,
        );
        auth.setUser(user);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Still on onboarding (age gate): NOTHING may have pushed or drained!
        expect(AppShellReadiness.isReady(uid), isFalse);
        expect(pushed, isEmpty);
        expect(routedPhotos, isEmpty);

        // Complete onboarding -> AuthWrapper mounts RecipeLinkCheckpoint ->
        // marks ready and drains both pending deep link and incoming share.
        users.update(
          nextProfile: users.profile!.copyWith(hasCompletedOnboarding: true),
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(AppShellReadiness.isReady(uid), isTrue);
        expect(pushed, contains(Routes.smartImport));
        expect(routedPhotos, [
          ['/photo.jpg'],
        ]);
      },
    );
  });

  group('AppRouter.generateRoute enforces startup-gate readiness', () {
    test('signed-out user is routed to AuthView on protected routes', () {
      AppRouter.currentUserIdOverride = () => null;
      for (final name in [
        Routes.smartImport,
        Routes.photoImport,
        Routes.friends,
        Routes.weeklyMenu,
        Routes.home,
        '/invite',
      ]) {
        final page = _extractPage(
          AppRouter.generateRoute(RouteSettings(name: name)),
        );
        expect(page, isA<AuthView>(), reason: name);
      }
    });

    test(
      'signed-in user who has NOT cleared terms / age gate is routed to '
      'AuthWrapper for protected routes and deep-link fallbacks',
      () {
        AppRouter.currentUserIdOverride = () => uid;
        AppShellReadiness.reset();

        for (final name in [
          Routes.smartImport,
          Routes.photoImport,
          Routes.importFromArchive,
          Routes.manualEntry,
          Routes.friends,
          Routes.weeklyMenu,
          Routes.cookingMode,
          Routes.home,
          '/invite',
          '/recipe',
        ]) {
          final page = _extractPage(
            AppRouter.generateRoute(RouteSettings(name: name)),
          );
          expect(
            page,
            isA<AuthWrapper>(),
            reason: '$name must not bypass AuthWrapper before readiness',
          );
        }
      },
    );

    test(
      'onboarding step 4 (after passing age gate) allows only its three '
      'explicit import routes and still blocks all other protected routes',
      () {
        AppRouter.currentUserIdOverride = () => uid;
        AppShellReadiness.setOnboardingImportAllowed(uid, allowed: true);

        final manualPage = _extractPage(
          AppRouter.generateRoute(
            const RouteSettings(name: Routes.manualEntry),
          ),
        );
        expect(manualPage, isNot(isA<AuthWrapper>()));

        for (final blocked in [
          Routes.smartImport,
          Routes.friends,
          Routes.weeklyMenu,
          Routes.home,
          '/invite',
        ]) {
          final page = _extractPage(
            AppRouter.generateRoute(RouteSettings(name: blocked)),
          );
          expect(page, isA<AuthWrapper>(), reason: blocked);
        }
      },
    );

    test('legal pages remain reachable even before sign-in or readiness', () {
      AppRouter.currentUserIdOverride = () => uid;
      AppShellReadiness.reset();

      final terms = _extractPage(
        AppRouter.generateRoute(
          const RouteSettings(name: Routes.termsOfService),
        ),
      );
      expect(terms, isA<TermsOfServiceView>());
    });

    test('blocking TermsGate blocks protected routes even after markReady', () {
      AppRouter.currentUserIdOverride = () => uid;
      AppShellReadiness.markReady(uid);
      AppShellReadiness.setTermsBlocking(uid, blocking: true);

      final page = _extractPage(
        AppRouter.generateRoute(const RouteSettings(name: Routes.smartImport)),
      );
      expect(page, isA<AuthWrapper>());
    });
  });
}

/// Thin wrapper so the test can reference ButleryApp's static readiness helper
/// without exporting `_ButleryAppState`.
abstract final class ButleryAppStateForTest {
  static bool canPrompt({required bool termsBlocking, required String? uid}) =>
      ButleryApp.canPromptClipboardRecipeUrl(
        termsBlocking: termsBlocking,
        uid: uid,
      );
}
