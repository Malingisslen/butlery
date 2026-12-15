// lib/views/cooking_mode/cooking_step_memory.dart

import 'package:flutter/foundation.dart';

/// The step each recipe was left on, so reopening cooking mode on the same
/// recipe returns there. Lives for the app session only; nothing is written
/// to disk, so a restart starts at step one.
class CookingStepMemory {
  CookingStepMemory._();

  static final Map<String, int> _steps = {};

  static int recall(String recipeId) => _steps[recipeId] ?? 0;

  static void remember(String recipeId, int stepIndex) {
    if (stepIndex <= 0) {
      _steps.remove(recipeId);
    } else {
      _steps[recipeId] = stepIndex;
    }
  }

  /// Called on Klart: a finished cook starts over next time.
  static void clear(String recipeId) => _steps.remove(recipeId);

  @visibleForTesting
  static void reset() => _steps.clear();
}
