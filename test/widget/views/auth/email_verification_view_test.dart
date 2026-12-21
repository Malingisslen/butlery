/// BUT-1340 AUTH-05: widget tests for EmailVerificationView.
///
/// Two contracts:
///   1. The unverified state renders the title, the user's email address, the
///      resend button, and a "continue anyway" dismiss link.
///   2. Tapping the dismiss link calls the onDismiss callback — the view must
///      not navigate itself; it delegates control to the caller.
///
/// The view resolves AuthService from ServiceLocator in initState. We wire it
/// via DIContainer + ServiceLocator.initialize(), the same pattern used by
/// settings_hub_food_tile_test.dart. AuthService has no ViewModel — state is
/// local (_isSending, _verified, _errorMessage) plus the service's isEmailVerified.
///
/// Would fail if: the title/email Text was removed, or if onDismiss stopped
///   being called when the "Fortsätt ändå" TextButton is tapped.
/// Won't break from: icon changes, padding tweaks, cooldown text rearrangement.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/auth/sign_out_guard.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/views/auth/email_verification_view.dart';
import 'package:butlery/views/more/account_email_sheet.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/status_indicators.dart';
import 'package:butlery/theme/app_theme.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';

const _testEmail = 'anna@example.com';

void main() {
  late MockAuthService authService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    ServiceLocator.reset();

    authService = MockAuthService();
    // Unverified state: the view should show the gate screen, not the
    // success screen.
    authService.setAuthState(isAuthenticated: true);
    // Stub the async methods that initState will schedule on the poll timer.
    when(() => authService.reloadUser()).thenAnswer((_) async {});
    when(() => authService.sendEmailVerification()).thenAnswer((_) async {});

    final container = DIContainer();
    container.container.registerSingleton<AuthService>(authService);
    ServiceLocator.initialize(container);
    ensureOfflineService();
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Widget buildView({VoidCallback? onDismiss}) => createLocalizedTestApp(
    wrapInScaffold: false,
    child: EmailVerificationView(
      email: _testEmail,
      onDismiss: onDismiss,
    ),
  );

  // ────────────────────────────────────────────────────────────────────────────
  // Test 1: unverified state renders the gate screen.
  //
  // Intent: when the user is not yet verified, the view shows the title text,
  // the destination email address, and the resend button — so the user knows
  // what to do next.
  //
  // Would fail if: the Column children were removed or the email Text widget
  //   was dropped.
  // ────────────────────────────────────────────────────────────────────────────
  testWidgets('shows title and email address in unverified state', (
    tester,
  ) async {
    await tester.pumpWidget(buildView());
    // One pump to process initState; don't pumpAndSettle because the view
    // has a 5-second polling Timer that would run forever.
    await tester.pump();

    final l10n = AppLocalizationsSv();

    expect(
      find.text(l10n.emailVerificationTitle),
      findsOneWidget,
      reason: 'Title must appear to tell the user what is happening.',
    );

    expect(
      find.textContaining(_testEmail),
      findsOneWidget,
      reason:
          'The destination email must be shown so the user knows where '
          'to look for the verification link.',
    );

    // Resend button is visible and not in "sending" (loading) state yet.
    expect(
      find.text(l10n.emailVerificationResend),
      findsOneWidget,
      reason: 'Resend button must be present in the initial state.',
    );

    // Dismiss link is present.
    expect(
      find.text(l10n.emailVerificationContinue),
      findsOneWidget,
      reason: '"Fortsätt ändå" link must let the user skip verification.',
    );
  });

  // BUT-2182: the screen carries the offline banner, as a status the user
  // cannot tap (Malin, 2026-10-03).
  testWidgets('the offline banner is a status, not a control', (tester) async {
    await tester.pumpWidget(buildView());
    await tester.pump();

    final banner = find.byType(OfflineIndicator);
    expect(banner, findsOneWidget);
    expect(tester.widget<OfflineIndicator>(banner).onTap, isNull);
  });

  // BUT-2182: the screen can show before a signed-in user's services are
  // registered, OfflineService among them.
  testWidgets('renders without an OfflineService registered', (tester) async {
    GetIt.instance.unregister<OfflineService>();

    await tester.pumpWidget(buildView());
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(OfflineIndicator), findsOneWidget);
    expect(
      find.text(AppLocalizationsSv().emailVerificationTitle),
      findsOneWidget,
    );
  });

  // ────────────────────────────────────────────────────────────────────────────
  // Test 2: tapping "Fortsätt ändå" calls onDismiss.
  //
  // Intent: the dismiss link must invoke the caller's callback — the view
  // itself must not navigate. If onDismiss is never called, the user cannot
  // leave the gate screen without verifying.
  //
  // Would fail if: the TextButton's onPressed removed the `widget.onDismiss?.call()`
  //   line, or if the button were replaced with a Navigator.pop() that bypasses
  //   the callback.
  // ────────────────────────────────────────────────────────────────────────────
  testWidgets('tapping dismiss link invokes the onDismiss callback', (
    tester,
  ) async {
    var dismissCount = 0;

    await tester.pumpWidget(buildView(onDismiss: () => dismissCount++));
    await tester.pump();

    final l10n = AppLocalizationsSv();
    await tester.tap(find.text(l10n.emailVerificationContinue));
    await tester.pump();

    expect(
      dismissCount,
      1,
      reason:
          'Tapping the continue-anyway button must call onDismiss '
          'exactly once so the caller can decide what to show next.',
    );
  });

  // P4-T6: the gate's envelope glyph is text.primary (onSurface), paper on
  // the dark page. cs.primary is ink in both schemes and vanished there
  // (tokens.json:54-57, :104-115).
  testWidgets('dark mode: the envelope glyph is paper, not ink', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Theme(
          data: AppTheme.darkTheme,
          child: const EmailVerificationView(email: _testEmail),
        ),
      ),
    );
    await tester.pump();

    final glyph = tester.widget<Icon>(
      find.byIcon(ButleryIcons.mail),
    );
    expect(glyph.color, AppTheme.darkTheme.colorScheme.onSurface);
    expect(glyph.color, isNot(AppTheme.darkTheme.colorScheme.primary));
  });

  // P5-U02 (auth-otp ERROR): a failed resend is the three-part inline error
  // (content-style-guide.md) in a live region with the alert role.
  // The service's own
  // text is never shown on its own.
  group('a failed resend', () {
    Future<void> failResend(
      WidgetTester tester, {
      String? serviceError,
      Object? thrown,
    }) async {
      authService.setAuthState(isAuthenticated: true, error: serviceError);
      when(
        () => authService.sendEmailVerification(),
      ).thenThrow(thrown ?? Exception('firebase: internal-error'));
      await tester.pumpWidget(buildView());
      await tester.pump();
      await tester.tap(find.text(AppLocalizationsSv().emailVerificationResend));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('says what happened and that the address is unchanged', (
      tester,
    ) async {
      await failResend(tester, serviceError: 'Ett oväntat fel uppstod');
      final l10n = AppLocalizationsSv();

      expect(find.byType(InlineError), findsOneWidget);
      expect(find.text(l10n.emailVerificationResendFailed), findsOneWidget);
      expect(find.text(l10n.emailVerificationAddressUnchanged), findsOneWidget);
      expect(find.text('Ett oväntat fel uppstod'), findsNothing);
      expect(find.textContaining('firebase'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
        findsWidgets,
      );
    });

    testWidgets('names a cause the user can act on', (tester) async {
      final l10n = AppLocalizationsSv();
      // The cause comes from the Firebase code, not from the service text.
      await failResend(
        tester,
        serviceError: 'unrelated text',
        thrown: FirebaseAuthException(code: 'too-many-requests'),
      );

      expect(
        find.text(
          l10n.emailVerificationResendFailedBecause(l10n.errorTooManyAttempts),
        ),
        findsOneWidget,
      );
    });
  });

  group('changing the address', () {
    testWidgets('the screen offers Byt e-postadress', (tester) async {
      await tester.pumpWidget(buildView());
      await tester.pump();

      final link = find.byKey(const ValueKey('emailVerification.changeEmail'));
      expect(link, findsOneWidget);
      expect(
        find.descendant(of: link, matching: find.text('Byt e-postadress')),
        findsOneWidget,
      );

      await tester.tap(link);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(AccountEmailSheet), findsOneWidget);
    });
  });

  group('signing out', () {
    late SignOutGuard Function() originalFactory;
    late _QueueSource source;

    setUp(() {
      originalFactory = AuthActionHandler.guardFactory;
      source = _QueueSource(PendingChanges.none);
      AuthActionHandler.guardFactory = () =>
          SignOutGuard(authService: _SignedInAuth(), source: source);
    });

    tearDown(() => AuthActionHandler.guardFactory = originalFactory);

    Future<void> tapSignOut(WidgetTester tester) async {
      await tester.pumpWidget(buildView());
      await tester.pump();
      final link = find.byKey(const ValueKey('emailVerification.signOut'));
      expect(link, findsOneWidget);
      expect(
        find.descendant(of: link, matching: find.text('Logga ut')),
        findsOneWidget,
      );
      await tester.tap(link);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('with nothing waiting the link signs out at once', (
      tester,
    ) async {
      await tapSignOut(tester);

      expect(authService.signOutCalls, 1);
    });

    testWidgets('with unsaved changes it asks first and "Vänta" keeps the '
        'session and the queue', (tester) async {
      source.pending = const PendingChanges(recipeChanges: 2, imageUploads: 0);
      await tapSignOut(tester);

      expect(find.text('2 ändringar har inte sparats'), findsOneWidget);
      expect(authService.signOutCalls, 0);

      await tester.tap(find.text('Vänta på synk'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(authService.signOutCalls, 0);
      expect(source.discarded, isEmpty);
    });

    testWidgets('"Logga ut och släng" discards the queue, then signs out', (
      tester,
    ) async {
      source.pending = const PendingChanges(recipeChanges: 2, imageUploads: 0);
      await tapSignOut(tester);

      await tester.tap(find.text('Logga ut och släng ändringarna'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(source.discarded, ['anna']);
      expect(authService.signOutCalls, 1);
    });
  });
}

class _SignedInAuth extends Mock implements AuthService {
  @override
  String? get currentUserId => 'anna';
}

class _QueueSource implements PendingChangesSource {
  _QueueSource(this.pending);

  PendingChanges pending;
  final List<String> discarded = [];

  @override
  Future<PendingChanges> read(String userId) async => pending;

  @override
  Future<void> discard(String userId) async {
    discarded.add(userId);
    pending = PendingChanges.none;
  }
}
