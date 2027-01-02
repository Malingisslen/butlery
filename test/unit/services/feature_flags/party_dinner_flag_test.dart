// Flags that stay off until their views exist and the privacy policy names what
// they store: a party's guests (BUT-2546) and several usual weeks (BUT-2539);
// and the two-week menu (BUT-2548), off until approved.

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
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

  test('the code default handed to Remote Config is off', () async {
    final remote = _MockRemoteConfig();
    when(() => remote.setDefaults(any())).thenAnswer((_) async {});
    when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);

    await FeatureFlagService(remoteConfig: remote).initialize();

    final defaults =
        verify(() => remote.setDefaults(captureAny())).captured.single
            as Map<String, dynamic>;
    expect(defaults[FeatureFlags.enablePartyDinner], isFalse);
    expect(defaults[FeatureFlags.enableUsualWeeks], isFalse);
    expect(defaults[FeatureFlags.enableTwoWeekMenu], isFalse);
  });

  test('the switch is off when nothing answers for it', () {
    expect(partyDinnerEnabled(), isFalse);
    expect(twoWeekMenuEnabled(), isFalse);
  });
}
