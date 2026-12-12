import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/widgets/menu/group_menu_poll_starter.dart';

import '../../infrastructure/helpers/field_finder.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/di/test_service_locator.dart';

class _MockMessaging extends Mock implements MessagingService {}

void main() {
  late _MockMessaging messaging;

  setUp(() async {
    messaging = _MockMessaging();
    prod_di.ServiceLocator.initialize(DIContainer());
    TestServiceLocator.registerSingleton<MessagingService>(messaging);
  });

  tearDown(() async {
    prod_di.ServiceLocator.reset();
    await TestServiceLocator.reset();
  });

  Future<void> pumpStarter(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => startGroupMenuPoll(
              context,
              conversationId: 'conv-1',
              creatorId: 'user-1',
            ),
            child: const Text('start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  testWidgets('opens the chat poll dialog and sends the poll to the '
      'conversation', (tester) async {
    when(
      () => messaging.sendPollMessage(
        conversationId: any(named: 'conversationId'),
        pollData: any(named: 'pollData'),
      ),
    ).thenAnswer((_) async {});
    await pumpStarter(tester);

    await tester.enterText(
      fieldLabelled('Fråga', type: TextField),
      'Vad blir det på måndag?',
    );
    await tester.enterText(
      fieldLabelled('Alternativ 1', type: TextField),
      'Tacos',
    );
    await tester.enterText(
      fieldLabelled('Alternativ 2', type: TextField),
      'Soppa',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Skapa omröstning'));
    await tester.pumpAndSettle();

    final sent =
        verify(
              () => messaging.sendPollMessage(
                conversationId: 'conv-1',
                pollData: captureAny(named: 'pollData'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(sent['question'], 'Vad blir det på måndag?');
    expect(find.text('Omröstningen finns nu i chatten.'), findsOne);
  });

  testWidgets('a cancelled dialog sends nothing', (tester) async {
    await pumpStarter(tester);
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    verifyNever(
      () => messaging.sendPollMessage(
        conversationId: any(named: 'conversationId'),
        pollData: any(named: 'pollData'),
      ),
    );
  });

  testWidgets('a failed send offers Försök igen, which sends the same poll '
      'again', (tester) async {
    when(
      () => messaging.sendPollMessage(
        conversationId: any(named: 'conversationId'),
        pollData: any(named: 'pollData'),
      ),
    ).thenAnswer((_) async => throw Exception('offline'));
    await pumpStarter(tester);

    await tester.enterText(
      fieldLabelled('Fråga', type: TextField),
      'Vad blir det?',
    );
    await tester.enterText(
      fieldLabelled('Alternativ 1', type: TextField),
      'Tacos',
    );
    await tester.enterText(
      fieldLabelled('Alternativ 2', type: TextField),
      'Soppa',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Skapa omröstning'));
    await tester.pumpAndSettle();

    expect(find.text('Omröstningen kunde inte skapas.'), findsOne);
    final retry = find.text('Försök igen');
    expect(retry, findsOne);
    await tester.tap(retry);
    await tester.pumpAndSettle();

    verify(
      () => messaging.sendPollMessage(
        conversationId: 'conv-1',
        pollData: any(named: 'pollData'),
      ),
    ).called(2);
  });
}
