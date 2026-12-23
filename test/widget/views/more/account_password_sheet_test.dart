/// Lösenord under Konto & säkerhet, a sheet over the account page (Mer del
/// 5b): the change goes through reauthentication and then the new password,
/// a mismatch never reaches the service, and (BUT-2166) the field's eye shows
/// the ACTION a tap takes — an open eye while the password is hidden, a
/// struck eye while it is shown.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/views/more/account_password_sheet.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import 'package:butlery/widgets/auth/password_rule_tick.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';
import 'account_sheet_test_host.dart';

class _MockAuthMfaService extends Mock implements AuthMfaService {}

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
      openAccountSheet(tester, showAccountPasswordSheet);

  IconData? glyphOf(WidgetTester tester, Finder button) => tester
      .widget<ButleryIcon>(
        find.descendant(of: button, matching: find.byType(ButleryIcon)),
      )
      .icon;

  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextField),
  );

  Finder changeButton() =>
      find.widgetWithText(ElevatedButton, l10n.accountSecurityChangePassword);

  Future<void> fillAndSubmit(
    WidgetTester tester, {
    required String confirm,
  }) async {
    await tester.enterText(field('accountPassword.current'), 'gammalt123');
    await tester.enterText(field('accountPassword.new'), 'nyttLosen123');
    await tester.enterText(field('accountPassword.confirm'), confirm);
    await tester.ensureVisible(changeButton());
    await tester.tap(changeButton());
    await tester.pumpAndSettle();
  }

  testWidgets('the eye swaps to a struck eye once the password is shown', (
    tester,
  ) async {
    await openSheet(tester);

    final show = find.byTooltip(l10n.tooltipShowPassword).first;
    expect(glyphOf(tester, show), ButleryIcons.eye);

    await tester.tap(show);
    await tester.pumpAndSettle();

    final hide = find.byTooltip(l10n.tooltipHidePassword);
    expect(hide, findsOneWidget);
    expect(glyphOf(tester, hide), ButleryIcons.eyeOff);
  });

  testWidgets('leaving with a typed new password asks first', (tester) async {
    await openSheet(tester);

    await tester.enterText(field('accountPassword.new'), 'hemligt123');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10n.unsavedChangesTitle), findsOneWidget);
    expect(find.byType(AccountPasswordSheet), findsOneWidget);
  });

  testWidgets(
    'a drag down does not close the sheet or drop the typed password',
    (
      tester,
    ) async {
      await openSheet(tester);
      await tester.enterText(field('accountPassword.new'), 'hemligt123');
      await tester.pump();

      await tester.drag(
        find.text(l10n.accountSecurityChangePassword).first,
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AccountPasswordSheet), findsOneWidget);
      expect(
        tester.widget<TextField>(field('accountPassword.new')).controller?.text,
        'hemligt123',
      );
    },
  );

  testWidgets('an untouched form closes without asking', (tester) async {
    await openSheet(tester);

    await tester.tap(find.byKey(const ValueKey('accountSheet.cancel')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.unsavedChangesTitle), findsNothing);
    expect(find.byType(AccountPasswordSheet), findsNothing);
  });

  testWidgets('the rule line names the length the form really enforces, and '
      'the confirm field says what it repeats', (tester) async {
    await openSheet(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('accountPassword.rule')),
        matching: find.text(l10n.passwordRuleHint),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.accountSecurityRepeatNewPassword), findsOneWidget);
  });

  testWidgets('the rule gets its tick once the new password meets it', (
    tester,
  ) async {
    await openSheet(tester);
    final newField = find.byKey(const ValueKey('accountPassword.new'));
    expect(find.byKey(PasswordRuleTick.tickKey), findsNothing);

    await tester.enterText(newField, 'kort');
    await tester.pump();
    expect(find.byKey(PasswordRuleTick.tickKey), findsNothing);

    await tester.enterText(newField, 'nyttLosen12345');
    await tester.pump();
    expect(find.byKey(PasswordRuleTick.tickKey), findsOneWidget);
  });

  testWidgets('the repeated password says it matches only once it does', (
    tester,
  ) async {
    await openSheet(tester);
    final confirm = find.byKey(const ValueKey('accountPassword.confirm'));
    final mark = find.descendant(
      of: confirm,
      matching: find.text(l10n.passwordsMatch),
    );

    await tester.enterText(field('accountPassword.new'), 'nyttLosen123');
    await tester.pump();
    expect(mark, findsNothing);

    await tester.enterText(field('accountPassword.confirm'), 'nyttLosen12');
    await tester.pump();
    expect(mark, findsNothing);

    await tester.enterText(field('accountPassword.confirm'), 'nyttLosen123');
    await tester.pump();
    expect(mark, findsOneWidget);
    expect(
      find.descendant(of: confirm, matching: find.byIcon(ButleryIcons.check)),
      findsOneWidget,
    );

    await tester.enterText(field('accountPassword.new'), 'annat');
    await tester.pump();
    expect(mark, findsNothing);
  });

  testWidgets('the sheet is headed Lösenord', (tester) async {
    await openSheet(tester);

    expect(find.text(l10n.settingsAccountPassword), findsOneWidget);
  });

  testWidgets('reauthenticates with the current password, then changes it', (
    tester,
  ) async {
    when(
      () => auth.reauthenticateWithPassword('gammalt123'),
    ).thenAnswer((_) async => true);
    when(
      () => auth.changePassword('nyttLosen123'),
    ).thenAnswer((_) async => true);

    await openSheet(tester);
    await fillAndSubmit(tester, confirm: 'nyttLosen123');

    verifyInOrder([
      () => auth.reauthenticateWithPassword('gammalt123'),
      () => auth.changePassword('nyttLosen123'),
    ]);
    // The sheet closes and the page underneath says so.
    expect(find.byType(AccountPasswordSheet), findsNothing);
    expect(find.text(l10n.accountSecurityPasswordChanged), findsOneWidget);
  });

  testWidgets('a mismatching confirmation never reaches the service', (
    tester,
  ) async {
    await openSheet(tester);
    await fillAndSubmit(tester, confirm: 'annat123456');

    verifyNever(() => auth.reauthenticateWithPassword(any()));
    verifyNever(() => auth.changePassword(any()));
    // Said in the sheet, without Försök igen: the form fixes it.
    final failure = find.byType(InlineError);
    expect(
      find.descendant(
        of: failure,
        matching: find.text(l10n.accountSecurityPasswordMismatch),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: failure, matching: find.text(l10n.commonRetry)),
      findsNothing,
    );
    expect(find.byType(AccountPasswordSheet), findsOneWidget);
    expect(find.text(l10n.accountSecurityPasswordChanged), findsNothing);
  });

  testWidgets('a later outcome replaces an earlier failure', (tester) async {
    when(
      () => auth.reauthenticateWithPassword('gammalt123'),
    ).thenAnswer((_) async => true);
    when(
      () => auth.changePassword('nyttLosen123'),
    ).thenAnswer((_) async => true);

    await openSheet(tester);
    await fillAndSubmit(tester, confirm: 'annat123456');
    expect(find.text(l10n.accountSecurityPasswordMismatch), findsOneWidget);

    await fillAndSubmit(tester, confirm: 'nyttLosen123');

    expect(find.text(l10n.accountSecurityPasswordMismatch), findsNothing);
    expect(find.text(l10n.accountSecurityPasswordChanged), findsOneWidget);
  });

  testWidgets('the sheet fits at 320 dp and 200 % text', (tester) async {
    useLargeTextOnSmallPhone(tester);

    await openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text(l10n.accountSecurityCurrentPassword), findsOneWidget);
    await tester.ensureVisible(changeButton());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(l10n.accountSecurityChangePassword), findsOneWidget);
  });
}
