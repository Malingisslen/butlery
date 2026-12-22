/// BUT-2586: an open network breaker is released when the network returns.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/upload/upload_models.dart';
import 'package:butlery/services/upload/upload_retry_manager.dart';

class _FakeConnectivity extends Fake
    with ChangeNotifier
    implements ConnectivityMonitoringService {
  bool _online = true;

  @override
  bool get isFullyConnected => _online;

  void goOnline() => _set(true);

  void goOffline() => _set(false);

  void _set(bool online) {
    _online = online;
    notifyListeners();
  }
}

void main() {
  late _FakeConnectivity connectivity;
  late UploadRetryManager manager;

  void openBreaker(ImageUploadErrorType type) {
    while (!manager.isCircuitBreakerOpen(type)) {
      manager.recordFailure(type);
    }
  }

  setUp(() {
    connectivity = _FakeConnectivity();
    manager = UploadRetryManager()
      ..initializeConnectivityMonitoring(connectivity);
  });

  test('a reconnect releases the network and server breakers', () {
    connectivity.goOffline();
    openBreaker(ImageUploadErrorType.network);
    openBreaker(ImageUploadErrorType.server);

    connectivity.goOnline();

    expect(manager.isCircuitBreakerOpen(ImageUploadErrorType.network), isFalse);
    expect(manager.isCircuitBreakerOpen(ImageUploadErrorType.server), isFalse);
  });

  test('the breaker stays open while the network is gone', () {
    openBreaker(ImageUploadErrorType.network);

    connectivity.goOffline();

    expect(manager.isCircuitBreakerOpen(ImageUploadErrorType.network), isTrue);
  });

  test('a notification without a reconnect leaves the breaker open', () {
    openBreaker(ImageUploadErrorType.network);

    connectivity.goOnline();

    expect(manager.isCircuitBreakerOpen(ImageUploadErrorType.network), isTrue);
  });
}
