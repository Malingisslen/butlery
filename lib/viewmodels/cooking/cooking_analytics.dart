/// Cooking mode's analytics events. Each is fire-and-forget: a missing or
/// failing analytics service never breaks the cook.
library;

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/analytics_service.dart';

void _send(Future<void>? Function(AnalyticsService analytics) event) {
  try {
    final analytics = ServiceLocator.tryGet<AnalyticsService>();
    if (analytics == null) return;
    event(analytics)?.catchError((Object _) {});
  } catch (_) {}
}

/// BUT-1322 (binding monetization condition): scaling telemetry.
void logCookingScaling(String recipeId, String source, int from, int to) =>
    _send(
      (a) => a.logPortionScalingApplied(
        recipeId: recipeId,
        source: source,
        fromPortions: from,
        toPortions: to,
      ),
    );

void logCookingStarted(String recipeId, String sessionId) => _send(
  (a) => a.recipe.logCookingSessionStarted(
    recipeId: recipeId,
    sessionId: sessionId,
  ),
);

void logCookingStep(String recipeId, String? sessionId, int from, int to) {
  if (sessionId == null) return;
  _send(
    (a) => a.recipe.logCookingStepAdvanced(
      recipeId: recipeId,
      sessionId: sessionId,
      fromStep: from,
      toStep: to,
    ),
  );
}

void logCookingEnded({
  required String recipeId,
  required String sessionId,
  required int durationSec,
  required bool completed,
  required int stepsViewed,
  required int lastStep,
}) => _send(
  (a) => completed
      ? a.recipe.logCookingSessionCompleted(
          recipeId: recipeId,
          sessionId: sessionId,
          durationSec: durationSec,
          stepsViewed: stepsViewed,
        )
      : a.recipe.logCookingSessionAbandoned(
          recipeId: recipeId,
          sessionId: sessionId,
          durationSec: durationSec,
          lastStep: lastStep,
        ),
);
