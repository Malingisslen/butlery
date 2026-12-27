import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// Which days of which week have been asked "Blir det bjudning?" (BUT-2546),
/// so the question comes once per day and week. A post is
/// `<weekId>|<day>|ask` or `|done` and nothing else. Kept on this device,
/// keyed by the account and cleared by `LocalUserDataRegistry`. Never throws.
class PartyAskStore {
  const PartyAskStore();

  static const String keyPrefix = 'menu_party_ask_v1_';

  /// The newest posts kept.
  static const int _cap = 60;

  Future<Set<String>> read(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return {...?prefs.getStringList('$keyPrefix$userId')};
    } catch (e) {
      AppLogger.warning('PartyAskStore: read failed (${e.runtimeType})');
      return <String>{};
    }
  }

  Future<void> write(String userId, Set<String> posts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final all = posts.toList();
      await prefs.setStringList(
        '$keyPrefix$userId',
        all.sublist(all.length > _cap ? all.length - _cap : 0),
      );
    } catch (e) {
      AppLogger.warning('PartyAskStore: write failed (${e.runtimeType})');
    }
  }

  /// Every account's posts on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(keyPrefix)) await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('PartyAskStore: clear failed (${e.runtimeType})');
    }
  }
}
