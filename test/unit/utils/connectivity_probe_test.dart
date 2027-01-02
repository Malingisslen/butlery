import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/mixins/firebase_service_mixin.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/connectivity_check.dart';
import 'package:butlery/repositories/interfaces/connectivity_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';

import '../../infrastructure/di/test_service_locator.dart';

class _Repository extends Mock implements ConnectivityRepository {}

class _Service with ErrorHandlingMixin, FirebaseServiceMixin {
  @override
  FirestoreRepository get firestoreRepository => throw UnimplementedError();

  @override
  Future<bool> ensureFirebaseInitialized() async => true;

  @override
  void handleUserError(String message) {}
}

void main() {
  final real = ConnectivityCheck.lookup;
  tearDown(() => ConnectivityCheck.lookup = real);

  /// What a resolver does with no network: a literal is answered, a name is
  /// not.
  Future<List<InternetAddress>> noNetwork(String host) async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return [literal];
    throw SocketException('Failed host lookup: $host');
  }

  test('no probe reads online without a network', () async {
    ConnectivityCheck.lookup = noNetwork;

    expect(await ConnectivityCheck.hasInternetConnection(), isFalse);
    expect(await ConnectivityCheck.hasRobustInternetConnection(), isFalse);
    expect(await ConnectivityCheck.hasEnhancedDNSResolution(), isFalse);
  });

  test('one host that answers is enough', () async {
    ConnectivityCheck.lookup = (host) => host == 'firestore.googleapis.com'
        ? Future.value([InternetAddress('10.0.0.1')])
        : noNetwork(host);

    expect(await ConnectivityCheck.hasRobustInternetConnection(), isTrue);
    expect(await ConnectivityCheck.hasEnhancedDNSResolution(), isTrue);
  });

  test('a resolver that never answers reads offline', () {
    fakeAsync((async) {
      ConnectivityCheck.lookup = (_) =>
          Completer<List<InternetAddress>>().future;
      bool? online;
      ConnectivityCheck.hasRobustInternetConnection().then((v) => online = v);

      async.elapse(const Duration(seconds: 20));

      expect(online, isFalse);
    });
  });

  test('the monitoring service reports the loss and the return', () {
    fakeAsync((async) {
      ConnectivityCheck.lookup = noNetwork;
      final service = ConnectivityMonitoringService(_Repository());
      var notified = 0;
      service.addListener(() => notified++);

      service.startMonitoring(includeFirebase: false);
      async.flushMicrotasks();
      expect(service.isConnectedToInternet, isFalse);

      ConnectivityCheck.lookup = (_) =>
          Future.value([InternetAddress('10.0.0.1')]);
      async.elapse(const Duration(seconds: 30));
      expect(service.isConnectedToInternet, isTrue);
      expect(notified, 2);

      service.dispose();
    });
  });

  group('when the database does not answer', () {
    setUp(() async {
      await TestServiceLocator.initialize();
      final repository = _Repository();
      when(repository.checkFirebaseConnection).thenAnswer((_) async => false);
      TestServiceLocator.registerMock<ConnectivityRepository>(repository);
      production.ServiceLocator.initialize(DIContainer());
    });
    tearDown(TestServiceLocator.reset);

    test('no network reads as none, without a Firebase failover', () async {
      ConnectivityCheck.lookup = noNetwork;

      expect(await ConnectivityCheck.hasFirebaseConnectivity(), isFalse);
      expect(
        await ConnectivityCheck.checkConnectivity(),
        ConnectivityResult.none,
      );
    });

    test('internet without any Firebase host reads as limited', () async {
      ConnectivityCheck.lookup = (host) => host == 'google.com'
          ? Future.value([InternetAddress('10.0.0.1')])
          : noNetwork(host);

      expect(await ConnectivityCheck.hasInternetConnection(), isTrue);
      expect(
        await ConnectivityCheck.checkConnectivity(),
        ConnectivityResult.limited,
      );
    });
  });

  /// How many times a failing operation is run.
  int attempts(Future<List<InternetAddress>> Function(String) resolver) {
    var calls = 0;
    fakeAsync((async) {
      ConnectivityCheck.lookup = resolver;
      _Service().executeFirebaseOperationWithDNSResilience<String>(() async {
        calls++;
        throw const SocketException('down');
      });
      async.elapse(const Duration(seconds: 30));
    });
    return calls;
  }

  test('a failed operation is retried only when a name resolves', () {
    expect(attempts(noNetwork), 1);
    expect(attempts((_) async => [InternetAddress('10.0.0.1')]), 3);
  });
}
