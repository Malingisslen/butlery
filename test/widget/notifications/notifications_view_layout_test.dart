import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/notification_history_entry.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/views/notifications/notifications_view.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

/// Notiser B+C (Malin 2026-12-07): day headings, a dot on unread rows,
/// "Välj" in the top bar and a swipe that removes one row with Ångra.
void main() {
  late MockNotificationService service;

  NotificationHistoryEntry entry(
    String id,
    String title,
    DateTime sentAt, {
    bool opened = false,
  }) => NotificationHistoryEntry(
    id: id,
    notificationId: 'notif-$id',
    category: 'social',
    type: 'comment',
    data: {'title': title},
    sentAt: sentAt,
    opened: opened,
  );

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() {
    service = MockNotificationService();
    final now = DateTime.now();
    when(
      () => service.getNotificationHistory(
        limit: any(named: 'limit'),
        before: any(named: 'before'),
      ),
    ).thenAnswer(
      (_) async => [
        entry('a', 'Idag olast', now),
        entry('b', 'Gammal last', DateTime(2020, 1, 2), opened: true),
      ],
    );
    when(
      () => service.deleteHistoryNotifications(any()),
    ).thenAnswer((_) async => 1);
    if (GetIt.instance.isRegistered<NotificationService>()) {
      GetIt.instance.unregister<NotificationService>();
    }
    GetIt.instance.registerSingleton<NotificationService>(service);
  });

  tearDown(() {
    if (GetIt.instance.isRegistered<NotificationService>()) {
      GetIt.instance.unregister<NotificationService>();
    }
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const NotificationsView(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('rows sit under I dag and Tidigare, and only unread has a dot', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('I DAG'), findsOneWidget);
    expect(find.text('TIDIGARE'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification-unread-dot')),
      findsOneWidget,
    );
    expect(find.textContaining('Långtryck'), findsNothing);
  });

  testWidgets('Välj in the top bar enters selection', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('butlery-select-enter')));
    await tester.pumpAndSettle();

    expect(find.text('0 markerade'), findsOneWidget);
  });

  testWidgets('a swipe removes the row at once; the delete waits for Ångra', (
    tester,
  ) async {
    await open(tester);

    await tester.drag(find.text('Idag olast'), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(find.text('Idag olast'), findsNothing);
    expect(find.text('Ångra'), findsOneWidget);
    verifyNever(() => service.deleteHistoryNotifications(any()));

    await tester.pumpAndSettle(const Duration(seconds: 8));
    verify(() => service.deleteHistoryNotifications(['a'])).called(1);
  });
}
