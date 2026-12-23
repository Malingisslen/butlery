import 'package:flutter/foundation.dart';

import 'package:butlery/services/feature_flags/feature_flag_service.dart';

/// Whether this build holds the whole of recipe invitations. Stays false until
/// the last part ships (BUT-2660), so that an older app with half of it cannot
/// light up when the Remote Config flag goes on.
const bool recipeInvitationsComplete = false;

/// The one question the app asks before anything about recipe invitations is
/// read, sent or shown.
class RecipeInvitationsGate {
  const RecipeInvitationsGate({
    required FeatureFlagService? Function() featureFlags,
    @visibleForTesting bool complete = recipeInvitationsComplete,
  }) : _featureFlags = featureFlags,
       _complete = complete;

  final FeatureFlagService? Function() _featureFlags;
  final bool _complete;

  bool get isOn =>
      _complete &&
      (_featureFlags()?.isEnabled(FeatureFlags.enableRecipeInvitations) ??
          false);
}
