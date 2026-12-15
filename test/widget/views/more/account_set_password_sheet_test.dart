/// BUT-916 slice B: a password is added from Inloggningssätt. Asking for it is
/// a form, so it opens as a sheet over the sign-in methods sheet (Mer del 5c,
/// regel 72); the password is set only after a fresh sign-in.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/views/more/sign_in_method_dialogs.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import 'account_sheet_test_host.dart';
import 'sign_in_methods_test_support.dart';

void main() {
  final sv = AppLocalizationsSv();

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Finder setButton() =>
      find.widgetWithText(ElevatedButton, sv.signInMethodsSetPassword);

  Future<void> openPasswordSheet(WidgetTester tester) async {
    await tester.tap(find.text(sv.signInMethodsSetPassword));
    await tester.pumpAndSettle();
  }

  Future<void> typePasswords(WidgetTester tester, String a, String b) async {
    for (final entry in {
      'signInMethods.newPassword': a,
      'signInMethods.repeatPassword': b,
    }.entries) {
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey(entry.key)),
          matching: find.byType(TextField),
        ),
        entry.value,
      );
    }
    await tester.ensureVisible(setButton());
    await tester.tap(setButton());
    await tester.pumpAndSettle();
  }

  testWidgets('the password is asked for in a sheet, not a dialog', (
    tester,
  ) async {
    await pumpSignInMethods(tester, {'google.com'});
    await openPasswordSheet(tester);

    expect(find.byType(SetPasswordSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SetPasswordSheet),
        matching: find.text(
          sv.signInMethodsSetPasswordBody('anna@example.com'),
        ),
      ),
      findsOneWidget,
    );
    expect(setButton(), findsOneWidget);
  });

  testWidgets('a password that could not be set tells the user', (
    tester,
  ) async {
    final auth = await pumpSignInMethods(tester, {'google.com'});
    auth
      ..succeeds = false
      ..reason = sv.signInMethodsPasswordFailed;

    await openPasswordSheet(tester);
    await typePasswords(tester, 'hemligt-losen-123', 'hemligt-losen-123');

    expect(find.text(sv.signInMethodsPasswordFailed), findsOneWidget);
    expect(find.text(sv.signInMethodsPasswordSet), findsNothing);
  });

  testWidgets('a password is set after a fresh sign-in, and says so', (
    tester,
  ) async {
    final auth = await pumpSignInMethods(tester, {'google.com'});

    await openPasswordSheet(tester);
    await typePasswords(tester, 'hemligt-losen-123', 'hemligt-losen-123');

    expect(auth.reauthentications, 1);
    expect(auth.passwords, ['hemligt-losen-123']);
    expect(find.text(sv.signInMethodsPasswordSet), findsOneWidget);
  });

  testWidgets('no password is set when the fresh sign-in is closed', (
    tester,
  ) async {
    final auth = await pumpSignInMethods(tester, {'google.com'});
    auth.reauthOutcome = ProviderSignInOutcome.cancelled;

    await openPasswordSheet(tester);
    await typePasswords(tester, 'hemligt-losen-123', 'hemligt-losen-123');

    expect(auth.reauthentications, 1);
    expect(auth.passwords, isEmpty);
  });

  testWidgets('a repeat that does not match is turned back', (tester) async {
    final auth = await pumpSignInMethods(tester, {'google.com'});

    await openPasswordSheet(tester);
    await typePasswords(tester, 'hemligt-losen-123', 'hemligt-losen-124');

    expect(find.text(sv.accountSecurityPasswordMismatch), findsOneWidget);
    expect(find.byType(SetPasswordSheet), findsOneWidget);
    expect(auth.passwords, isEmpty);
  });

  testWidgets('a short password is turned back in the sheet and nothing is '
      'set', (tester) async {
    final auth = await pumpSignInMethods(tester, {'google.com'});

    await openPasswordSheet(tester);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('signInMethods.newPassword')),
        matching: find.byType(TextField),
      ),
      'kort',
    );
    await tester.ensureVisible(setButton());
    await tester.tap(setButton());
    await tester.pumpAndSettle();

    expect(find.text(sv.validationPasswordRule), findsOneWidget);
    expect(auth.passwords, isEmpty);
  });

  testWidgets('the sheet fits at 320 dp and 200 % text', (tester) async {
    useLargeTextOnSmallPhone(tester);
    await pumpSignInMethods(tester, {'google.com'});

    await tester.ensureVisible(find.text(sv.signInMethodsSetPassword));
    await tester.pumpAndSettle();
    await openPasswordSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(SetPasswordSheet), findsOneWidget);
    await tester.ensureVisible(setButton());
    await tester.pumpAndSettle();
    expect(setButton(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
