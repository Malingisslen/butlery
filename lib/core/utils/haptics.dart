import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The one place the app talks to the platform haptic channel, so strength
/// and the web rule are decided once instead of at every call site.
class AppHaptics {
  AppHaptics._();

  // kIsWeb is a compile-time constant, so a test needs this to reach the guard.
  @visibleForTesting
  static bool? webOverride;

  static bool get _isWeb => webOverride ?? kIsWeb;

  static Future<void> light() async {
    if (_isWeb) return;
    await HapticFeedback.lightImpact();
  }

  static Future<void> medium() async {
    if (_isWeb) return;
    await HapticFeedback.mediumImpact();
  }

  static Future<void> selection() async {
    if (_isWeb) return;
    await HapticFeedback.selectionClick();
  }
}
