// ignore_for_file: subtype_of_sealed_class

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/interfaces/notification_analytics_repository.dart';
import 'package:butlery/services/notifications/modules/notification_analytics_manager.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class _MockAnalyticsRepo extends Mock
    implements NotificationAnalyticsRepository {}

void main() {
  test(
    'delivery updates go to the repository passed to the constructor',
    () async {
      final repo = _MockAnalyticsRepo();
      when(() => repo.updateDelivery(any(), any())).thenAnswer((_) async {});
      final manager = NotificationAnalyticsManager(
        userId: 'u1',
        repository: repo,
      );

      await manager.recordNotificationFailed(
        notificationId: 'n1',
        errorCode: 'unregistered',
      );

      final written =
          verify(() => repo.updateDelivery('n1', captureAny())).captured.single
              as Map<String, dynamic>;
      expect(written['status'], 'failed');
      expect(written['errorCode'], 'unregistered');
    },
  );

  group('engagement summary', () {
    Future<Map<String, dynamic>> summary(List<String> statuses) async {
      final repo = _MockAnalyticsRepo();
      when(() => repo.getDeliveriesForUser(any(), any())).thenAnswer(
        (_) async => [
          for (final s in statuses) _Doc({'status': s}),
        ],
      );
      when(() => repo.getEngagementsForUser(any(), any())).thenAnswer(
        (_) async => [
          _Doc({'action': 'opened'}),
        ],
      );
      return NotificationAnalyticsManager(
        userId: 'u1',
        repository: repo,
      ).getUserEngagementSummary();
    }

    test('counts only delivered notifications as received', () async {
      final result = await summary(['delivered', 'delivered', 'failed']);

      expect(result['notifications_received'], 2);
      expect(result['open_rate'], 0.5);
    });

    test('with nothing received every rate is zero', () async {
      final result = await summary(const []);

      expect(result['open_rate'], 0.0);
      expect(result['engagement_rate'], 0.0);
      expect(result['dismissal_rate'], 0.0);
    });
  });
}

class _Doc extends Fake implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Doc(this._data);

  final Map<String, dynamic> _data;

  @override
  Map<String, dynamic> data() => _data;
}
