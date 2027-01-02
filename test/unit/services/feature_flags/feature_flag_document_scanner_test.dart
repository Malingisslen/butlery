// The document scanner is on in code; Remote Config can switch it off.

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/document_scan_service.dart';

class _CountingScanner implements DocumentScanner {
  int calls = 0;

  @override
  Future<ScannedFiles?> scan({required int maxPages}) async {
    calls++;
    return null;
  }

  @override
  Future<void> cleanUp() async {}
}

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

void main() {
  late _MockRemoteConfig remote;

  setUp(() {
    remote = _MockRemoteConfig();
    when(() => remote.setDefaults(any())).thenAnswer((_) async {});
    when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);
  });

  setUpAll(
    () => registerFallbackValue(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 1),
        minimumFetchInterval: Duration.zero,
      ),
    ),
  );

  test('the code default handed to Remote Config is true', () async {
    await FeatureFlagService(remoteConfig: remote).initialize();

    final defaults =
        verify(() => remote.setDefaults(captureAny())).captured.single
            as Map<String, dynamic>;
    expect(defaults[FeatureFlags.enableDocumentScanner], isTrue);
  });

  test('Remote Config can switch it off', () {
    when(() => remote.getBool('enable_document_scanner')).thenReturn(false);

    expect(
      FeatureFlagService(
        remoteConfig: remote,
      ).isEnabled(FeatureFlags.enableDocumentScanner),
      isFalse,
    );
  });

  test('the scanner service follows the flag', () async {
    for (final on in [true, false]) {
      when(() => remote.getBool('enable_document_scanner')).thenReturn(on);
      final scanner = _CountingScanner();

      await DocumentScanService.withFlags(
        FeatureFlagService(remoteConfig: remote),
        scanner: scanner,
        platformSupported: true,
      ).scanPages(maxPages: 1);

      expect(scanner.calls, on ? 1 : 0, reason: 'flag $on');
    }
  });
}
