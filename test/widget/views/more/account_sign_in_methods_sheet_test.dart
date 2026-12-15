/// BUT-916 slice B: Inloggningssätt lists what the account signs in with and
/// adds or takes away Google, Apple and a password; the last method cannot
/// go, and a method is only dropped after the question is answered. It is a
/// sheet over Konto & säkerhet (Mer del 5b): a change closes it and the page
/// says what changed, a failure is said in the sheet.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/views/more/account_sign_in_methods_sheet.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';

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

  Future<MethodsAuth> pump(
    WidgetTester tester,
    Set<String> methods, {
    String? address = 'anna@example.com',
  }) => pumpSignInMethods(tester, methods, address: address);

  Finder inSheet(String text) => find.descendant(
    of: find.byType(AccountSignInMethodsSheet),
    matching: find.text(text),
  );

  testWidgets('a password account with Google shows each method and its '
      'action, and Apple can be linked', (tester) async {
    await pump(tester, {'password', 'google.com'});

    expect(find.text(sv.signInMethodsPassword), findsOneWidget);
    expect(find.text(sv.signInMethodsOn), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('anna@gmail.example'), findsOneWidget);
    expect(find.text(sv.signInMethodsUnlink), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text(sv.signInMethodsLink), findsOneWidget);
    expect(find.text(sv.signInMethodsLastOne), findsOneWidget);
  });

  testWidgets('a Google-only account cannot unlink Google and is offered a '
      'password', (tester) async {
    await pump(tester, {'google.com'});

    expect(find.text(sv.signInMethodsUnlink), findsNothing);
    expect(
      find.text(sv.signInMethodsOnlyProvider('Google')),
      findsOneWidget,
    );
    expect(find.text(sv.signInMethodsSetPassword), findsOneWidget);
  });

  testWidgets('linking Apple asks the account to link it and says so', (
    tester,
  ) async {
    final auth = await pump(tester, {'password'});

    await tester.tap(find.text(sv.signInMethodsLink).last);
    await tester.pumpAndSettle();

    expect(auth.linked, [SignInProvider.apple]);
    expect(find.byType(AccountSignInMethodsSheet), findsNothing);
    expect(find.text(sv.signInMethodsLinked('Apple')), findsOneWidget);
  });

  testWidgets('unlinking asks first, and answering no changes nothing', (
    tester,
  ) async {
    final auth = await pump(tester, {'password', 'google.com'});

    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    expect(find.text(sv.signInMethodsUnlinkTitle('Google')), findsOneWidget);
    expect(
      find.textContaining(sv.signInMethodsInsteadPassword),
      findsOneWidget,
    );

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    expect(auth.unlinked, isEmpty);
    expect(find.text(sv.signInMethodsUnlinkTitle('Google')), findsNothing);
  });

  testWidgets('confirming unlinks the method, and the row offers to link it '
      'again the next time the sheet opens', (tester) async {
    final auth = await pump(tester, {'password', 'google.com'});

    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();

    expect(auth.unlinked, [SignInProvider.google]);
    expect(find.byType(AccountSignInMethodsSheet), findsNothing);
    expect(find.text(sv.signInMethodsUnlinked('Google')), findsOneWidget);

    await tester.tap(find.text(accountSheetOpener));
    await tester.pumpAndSettle();
    expect(inSheet(sv.signInMethodsLink), findsNWidgets(2));
  });

  testWidgets('linking and unlinking ask for a fresh sign-in first, and '
      'closing it changes nothing', (tester) async {
    final auth = await pump(tester, {'password', 'google.com'});
    auth.reauthOutcome = ProviderSignInOutcome.cancelled;

    await tester.tap(find.text(sv.signInMethodsLink));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();

    expect(auth.reauthentications, 2);
    expect(auth.linked, isEmpty);
    expect(auth.unlinked, isEmpty);
  });

  testWidgets('a refused link tells the user why and links nothing', (
    tester,
  ) async {
    final auth = await pump(tester, {'password'});
    auth
      ..succeeds = false
      ..reason = sv.signInMethodsAlreadyUsed('Apple');

    await tester.tap(find.text(sv.signInMethodsLink).last);
    await tester.pumpAndSettle();

    // Said in the sheet, which stays open: a snackbar would sit under it.
    expect(
      find.descendant(
        of: find.byType(InlineError),
        matching: find.text(sv.signInMethodsAlreadyUsed('Apple')),
      ),
      findsOneWidget,
    );
    expect(find.byType(AccountSignInMethodsSheet), findsOneWidget);
    expect(find.text(sv.signInMethodsLinked('Apple')), findsNothing);
  });

  testWidgets('a new attempt clears the last failure', (tester) async {
    final auth = await pump(tester, {'password'});
    auth
      ..succeeds = false
      ..reason = sv.signInMethodsAlreadyUsed('Apple');
    await tester.tap(find.text(sv.signInMethodsLink).last);
    await tester.pumpAndSettle();
    expect(find.byType(InlineError), findsOneWidget);

    // The second try stops at the fresh sign-in, which says nothing.
    auth.reauthOutcome = ProviderSignInOutcome.cancelled;
    await tester.tap(find.text(sv.signInMethodsLink).last);
    await tester.pumpAndSettle();

    expect(find.byType(InlineError), findsNothing);
    expect(find.text(sv.signInMethodsAlreadyUsed('Apple')), findsNothing);
    expect(find.byType(AccountSignInMethodsSheet), findsOneWidget);
  });

  testWidgets('a cancelled retry of a failed unlink shows no stale failure', (
    tester,
  ) async {
    final auth = await pump(tester, {'password', 'google.com'});
    auth
      ..succeeds = false
      ..reason = sv.signInMethodsUnlinkFailed('Google');
    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();
    expect(find.byType(InlineError), findsOneWidget);

    // The retry stops at the fresh sign-in, which says nothing.
    auth.reauthOutcome = ProviderSignInOutcome.cancelled;
    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();

    expect(auth.unlinked, [SignInProvider.google]);
    expect(find.byType(InlineError), findsNothing);
    expect(find.text(sv.signInMethodsUnlinkFailed('Google')), findsNothing);
    expect(find.byType(AccountSignInMethodsSheet), findsOneWidget);
  });

  testWidgets('unlinking Apple where the app can revoke asks Apple\'s own '
      'sheet and says so', (tester) async {
    final auth = await pump(tester, {'password', 'apple.com'});
    auth.revokes = true;

    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(sv.signInMethodsUnlinkAppleAsks),
      findsOneWidget,
    );
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();

    expect(auth.reauthThrough, [SignInProvider.apple]);
    expect(auth.unlinked, [SignInProvider.apple]);
  });

  testWidgets('unlinking Apple where the app cannot revoke tells the user '
      'to remove Butlery at Apple', (tester) async {
    final auth = await pump(tester, {'password', 'apple.com'});

    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(sv.signInMethodsUnlinkAppleYourself),
      findsOneWidget,
    );
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();
    // The ordinary fresh sign-in, not Apple's sheet.
    expect(auth.reauthThrough, [SignInProvider.google]);
    expect(auth.unlinked, [SignInProvider.apple]);
  });

  testWidgets('unlinking Google never opens Apple\'s sheet, even where Apple '
      'could be revoked, and the dialog has no Apple text', (tester) async {
    final auth = await pump(tester, {'password', 'google.com', 'apple.com'});
    auth.revokes = true;

    await tester.tap(find.text(sv.signInMethodsUnlink).first);
    await tester.pumpAndSettle();
    expect(find.text(sv.signInMethodsUnlinkTitle('Google')), findsOneWidget);
    expect(find.textContaining(sv.signInMethodsUnlinkAppleAsks), findsNothing);
    expect(
      find.textContaining(sv.signInMethodsUnlinkAppleYourself),
      findsNothing,
    );
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();

    expect(auth.reauthThrough, [SignInProvider.google]);
    expect(auth.unlinked, [SignInProvider.google]);
  });

  testWidgets('without a password the dialog says which method is left, and '
      'no sign-in is asked before the answer', (tester) async {
    final auth = await pump(tester, {'google.com', 'apple.com'});

    await tester.tap(find.text(sv.signInMethodsUnlink).first);
    await tester.pumpAndSettle();

    expect(
      find.textContaining(sv.signInMethodsInsteadProvider('Apple')),
      findsOneWidget,
    );
    expect(auth.reauthentications, 0);
  });

  testWidgets('a refused unlink tells the user and keeps the method', (
    tester,
  ) async {
    final auth = await pump(tester, {'password', 'google.com'});
    auth
      ..succeeds = false
      ..reason = sv.signInMethodsUnlinkFailed('Google');

    await tester.tap(find.text(sv.signInMethodsUnlink));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.signInMethodsUnlink).last);
    await tester.pumpAndSettle();

    expect(find.text(sv.signInMethodsUnlinkFailed('Google')), findsOneWidget);
    expect(find.text(sv.signInMethodsUnlinked('Google')), findsNothing);
  });

  testWidgets('a failed fresh sign-in is shown and changes nothing', (
    tester,
  ) async {
    final auth = await pump(tester, {'password'});
    auth.reauthOutcome = ProviderSignInOutcome.failed;
    auth.reason = 'Inloggningen gick inte';

    await tester.tap(find.text(sv.signInMethodsLink).last);
    await tester.pumpAndSettle();

    expect(auth.linked, isEmpty);
    expect(find.text('Inloggningen gick inte'), findsOneWidget);
  });

  testWidgets('an account with no address says a password cannot be set', (
    tester,
  ) async {
    final auth = await pump(tester, {'apple.com'}, address: null);

    await tester.tap(find.text(sv.signInMethodsSetPassword));
    await tester.pumpAndSettle();

    expect(inSheet(sv.signInMethodsNoAddress), findsOneWidget);
    expect(auth.passwords, isEmpty);
  });

  testWidgets('the sheet fits at 320 dp and 200 % text', (tester) async {
    useLargeTextOnSmallPhone(tester);

    await pump(tester, {'password', 'google.com'});

    expect(tester.takeException(), isNull);
    expect(inSheet(sv.settingsSignInMethodsTitle), findsOneWidget);
    expect(inSheet('Google'), findsOneWidget);
    await tester.ensureVisible(inSheet(sv.signInMethodsLastOne));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
