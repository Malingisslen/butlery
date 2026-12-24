/// The consent question at start (BUT-465). The terms are asked by TermsGate.
library;

import 'package:butlery/app/startup_renewals.dart';
import 'package:butlery/widgets/consent/consent_renewal_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  late MockConsentService consents;
  late MockUserService user;
  late bool frameAsked;

  final renewal = find.byType(ConsentRenewalDialog);

  setUp(() {
    consents = MockConsentService();
    user = MockUserService();
    when(() => user.currentUserId).thenReturn('anna');
    when(consents.needsConsentRenewal).thenAnswer((_) async => true);
    when(
      () => consents.readConsent(refresh: any(named: 'refresh')),
    ).thenAnswer((_) async => null);
  });

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(createLocalizedTestApp(child: const Text('hem')));
    await tester.pumpAndSettle();
    final context = tester.element(find.text('hem'));
    askConsentRenewal(
      consentService: consents,
      userService: user,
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
    expect(renewal, findsOneWidget);
  });

  testWidgets('nothing due: no question', (tester) async {
    when(consents.needsConsentRenewal).thenAnswer((_) async => false);
    await start(tester);

    expect(renewal, findsNothing);
  });

  testWidgets('someone else signed in during the check gets no question meant '
      'for the one before', (tester) async {
    when(consents.needsConsentRenewal).thenAnswer((_) async {
      when(() => user.currentUserId).thenReturn('bertil');
      return true;
    });
    await start(tester);

    expect(renewal, findsNothing);
  });

  testWidgets('raised terms are not asked about here', (tester) async {
    await start(tester);

    verifyNever(consents.needsTermsAcceptance);
  });
}
