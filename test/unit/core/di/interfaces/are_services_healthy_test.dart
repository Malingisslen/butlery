import 'package:butlery/core/di/interfaces/service_health.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service implements HealthCheckable {
  _Service(this.healthy);

  final bool healthy;
  int checks = 0;

  @override
  Future<bool> healthCheck() async {
    checks++;
    return healthy;
  }

  @override
  String get healthStatus => '';
}

void main() {
  group('areServicesHealthy', () {
    test('accepts healthy services and ones that cannot say', () async {
      expect(
        await areServicesHealthy({'a': _Service(true), 'b': Object()}),
        isTrue,
      );
    });

    test('refuses an unhealthy service and asks no further', () async {
      final later = _Service(true);

      expect(
        await areServicesHealthy({'a': _Service(false), 'b': later}),
        isFalse,
      );
      expect(later.checks, 0);
    });

    test('refuses a missing service', () async {
      expect(await areServicesHealthy({'a': null}), isFalse);
    });
  });
}
