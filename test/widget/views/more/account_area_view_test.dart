// Konto & säkerhet under Mer: e-post, lösenord and inloggningssätt are one
// list, each row with its state as the value and its own sheet (Mer del 5b),
// the two-step row says whether it is on, Logga ut is a full-width button last
// on the page that asks before it signs out, and deleting the account is no
// longer here (it moved to Integritet och data).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth/sign_out_guard.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/views/more/account_area_view.dart';
import 'package:butlery/views/more/account_email_sheet.dart';
import 'package:butlery/views/more/account_password_sheet.dart';
import 'package:butlery/views/more/account_sign_in_methods_sheet.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show MockAuthService;

class _MockUserService extends Mock implements UserService {}

class _MockReportService extends Mock implements ReportService {}

class _MockMfa extends Mock implements AuthMfaService {}

class _FakeAuthService extends Fake implements AuthService {
  @override
  String? get currentUserId => 'anna';
}

/// What the sheets read besides the methods themselves.
mixin _SheetReads on MockAuthService {
  @override
  bool get canUnlinkSignInMethod => true;

  @override
  bool isProviderOffered(SignInProvider provider) => true;

  @override
  String? providerAccountEmail(SignInProvider provider) => null;

  @override
  String? get currentUserEmail => 'anna@example.com';
}

/// An account made with Google and Apple, without a password.
class _ProviderAuth extends MockAuthService with _SheetReads {
  @override
  bool get hasPasswordSignIn => false;

  @override
  bool isProviderLinked(SignInProvider provider) => true;
}

/// A password account that has added Google.
class _MixedAuth extends MockAuthService with _SheetReads {
  @override
  bool get hasPasswordSignIn => true;

  @override
  bool isProviderLinked(SignInProvider provider) =>
      provider == SignInProvider.google;
}

/// A password account whose methods change while the page is open.
class _ChangingAuth extends MockAuthService {
  bool password = true;

  @override
  bool get hasPasswordSignIn => password;

  @override
  bool isProviderLinked(SignInProvider provider) => false;

  void dropPassword() {
    password = false;
    notifyListeners();
  }
}

class _EmptyQueue implements PendingChangesSource {
  @override
  Future<PendingChanges> read(String userId) async => PendingChanges.none;

  @override
  Future<void> discard(String userId) async {}
}

void main() {
  final sv = AppLocalizationsSv();
  late SignOutGuard Function() originalFactory;
  late DIContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    ServiceLocator.reset();

    final users = _MockUserService();
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'anna',
        displayName: 'Anna',
        email: 'anna@example.com',
        joinedAt: DateTime(2024, 1, 1),
        lastActiveAt: DateTime(2024, 1, 1),
      ),
    );
    final reports = _MockReportService();
    when(
      () => reports.ownReportStatus(),
    ).thenAnswer((_) async => OwnReportStatus.none);

    container = DIContainer();
    container.container.registerSingleton<UserService>(users);
    if (!container.container.isRegistered<OwnProfileReader>()) {
      registerUserServiceRoles(container.container);
    }
    container.container.registerSingleton<ReportService>(reports);
    ServiceLocator.initialize(container);

    originalFactory = AuthActionHandler.guardFactory;
    AuthActionHandler.guardFactory = () =>
        SignOutGuard(authService: _FakeAuthService(), source: _EmptyQueue());
  });

  tearDown(() async {
    AuthActionHandler.guardFactory = originalFactory;
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  /// [largeText]: a 320 dp phone at 200 % text.
  Future<List<String?>> pump(
    WidgetTester tester, {
    bool largeText = false,
  }) async {
    tester.view.physicalSize = largeText
        ? const Size(320, 800)
        : const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    if (largeText) tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final pushed = <String?>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const AccountAreaView(),
        onGenerateRoute: (settings) {
          pushed.add(settings.name);
          return MaterialPageRoute<void>(
            builder: (_) => const SizedBox.shrink(),
            settings: settings,
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    return pushed;
  }

  Finder valueOn(String row, String value) => find.descendant(
    of: find.ancestor(of: find.text(row), matching: find.byType(InkWell)),
    matching: find.text(value),
  );

  testWidgets('summarises the sign-in methods, and the password row says '
      'there is none for an account without a password', (tester) async {
    container.container.registerSingleton<AuthService>(_ProviderAuth());

    await pump(tester);

    expect(
      valueOn(sv.settingsSignInMethodsTitle, 'Google, Apple'),
      findsOneWidget,
    );
    expect(
      valueOn(sv.settingsAccountPassword, sv.settingsAccountPasswordNotSet),
      findsOneWidget,
    );
  });

  testWidgets('lists e-mail first when the account has a password, and the '
      'password row says it has one', (tester) async {
    container.container.registerSingleton<AuthService>(_MixedAuth());

    await pump(tester);

    expect(
      valueOn(
        sv.settingsSignInMethodsTitle,
        '${sv.signInMethodsEmailName}, Google',
      ),
      findsOneWidget,
    );
    expect(
      valueOn(sv.settingsAccountPassword, sv.settingsAccountPasswordSet),
      findsOneWidget,
    );
  });

  testWidgets('e-post, lösenord and inloggningssätt are one list in that '
      'order, before two-step verification', (tester) async {
    container.container.registerSingleton<AuthService>(_MixedAuth());

    await pump(tester);

    final tops = [
      sv.settingsAccountEmail,
      sv.settingsAccountPassword,
      sv.settingsSignInMethodsTitle,
      sv.settingsAccountTwoStep,
    ].map((label) => tester.getTopLeft(find.text(label)).dy).toList();
    expect(tops, orderedEquals([...tops]..sort()));
    expect(
      find.ancestor(
        of: find.text(sv.settingsSignInMethodsTitle),
        matching: find.byType(ButleryListSection),
      ),
      findsOneWidget,
    );
  });

  testWidgets('offers "logga ut från alla enheter" to Google and Apple '
      'accounts only (BUT-2481)', (tester) async {
    container.container.registerSingleton<AuthService>(_MixedAuth());
    await pump(tester);
    expect(find.text(sv.settingsSignOutEverywhereTitle), findsOneWidget);
    expect(find.text(sv.settingsSessionsSection.toUpperCase()), findsOneWidget);
  });

  testWidgets('hides the sessions row for a password-only account', (
    tester,
  ) async {
    container.container.registerSingleton<AuthService>(_ChangingAuth());
    await pump(tester);
    expect(find.text(sv.settingsSignOutEverywhereTitle), findsNothing);
    expect(find.text(sv.settingsSessionsSection.toUpperCase()), findsNothing);
  });

  testWidgets('asks before doing anything, and says the delay honestly', (
    tester,
  ) async {
    container.container.registerSingleton<AuthService>(_ProviderAuth());
    await pump(tester);

    await tester.tap(find.text(sv.settingsSignOutEverywhereTitle));
    await tester.pumpAndSettle();

    expect(find.text(sv.signOutEverywhereDialogTitle), findsOneWidget);
    expect(find.text(sv.signOutEverywhereDialogBody), findsOneWidget);
    expect(sv.signOutEverywhereDialogBody, contains('upp till en timme'));
  });

  testWidgets('follows a change made in the sign-in methods sheet', (
    tester,
  ) async {
    final auth = _ChangingAuth();
    container.container.registerSingleton<AuthService>(auth);
    await pump(tester);
    expect(find.text(sv.signInMethodsEmailName), findsOneWidget);
    expect(
      valueOn(sv.settingsAccountPassword, sv.settingsAccountPasswordSet),
      findsOneWidget,
    );

    auth.dropPassword();
    await tester.pumpAndSettle();

    expect(find.text(sv.signInMethodsEmailName), findsNothing);
    expect(
      valueOn(sv.settingsAccountPassword, sv.settingsAccountPasswordNotSet),
      findsOneWidget,
    );
  });

  testWidgets('shows the account email on its row', (tester) async {
    await pump(tester);

    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text(sv.settingsAccountEmail),
          matching: find.byType(InkWell),
        ),
        matching: find.text('anna@example.com'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the two-step row opens its page', (tester) async {
    final pushed = await pump(tester);

    await tester.tap(find.text(sv.settingsAccountTwoStep));
    await tester.pumpAndSettle();

    expect(pushed, [Routes.settingsAccountTwoStep]);
  });

  // Each sign-in row opens its own sheet, not a page. Without a password the
  // Lösenord row opens the sign-in methods, where a password is added.
  for (final (row, password, sheet, shown) in [
    (
      sv.settingsAccountEmail,
      true,
      AccountEmailSheet,
      sv.accountSecurityChangeEmail,
    ),
    (
      sv.settingsAccountPassword,
      true,
      AccountPasswordSheet,
      sv.accountSecurityChangePassword,
    ),
    (
      sv.settingsAccountPassword,
      false,
      AccountSignInMethodsSheet,
      sv.signInMethodsSetPassword,
    ),
    (
      sv.settingsSignInMethodsTitle,
      true,
      AccountSignInMethodsSheet,
      sv.signInMethodsPassword,
    ),
  ]) {
    testWidgets('"$row" opens $sheet (password: $password)', (tester) async {
      container.container.registerSingleton<AuthService>(
        password ? _MixedAuth() : _ProviderAuth(),
      );
      final pushed = await pump(tester);

      await tester.tap(find.text(row));
      await tester.pumpAndSettle();

      expect(pushed, isEmpty);
      expect(find.byType(sheet), findsOneWidget);
      expect(find.text(shown), findsOneWidget);
    });
  }

  testWidgets('the page fits at 320 dp and 200 % text', (tester) async {
    container.container.registerSingleton<AuthService>(_MixedAuth());
    await pump(tester, largeText: true);

    expect(tester.takeException(), isNull);
    expect(find.text(sv.settingsAccountEmail), findsOneWidget);
    expect(find.text(sv.settingsAccountPasswordSet), findsOneWidget);
  });

  testWidgets('Logga ut asks first and cancelling stays on the page', (
    tester,
  ) async {
    final pushed = await pump(tester);

    await tester.tap(find.text(sv.profileLogout));
    await tester.pumpAndSettle();
    expect(find.text(sv.profileLogoutConfirm), findsOneWidget);

    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();

    expect(find.text(sv.profileLogoutConfirm), findsNothing);
    expect(find.byType(AccountAreaView), findsOneWidget);
    expect(pushed, isEmpty);
  });

  testWidgets('deleting the account is not offered here any more', (
    tester,
  ) async {
    await pump(tester);

    // Positive control: the page is drawn.
    expect(find.text(sv.settingsAccountTwoStep), findsOneWidget);
    expect(find.text(sv.profileDeleteAccount), findsNothing);
  });

  testWidgets('Logga ut is a full-width outlined button with the sign-out '
      'glyph, last on the page', (tester) async {
    container.container.registerSingleton<AuthService>(_MixedAuth());
    await pump(tester);

    final button = find.ancestor(
      of: find.text(sv.profileLogout),
      matching: find.byType(OutlinedButton),
    );
    expect(button, findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.byIcon(ButleryIcons.logOut)),
      findsOneWidget,
    );
    // No list row carries it any more.
    expect(
      find.ancestor(
        of: find.text(sv.profileLogout),
        matching: find.byType(ButleryListRow),
      ),
      findsNothing,
    );
    final page = tester.getRect(find.byType(ListView));
    final rect = tester.getRect(button);
    expect(rect.width, greaterThan(page.width * 0.8));
    // Below every row, the sessions row included.
    expect(
      rect.top,
      greaterThan(
        tester.getBottomLeft(find.text(sv.settingsSignOutEverywhereTitle)).dy,
      ),
    );
  });

  group('the two-step row', () {
    Finder valueOnTwoStep(String value) => find.descendant(
      of: find.ancestor(
        of: find.text(sv.settingsAccountTwoStep),
        matching: find.byType(InkWell),
      ),
      matching: find.text(value),
    );

    testWidgets('says På when a second factor is enrolled', (tester) async {
      final mfa = _MockMfa();
      when(mfa.hasMfaEnabled).thenAnswer((_) async => true);
      container.container.registerSingleton<AuthMfaService>(mfa);

      await pump(tester);

      expect(valueOnTwoStep(sv.settingsAccountTwoStepOn), findsOneWidget);
      expect(valueOnTwoStep(sv.settingsAccountTwoStepOff), findsNothing);
    });

    testWidgets('says Av when none is enrolled', (tester) async {
      final mfa = _MockMfa();
      when(mfa.hasMfaEnabled).thenAnswer((_) async => false);
      container.container.registerSingleton<AuthMfaService>(mfa);

      await pump(tester);

      expect(valueOnTwoStep(sv.settingsAccountTwoStepOff), findsOneWidget);
      expect(valueOnTwoStep(sv.settingsAccountTwoStepOn), findsNothing);
    });

    testWidgets('shows no value when the status cannot be read', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text(sv.settingsAccountTwoStep), findsOneWidget);
      expect(find.text(sv.settingsAccountTwoStepOn), findsNothing);
      expect(find.text(sv.settingsAccountTwoStepOff), findsNothing);
    });

    testWidgets('reads the status again on the way back from its page', (
      tester,
    ) async {
      final mfa = _MockMfa();
      var enrolled = false;
      when(mfa.hasMfaEnabled).thenAnswer((_) async => enrolled);
      container.container.registerSingleton<AuthMfaService>(mfa);
      await pump(tester);
      expect(valueOnTwoStep(sv.settingsAccountTwoStepOff), findsOneWidget);

      await tester.tap(find.text(sv.settingsAccountTwoStep));
      await tester.pumpAndSettle();
      enrolled = true;
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      expect(valueOnTwoStep(sv.settingsAccountTwoStepOn), findsOneWidget);
    });
  });
}
