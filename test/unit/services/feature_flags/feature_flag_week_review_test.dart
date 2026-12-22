// "Hur gick veckan" is on in code; Remote Config can switch it off.

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';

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
    expect(defaults[FeatureFlags.enableWeekReview], isTrue);
  });

  test('Remote Config can switch it off', () {
    when(() => remote.getBool('enable_week_review')).thenReturn(false);

    expect(
      FeatureFlagService(
        remoteConfig: remote,
      ).isEnabled(FeatureFlags.enableWeekReview),
      isFalse,
    );
  });
}
