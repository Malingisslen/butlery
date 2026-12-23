/// TR::FLOW::06::byt-epost::omverifiering-bada under BUT-2171 = A (Malin,
/// 2026-10-07): Firebase's flow is kept, so only the new address confirms
/// and the current one is told afterwards with a way to undo. The form is a
/// sheet over Konto & säkerhet (Mer del 5b).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/views/more/account_email_sheet.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';
import 'account_sheet_test_host.dart';

class _MockAuthMfaService extends Mock implements AuthMfaService {}

/// An account without a password (BUT-916 C7).
class _ProviderOnlyAuth extends mocks.MockAuthService {
  _ProviderOnlyAuth(this.provider);

  /// Null: the account's provider is not offered on this platform.
  final SignInProvider? provider;
  final reauthentications = <Completer<ProviderSignInOutcome>>[];

  @override
  bool get hasPasswordSignIn => false;

  @override
  SignInProvider? reauthenticationProvider({bool forDeletion = false}) =>
      provider;

  @override
  Future<ProviderSignInOutcome> reauthenticateWithProvider(
    SignInProvider provider,
  ) {
    final sheet = Completer<ProviderSignInOutcome>();
    reauthentications.add(sheet);
    return sheet.future;
  }
}

void main() {
  final l10n = AppLocalizationsSv();
  late mocks.MockAuthService auth;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    auth = MockFactory.createAuthService(
      isAuthenticated: true,
      currentUser: MockFactory.createMockUser(
        uid: 'test-user-123',
        email: 'gammal@example.com',
      ),
    );
    TestServiceLocator.registerMock<AuthService>(auth);
    final mfa = _MockAuthMfaService();
    when(() => mfa.hasMfaEnabled()).thenAnswer((_) async => false);
    when(() => mfa.getEnrolledFactors()).thenAnswer((_) async => []);
    TestServiceLocator.registerMock<AuthMfaService>(mfa);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> openSheet(WidgetTester tester) =>
      openAccountSheet(tester, showAccountEmailSheet);

  Future<void> enterEmailChange(
    WidgetTester tester,
    String password,
    String newEmail,
  ) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('accountEmail.password')),
        matching: find.byType(TextField),
      ),
      password,
    );
    await tester.enterText(
      find.byKey(const ValueKey('accountEmail.newEmail')),
      newEmail,
    );
  }

  Finder changeButton() =>
      find.widgetWithText(ElevatedButton, l10n.accountSecurityChangeEmail);

  testWidgets(
    'tells how the change is confirmed before asking, then sends the link '
    'to the new address only after reauthentication',
    (tester) async {
      when(
        () => auth.reauthenticateWithPassword('hemligt'),
      ).thenAnswer((_) async => true);
      when(
        () => auth.changeEmail('ny@example.com'),
      ).thenAnswer((_) async => true);

      await openSheet(tester);

      expect(find.text(l10n.settingsAccountEmail), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('accountEmail.changeHow')))
            .data,
        l10n.accountSecurityEmailChangeHow,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('accountEmail.current')))
            .textSpan!
            .toPlainText(),
        '${l10n.accountSecurityEmailNow}gammal@example.com',
      );

      await enterEmailChange(tester, 'hemligt', 'ny@example.com');
      await tester.ensureVisible(changeButton());
      await tester.tap(changeButton());
      await tester.pumpAndSettle();

      verifyInOrder([
        () => auth.reauthenticateWithPassword('hemligt'),
        () => auth.changeEmail('ny@example.com'),
      ]);
      // The sheet closes and the page underneath says the link went out.
      expect(find.byType(AccountEmailSheet), findsNothing);
      expect(find.text(l10n.accountSecurityEmailVerificationSent), findsOne);
    },
  );

  testWidgets('a refused reauthentication never asks for the change', (
    tester,
  ) async {
    when(
      () => auth.reauthenticateWithPassword(any()),
    ).thenAnswer((_) async => false);

    await openSheet(tester);

    await enterEmailChange(tester, 'fel', 'ny@example.com');
    await tester.ensureVisible(changeButton());
    await tester.tap(changeButton());
    await tester.pumpAndSettle();

    verify(() => auth.reauthenticateWithPassword('fel')).called(1);
    verifyNever(() => auth.changeEmail(any()));
    // Said in the sheet, which stays open with what was typed.
    expect(
      find.descendant(
        of: find.byType(InlineError),
        matching: find.text(l10n.accountSecurityEmailChangeFailed),
      ),
      findsOneWidget,
    );
    expect(find.byType(AccountEmailSheet), findsOneWidget);
    expect(find.text('ny@example.com'), findsOneWidget);
    expect(find.text(l10n.accountSecurityEmailVerificationSent), findsNothing);
  });

  testWidgets('a failure without a known cause offers Försök igen, which '
      'runs the change again', (tester) async {
    when(
      () => auth.reauthenticateWithPassword('hemligt'),
    ).thenAnswer((_) async => true);
    // AuthService gives no cause the first time, so retrying can help.
    var attempts = 0;
    when(
      () => auth.changeEmail('ny@example.com'),
    ).thenAnswer((_) async => ++attempts > 1);

    await openSheet(tester);
    await enterEmailChange(tester, 'hemligt', 'ny@example.com');
    await tester.ensureVisible(changeButton());
    await tester.tap(changeButton());
    await tester.pumpAndSettle();

    final retry = find.descendant(
      of: find.byType(InlineError),
      matching: find.text(l10n.commonRetry),
    );
    expect(retry, findsOneWidget);

    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.byType(AccountEmailSheet), findsNothing);
    expect(find.text(l10n.accountSecurityEmailVerificationSent), findsOne);
  });

  group('an account without a password (BUT-916 C7)', () {
    void use(_ProviderOnlyAuth providerAuth) {
      providerAuth.setAuthState(
        isAuthenticated: true,
        currentUser: MockFactory.createMockUser(
          uid: 'test-user-123',
          email: 'gammal@example.com',
        ),
      );
      TestServiceLocator.registerMock<AuthService>(providerAuth);
    }

    testWidgets('where its provider is not offered, the change says it '
        'cannot be confirmed here and the button is off', (tester) async {
      use(_ProviderOnlyAuth(null));
      await openSheet(tester);

      expect(
        find.text(l10n.accountSecurityEmailCannotConfirmHere),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('accountEmail.password')), findsNothing);
      final button = tester.widget<ElevatedButton>(changeButton());
      expect(button.onPressed, isNull);
    });

    testWidgets('a second tap while the sheet is open starts nothing', (
      tester,
    ) async {
      final providerAuth = _ProviderOnlyAuth(SignInProvider.google);
      use(providerAuth);
      await openSheet(tester);
      expect(
        find.text(l10n.accountSecurityEmailProviderReauth('Google')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('accountEmail.newEmail')),
        'ny@example.com',
      );
      await tester.ensureVisible(changeButton());

      await tester.tap(changeButton());
      await tester.pump();
      await tester.tap(changeButton(), warnIfMissed: false);
      await tester.pump();

      expect(providerAuth.reauthentications, hasLength(1));
      providerAuth.reauthentications.single.complete(
        ProviderSignInOutcome.cancelled,
      );
      await tester.pumpAndSettle();
    });

    Future<_ProviderOnlyAuth> submitThroughGoogle(WidgetTester tester) async {
      final providerAuth = _ProviderOnlyAuth(SignInProvider.google);
      use(providerAuth);
      when(
        () => providerAuth.changeEmail(any()),
      ).thenAnswer((_) async => true);
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('accountEmail.newEmail')),
        'ny@example.com',
      );
      await tester.ensureVisible(changeButton());
      await tester.tap(changeButton());
      await tester.pump();
      return providerAuth;
    }

    testWidgets('a cancelled sheet changes nothing', (tester) async {
      final providerAuth = await submitThroughGoogle(tester);
      providerAuth.reauthentications.single.complete(
        ProviderSignInOutcome.cancelled,
      );
      await tester.pumpAndSettle();

      verifyNever(() => providerAuth.changeEmail(any()));
      expect(
        find.text(l10n.accountSecurityEmailVerificationSent),
        findsNothing,
      );
    });

    testWidgets('a failed sheet changes nothing', (tester) async {
      final providerAuth = await submitThroughGoogle(tester);
      providerAuth.reauthentications.single.complete(
        ProviderSignInOutcome.failed,
      );
      await tester.pumpAndSettle();

      verifyNever(() => providerAuth.changeEmail(any()));
      expect(
        find.text(l10n.accountSecurityEmailVerificationSent),
        findsNothing,
      );
    });

    testWidgets('a confirmed sheet sends the change without a password', (
      tester,
    ) async {
      final providerAuth = await submitThroughGoogle(tester);
      providerAuth.reauthentications.single.complete(
        ProviderSignInOutcome.signedIn,
      );
      await tester.pumpAndSettle();

      verify(() => providerAuth.changeEmail('ny@example.com')).called(1);
      verifyNever(() => providerAuth.reauthenticateWithPassword(any()));
      expect(
        find.text(l10n.accountSecurityEmailVerificationSent),
        findsOneWidget,
      );
    });
  });

  testWidgets('the sheet fits at 320 dp and 200 % text', (tester) async {
    useLargeTextOnSmallPhone(tester);

    await openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text(l10n.accountSecurityNewEmail), findsOneWidget);
    await tester.ensureVisible(changeButton());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(l10n.accountSecurityChangeEmail), findsOneWidget);
  });

  group('closing with a half-typed address', () {
    testWidgets('Back asks before throwing the typed address away', (
      tester,
    ) async {
      await openSheet(tester);
      await enterEmailChange(tester, '', 'ny@example.com');
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(l10n.unsavedChangesTitle), findsOneWidget);
      expect(find.byType(AccountEmailSheet), findsOneWidget);
    });

    testWidgets('Avbryt asks too', (tester) async {
      await openSheet(tester);
      await enterEmailChange(tester, '', 'ny@example.com');
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('accountSheet.cancel')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.unsavedChangesTitle), findsOneWidget);
      expect(find.byType(AccountEmailSheet), findsOneWidget);
    });

    testWidgets('a drag down does not close the sheet', (tester) async {
      await openSheet(tester);
      await enterEmailChange(tester, '', 'ny@example.com');
      await tester.pump();

      await tester.drag(
        find.text(l10n.settingsAccountEmail),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AccountEmailSheet), findsOneWidget);
      expect(find.text('ny@example.com'), findsOneWidget);
    });

    testWidgets('an untouched form closes without asking', (tester) async {
      await openSheet(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(l10n.unsavedChangesTitle), findsNothing);
      expect(find.byType(AccountEmailSheet), findsNothing);
      expect(find.text(accountSheetOpener), findsOneWidget);
    });
  });
}
