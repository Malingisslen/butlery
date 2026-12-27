import 'package:flutter/foundation.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';

/// Whether this build holds the whole share sheet for open recipe links
/// (BUT-681), so that an older app with half of it cannot light up when the
/// Remote Config flag goes on.
const bool recipeLinksComplete = true;

/// Whether the share sheet offers open links. It decides nothing else: the
/// server has its own switch, and a link already out opens and can be closed
/// whatever this says.
class RecipeLinksGate {
  const RecipeLinksGate({
    required FeatureFlagService? Function() featureFlags,
    @visibleForTesting bool complete = recipeLinksComplete,
  }) : _featureFlags = featureFlags,
       _complete = complete;

  final FeatureFlagService? Function() _featureFlags;
  final bool _complete;

  bool get isOn =>
      _complete &&
      (_featureFlags()?.isEnabled(FeatureFlags.enableRecipeLinks) ?? false);
}
