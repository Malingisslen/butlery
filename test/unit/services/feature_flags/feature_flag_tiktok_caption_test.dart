// Reading TikTok and Instagram captions and splitting them in the app are on in
// code; Remote Config can switch each off.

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

  for (final flag in {
    FeatureFlags.enableTikTokCaption: 'enable_tiktok_caption',
    FeatureFlags.enableInstagramCaption: 'enable_instagram_caption',
    FeatureFlags.enableOwnTextSplit: 'enable_own_text_split',
  }.entries) {
    test('${flag.value}: the code default handed to Remote Config is true, '
        'under the name Remote Config is told to flip', () async {
      final remote = _MockRemoteConfig();
      when(() => remote.setDefaults(any())).thenAnswer((_) async {});
      when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
      when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);

      await FeatureFlagService(remoteConfig: remote).initialize();

      final defaults =
          verify(() => remote.setDefaults(captureAny())).captured.single
              as Map<String, dynamic>;
      expect(flag.key, flag.value);
      expect(defaults[flag.value], isTrue);
    });
  }

  test('enable_ai_page_lines is off in code, until Remote Config turns it '
      'on (BUT-2609)', () async {
    final remote = _MockRemoteConfig();
    when(() => remote.setDefaults(any())).thenAnswer((_) async {});
    when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);

    await FeatureFlagService(remoteConfig: remote).initialize();

    final defaults =
        verify(() => remote.setDefaults(captureAny())).captured.single
            as Map<String, dynamic>;
    expect(FeatureFlags.enableAiPageLines, 'enable_ai_page_lines');
    expect(defaults['enable_ai_page_lines'], isFalse);
  });
}
