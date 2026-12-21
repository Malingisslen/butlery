// lib/services/cooking/cooking_step_memory.dart

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// The step each recipe was left on, so cooking mode reopens there and the
/// recipe page can offer "Fortsätt laga" (Malin 2026-12-07, del 22 D). Kept in
/// memory for the session and on this device only in shared preferences, so it
/// survives the app being closed without a cloud field. Cleared on an explicit
/// sign-out by `LocalUserDataRegistry`. Never throws.
class CookingStepMemory {
  CookingStepMemory._();

  static const String prefsKey = 'cooking_step_memory_v1';

  static final Map<String, int> _steps = {};
  static Future<void>? _loading;

  static int recall(String recipeId) => _steps[recipeId] ?? 0;

  /// The remembered step, read from the device when the session has not seen
  /// this recipe yet.
  static Future<int> load(String recipeId) async {
    await _ensureLoaded();
    return recall(recipeId);
  }

  static void remember(String recipeId, int stepIndex) {
    if (stepIndex <= 0) {
      _steps.remove(recipeId);
    } else {
      if (_steps[recipeId] == stepIndex) return;
      _steps[recipeId] = stepIndex;
    }
    _persist(recipeId, stepIndex);
  }

  /// Called on Klart: a finished cook starts over next time.
  static void clear(String recipeId) => remember(recipeId, 0);

  static Future<void> clearAll() async {
    _steps.clear();
    _loading = Future.value();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefsKey);
    } catch (e) {
      AppLogger.warning('CookingStepMemory: clear failed ($e)');
    }
  }

  static Future<void> _ensureLoaded() => _loading ??= _readDevice();

  static Future<void> _readDevice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        // What this session already remembered is newer than the device copy.
        if (key is String && value is int && value > 0) {
          _steps.putIfAbsent(key, () => value);
        }
      });
    } catch (e) {
      AppLogger.warning('CookingStepMemory: read failed ($e)');
    }
  }

  static Future<void> _persist(String recipeId, int stepIndex) async {
    try {
      await _ensureLoaded();
      // The device copy was merged in under what this session already knew;
      // this change is newer than it.
      if (stepIndex <= 0) {
        _steps.remove(recipeId);
      } else {
        _steps[recipeId] = stepIndex;
      }
      final prefs = await SharedPreferences.getInstance();
      if (_steps.isEmpty) {
        await prefs.remove(prefsKey);
      } else {
        await prefs.setString(prefsKey, jsonEncode(_steps));
      }
    } catch (e) {
      AppLogger.warning('CookingStepMemory: write failed ($e)');
    }
  }

  @visibleForTesting
  static void reset() {
    _steps.clear();
    _loading = null;
  }
}
