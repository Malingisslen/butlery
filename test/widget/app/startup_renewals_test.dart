/// The questions at start: raised terms first, then renewed consents
/// (BUT-2681, BUT-465).
library;

import 'dart:async';

import 'package:butlery/app/startup_renewals.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/widgets/consent/consent_renewal_dialog.dart';
import 'package:butlery/widgets/consent/terms_renewal_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  late MockConsentService consents;
  late MockUserService user;
  late List<String> accepted;
  late bool frameAsked;
  late Future<void> Function(String uid) acceptTerms;

  final terms = find.byType(TermsRenewalDialog);
  final renewal = find.byType(ConsentRenewalDialog);
  final yes = find.byKey(const ValueKey('termsRenewal.accept'));
  final later = find.byKey(const ValueKey('termsRenewal.later'));

  setUp(() {
    consents = MockConsentService();
    user = MockUserService();
    accepted = [];
    acceptTerms = (uid) async => accepted.add(uid);
    when(() => user.currentUserId).thenReturn('anna');
    when(() => user.termsPending).thenReturn(false);
    when(consents.needsTermsAcceptance).thenAnswer((_) async => true);
    when(consents.needsConsentRenewal).thenAnswer((_) async => false);
    when(
      () => consents.readConsent(refresh: any(named: 'refresh')),
    ).thenAnswer((_) async => null);
  });

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const Text('hem'),
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Text('route ${settings.name}'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.text('hem'));
    askStartupRenewals(
      consentService: consents,
      userService: user,
      acceptTerms: (uid) => acceptTerms(uid),
      currentContext: () => context,
    );
    await tester.idle();
    frameAsked = tester.binding.hasScheduledFrame;
    await tester.pumpAndSettle();
  }

  testWidgets('a question due on a still screen asks for its own frame', (
    tester,
  ) async {
    await start(tester);

    expect(frameAsked, isTrue);
    expect(terms, findsOneWidget);
  });

  testWidgets('a yes to raised terms is saved for the person asked', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('Vi har uppdaterat våra användarvillkor'), findsOneWidget);

    await tester.tap(yes);
    await tester.pumpAndSettle();

    expect(accepted, ['anna']);
    expect(terms, findsNothing);
  });

  testWidgets('"Senare" saves nothing', (tester) async {
    await start(tester);

    await tester.tap(later);
    await tester.pumpAndSettle();

    expect(accepted, isEmpty);
    expect(terms, findsNothing);
  });

  testWidgets('the terms can be read before answering', (tester) async {
    await start(tester);

    await tester.tap(find.byKey(const ValueKey('termsRenewal.read')));
    await tester.pumpAndSettle();
    expect(find.text('route ${Routes.termsOfService}'), findsOneWidget);

    Navigator.of(
      tester.element(find.text('route ${Routes.termsOfService}')),
    ).pop();
    await tester.pumpAndSettle();
    expect(terms, findsOneWidget);
    expect(accepted, isEmpty);
  });

  testWidgets('a yes that was not saved says so and can be tried again', (
    tester,
  ) async {
    acceptTerms = (_) async => throw Exception('refused');
    await start(tester);

    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(terms, findsOneWidget);
    expect(
      find.text('Godkännandet kunde inte sparas. Försök igen.'),
      findsOneWidget,
    );

    acceptTerms = (uid) async => accepted.add(uid);
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(accepted, ['anna']);
    expect(terms, findsNothing);
  });

  testWidgets('while the yes is being saved nothing else can be opened or '
      'closed', (tester) async {
    final saved = Completer<void>();
    acceptTerms = (_) => saved.future;
    await start(tester);
    await tester.tap(yes);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('termsRenewal.read')));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('route ${Routes.termsOfService}'), findsNothing);
    expect(terms, findsOneWidget);

    saved.complete();
    await tester.pumpAndSettle();
    expect(terms, findsNothing);
    expect(find.text('hem'), findsOneWidget);
  });

  testWidgets('both due: the terms first, then the consents', (tester) async {
    when(consents.needsConsentRenewal).thenAnswer((_) async => true);
    await start(tester);
    expect(terms, findsOneWidget);
    expect(renewal, findsNothing);

    await tester.tap(yes);
    await tester.pumpAndSettle();

    expect(terms, findsNothing);
    expect(renewal, findsOneWidget);
  });

  testWidgets('current terms and an old consent: the consent question alone', (
    tester,
  ) async {
    when(consents.needsTermsAcceptance).thenAnswer((_) async => false);
    when(consents.needsConsentRenewal).thenAnswer((_) async => true);
    await start(tester);

    expect(terms, findsNothing);
    expect(renewal, findsOneWidget);
  });

  testWidgets('nothing due: no question', (tester) async {
    when(consents.needsTermsAcceptance).thenAnswer((_) async => false);
    await start(tester);

    expect(terms, findsNothing);
    expect(renewal, findsNothing);
  });

  testWidgets('a Google or Apple account on its own terms page is not asked', (
    tester,
  ) async {
    when(() => user.termsPending).thenReturn(true);
    await start(tester);

    expect(terms, findsNothing);
  });

  testWidgets('someone who signed out during the check is not asked', (
    tester,
  ) async {
    when(consents.needsTermsAcceptance).thenAnswer((_) async {
      when(() => user.currentUserId).thenReturn(null);
      return true;
    });
    await start(tester);

    expect(terms, findsNothing);
  });

  testWidgets('a yes after an account switch is never saved for the new '
      'account', (tester) async {
    await start(tester);
    when(() => user.currentUserId).thenReturn('bertil');

    await tester.tap(yes);
    await tester.pumpAndSettle();

    // The repository refuses anna's id while bertil is signed in.
    expect(accepted, ['anna']);
  });

  testWidgets('a new person after the terms question gets no consent question '
      'meant for the one before', (tester) async {
    when(consents.needsConsentRenewal).thenAnswer((_) async => true);
    await start(tester);
    when(() => user.currentUserId).thenReturn('bertil');

    await tester.tap(later);
    await tester.pumpAndSettle();

    expect(renewal, findsNothing);
  });
}
