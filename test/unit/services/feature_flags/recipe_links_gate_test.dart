/// Open recipe links in the share sheet (BUT-681) need both the finished feature and the Remote Config
/// flag, and only the gate asks for the flag.
library;

import 'dart:io';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

class _MockFlags extends Mock implements FeatureFlagService {}

void main() {
  setUpAll(
    () => registerFallbackValue(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 1),
        minimumFetchInterval: Duration.zero,
      ),
    ),
  );

  _MockFlags flag(bool value) {
    final flags = _MockFlags();
    when(
      () => flags.isEnabled(FeatureFlags.enableRecipeLinks),
    ).thenReturn(value);
    return flags;
  }

  test('the flag alone does not turn on a build that is not finished', () {
    final flags = flag(true);
    expect(
      RecipeLinksGate(featureFlags: () => flags).isOn,
      recipeLinksComplete,
    );
  });

  test('an unfinished build ignores the flag', () {
    final flags = flag(true);
    expect(
      RecipeLinksGate(featureFlags: () => flags, complete: false).isOn,
      isFalse,
    );
    verifyNever(() => flags.isEnabled(any()));
  });

  test('a finished build follows the flag', () {
    for (final value in [true, false]) {
      final flags = flag(value);
      expect(
        RecipeLinksGate(featureFlags: () => flags, complete: true).isOn,
        value,
      );
    }
  });

  test('without a flag service it is off', () {
    expect(
      RecipeLinksGate(featureFlags: () => null, complete: true).isOn,
      isFalse,
    );
  });

  test('the code default handed to Remote Config is false', () async {
    final remote = _MockRemoteConfig();
    when(() => remote.setDefaults(any())).thenAnswer((_) async {});
    when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);
    await FeatureFlagService(remoteConfig: remote).initialize();

    final defaults =
        verify(() => remote.setDefaults(captureAny())).captured.single
            as Map<String, dynamic>;
    expect(defaults['enable_recipe_links'], isFalse);
  });

  test('nothing but the gate reads the raw flag, nor skips the constant', () {
    const home = {
      'lib/services/feature_flags/feature_flag_service.dart',
      'lib/services/feature_flags/recipe_links_gate.dart',
    };
    final rawFlag = RegExp(
      r'enableRecipeLinks|enable_recipe_links|'
      r'RecipeLinksGate\([^;]*complete:',
    );
    final readers = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (rawFlag.hasMatch(file.readAsStringSync()))
            file.path.replaceAll(r'\', '/'),
    ];

    expect(readers.toSet(), home);
  });
}
