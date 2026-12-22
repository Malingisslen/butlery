// Reading TikTok captions is on in code; Remote Config can switch it off.

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

void main() {
  setUpAll(
    () => registerFallbackValue(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 1),
        minimumFetchInterval: Duration.zero,
      ),
    ),
  );

  test('the code default handed to Remote Config is true, under the name '
      'Remote Config is told to flip', () async {
    final remote = _MockRemoteConfig();
    when(() => remote.setDefaults(any())).thenAnswer((_) async {});
    when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);

    await FeatureFlagService(remoteConfig: remote).initialize();

    final defaults =
        verify(() => remote.setDefaults(captureAny())).captured.single
            as Map<String, dynamic>;
    expect(FeatureFlags.enableTikTokCaption, 'enable_tiktok_caption');
    expect(defaults['enable_tiktok_caption'], isTrue);
  });
}
