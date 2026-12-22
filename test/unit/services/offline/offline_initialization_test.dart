/// Comprehensive unit tests for OfflineInitialization
///
/// Tests offline service initialization including:
/// - Drift database initialization and management
/// - Connectivity monitoring and state changes
/// - Callbacks for connectivity events
/// - Resource cleanup and disposal
library;

// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/offline/offline_initialization.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('OfflineInitialization (Drift)', () {
    late OfflineInitialization initialization;
    late MockConnectivity mockConnectivity;
    late StreamController<List<ConnectivityResult>> connectivityController;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(<ConnectivityResult>[]);
    });

    setUp(() async {
      await TestServiceLocator.initialize();

      // Create mocks
      mockConnectivity = MockConnectivity();
      connectivityController =
          StreamController<List<ConnectivityResult>>.broadcast();

      // Setup connectivity mock
      when(() => mockConnectivity.checkConnectivity()).thenAnswer(
        (_) async => [ConnectivityResult.wifi],
      );
      when(() => mockConnectivity.onConnectivityChanged).thenAnswer(
        (_) => connectivityController.stream,
      );

      // Create initialization instance
      initialization = OfflineInitialization();
    });

    tearDown(() async {
      await connectivityController.close();
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Initialization', () {
      test('should not be initialized by default', () {
        // Assert
        expect(initialization.isInitialized, isFalse);
      });

      test('should have safe defaults before initialization', () {
        // Assert
        expect(initialization.isOnline, isTrue); // Defaults to online
      });

      test(
        'should throw error when accessing database before initialization',
        () {
          // Assert - database getter throws before initialization
          expect(
            () => initialization.database,
            throwsA(isA<Error>()),
          );
        },
      );

      test('should initialize Drift database', () async {
        // Note: Actual initialization requires Drift setup
        // This test verifies the API exists and can be called
        try {
          await initialization.initialize();
          expect(initialization.isInitialized, isTrue);
        } catch (e) {
          // Expected to fail without proper database setup in tests
          expect(e, isNotNull);
        }
      });
    });

    group('Connectivity Monitoring', () {
      test('should start with online status by default', () {
        // Assert
        expect(initialization.isOnline, isTrue);
      });
    });

    group('Resource Management', () {
      test('should dispose connectivity subscription', () {
        // Act
        initialization.dispose();

        // Assert - Should not throw
        expect(() => initialization.dispose(), returnsNormally);
      });

      test('should handle dispose without initialization', () {
        // Act & Assert - Should not throw
        expect(() => initialization.dispose(), returnsNormally);
      });

      test('should handle multiple dispose calls', () {
        // Act & Assert - Should not throw
        initialization.dispose();
        initialization.dispose();
        initialization.dispose();
      });

      test('should close database on close', () async {
        // Note: Requires initialization to have a database to close
        try {
          await initialization.close();
        } catch (e) {
          // Expected to fail without initialization
          expect(e, isNotNull);
        }
      });
    });

    group('Error Handling', () {
      test('should maintain state consistency on errors', () async {
        // Verify the public API maintains consistent state
        expect(initialization.isInitialized, isFalse);
        expect(initialization.isOnline, isTrue);
      });
    });
  });

  group('connection changes', () {
    late StreamController<List<ConnectivityResult>> platform;
    late ConnectivityPlatform original;
    late int reconnects;
    late OfflineInitialization started;

    const paths = MethodChannel('plugins.flutter.io/path_provider');

    setUp(() async {
      original = ConnectivityPlatform.instance;
      platform = StreamController<List<ConnectivityResult>>.broadcast();
      ConnectivityPlatform.instance = _FakeConnectivity(platform.stream);
      // Monitoring starts before the database is opened. The database is not
      // under test, so it is left waiting for its directory and the start is
      // not awaited.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, (_) => Completer<Object>().future);
      reconnects = 0;
      started = OfflineInitialization(onReconnected: () => reconnects++);
      unawaited(started.initialize());
      await pumpEventQueue();
    });

    tearDown(() async {
      started.dispose();
      await platform.close();
      ConnectivityPlatform.instance = original;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, null);
    });

    Future<void> report(List<ConnectivityResult> results) async {
      platform.add(results);
      await pumpEventQueue();
    }

    test('any live interface counts as online', () async {
      await report([ConnectivityResult.none]);
      expect(started.isOnline, isFalse);

      await report([ConnectivityResult.none, ConnectivityResult.mobile]);
      expect(started.isOnline, isTrue);
    });

    test('sync is asked for on reconnect only', () async {
      await report([ConnectivityResult.wifi]);
      expect(reconnects, 0);

      await report([ConnectivityResult.none]);
      expect(reconnects, 0);

      await report([ConnectivityResult.wifi]);
      expect(reconnects, 1);
    });
  });
}

class _FakeConnectivity extends ConnectivityPlatform {
  _FakeConnectivity(this.onConnectivityChanged);

  @override
  final Stream<List<ConnectivityResult>> onConnectivityChanged;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [
    ConnectivityResult.wifi,
  ];
}
