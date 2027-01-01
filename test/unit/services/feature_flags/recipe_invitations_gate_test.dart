/// Recipe invitations need both the finished feature and the Remote Config
/// flag, and only the gate asks for the flag.
library;

import 'dart:io';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';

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
      () => flags.isEnabled(FeatureFlags.enableRecipeInvitations),
    ).thenReturn(value);
    return flags;
  }

  test('this build is finished, so the flag alone decides', () {
    expect(recipeInvitationsComplete, isTrue);
    for (final value in [true, false]) {
      final flags = flag(value);
      expect(RecipeInvitationsGate(featureFlags: () => flags).isOn, value);
    }
  });

  test('an unfinished build ignores the flag', () {
    final flags = flag(true);
    expect(
      RecipeInvitationsGate(featureFlags: () => flags, complete: false).isOn,
      isFalse,
    );
    verifyNever(() => flags.isEnabled(any()));
  });

  test('a finished build follows the flag', () {
    for (final value in [true, false]) {
      final flags = flag(value);
      expect(
        RecipeInvitationsGate(featureFlags: () => flags, complete: true).isOn,
        value,
      );
    }
  });

  test('without a flag service it is off', () {
    expect(
      RecipeInvitationsGate(featureFlags: () => null, complete: true).isOn,
      isFalse,
    );
  });

  test('offline defaults match the five active features', () async {
    final remote = _MockRemoteConfig();
    when(() => remote.setDefaults(any())).thenAnswer((_) async {});
    when(() => remote.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => remote.fetchAndActivate()).thenAnswer((_) async => true);
    await FeatureFlagService(remoteConfig: remote).initialize();

    final defaults =
        verify(() => remote.setDefaults(captureAny())).captured.single
            as Map<String, dynamic>;
    for (final key in [
      'enable_recipe_invitations',
      'enable_household_week',
      'enable_household_list',
      'enable_group_recurring_rules',
      'enable_on_device_ocr',
    ]) {
      expect(defaults[key], isTrue, reason: key);
    }
    for (final key in [
      'enable_published_feed',
      'enable_food_corrections',
      'enable_portion_swaps',
    ]) {
      expect(defaults[key], isFalse, reason: key);
    }
  });

  test('nothing but the gate reads the raw flag, nor skips the constant', () {
    const home = {
      'lib/services/feature_flags/feature_flag_service.dart',
      'lib/services/feature_flags/recipe_invitations_gate.dart',
    };
    final rawFlag = RegExp(
      r'enableRecipeInvitations|enable_recipe_invitations|'
      r'RecipeInvitationsGate\([^;]*complete:',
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
