/// BUT-2586: the production registration of the upload service follows the
/// app's connectivity service, so a reconnect reaches its retry manager.
library;

import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';

class _MockStorageService extends Mock implements StorageService {}

class _FakeConnectivity extends Fake
    with ChangeNotifier
    implements ConnectivityMonitoringService {
  bool _online = true;

  bool get isListenedTo => hasListeners;

  @override
  bool get isFullyConnected => _online;

  void reconnect() {
    _online = false;
    notifyListeners();
    _online = true;
    notifyListeners();
  }
}

void main() {
  late GetIt container;
  late _MockStorageService storage;

  setUpAll(() => registerFallbackValue(File('fallback.jpg')));

  setUp(() async {
    container = GetIt.asNewInstance();
    addTearDown(container.reset);
    await ContentModule().configure(container);
    container.allowReassignment = true;
    storage = _MockStorageService();
    container.registerSingleton<StorageService>(storage);
  });

  test('the upload service listens to the connectivity service', () {
    final connectivity = _FakeConnectivity();
    container.registerSingleton<ConnectivityMonitoringService>(connectivity);
    expect(connectivity.isListenedTo, isFalse);

    container<ImageUploadService>();

    expect(connectivity.isListenedTo, isTrue);
  });

  test(
    'after a reconnect the upload service retries network failures again',
    () {
      final connectivity = _FakeConnectivity();
      container.registerSingleton<ConnectivityMonitoringService>(connectivity);
      Object? upload() => storage.uploadImageFile(
        any(),
        any(),
        onProgress: any(named: 'onProgress'),
      );

      when(upload).thenThrow(Exception('network down'));

      fakeAsync((async) {
        final service = container<ImageUploadService>();
        void send(String name, {required int retries}) {
          service.uploadImage(
            file: File(name),
            userId: 'user',
            maxRetryAttempts: retries,
          );
          async.elapse(const Duration(minutes: 1));
        }

        // Enough failures to open the network breaker.
        for (var i = 0; i < 10; i++) {
          send('open$i.jpg', retries: 0);
        }
        clearInteractions(storage);
        send('blocked.jpg', retries: 1);
        verify(upload).called(1);

        connectivity.reconnect();
        send('after.jpg', retries: 1);
        verify(upload).called(2);
      });
    },
  );

  test('the upload service resolves without a connectivity service', () {
    expect(container<ImageUploadService>(), isNotNull);
  });
}
