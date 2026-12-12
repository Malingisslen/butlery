import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// When the owner last had a recipe's comments open, kept on this device so the
/// "N saker väntar på dig" row on the recipe page can count comments that are
/// newer. Holds a recipe id and a timestamp per account, never any comment
/// content, and nothing leaves the phone.
///
/// Keyed by the account so another account on the same phone reads nothing;
/// cleared by `LocalUserDataRegistry` on an explicit sign-out. Pure local storage
/// with no Firebase handle, so not a `BaseService` (listed in
/// `lib/services/CLAUDE.md`). Never throws: a failed read answers "no marker",
/// a failed write is logged.
class RecipeCommentSeenStore {
  const RecipeCommentSeenStore();

  static const String keyPrefix = 'recipe_comments_seen_v1_';

  /// Bounds the stored map so it cannot grow without limit on a big account.
  static const int maxEntries = 200;

  /// Bumped after every write so an open recipe page can recount.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static String _key(String userId) => '$keyPrefix$userId';

  Future<DateTime?> lastSeen(String userId, String recipeId) async {
    final map = await _read(userId);
    final ms = map[recipeId];
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> markSeen(String userId, String recipeId, DateTime at) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = await _read(userId, prefs: prefs);
      map[recipeId] = at.millisecondsSinceEpoch;
      if (map.length > maxEntries) {
        final oldest = map.entries.toList()
          ..sort((a, b) => a.value.compareTo(b.value));
        for (final e in oldest.take(map.length - maxEntries)) {
          map.remove(e.key);
        }
      }
      await prefs.setString(_key(userId), jsonEncode(map));
      changes.value++;
    } catch (e) {
      AppLogger.warning('RecipeCommentSeenStore: write failed ($e)');
    }
  }

  Future<Map<String, int>> _read(
    String userId, {
    SharedPreferences? prefs,
  }) async {
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      final raw = p.getString(_key(userId));
      if (raw == null) return <String, int>{};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, int>{};
      return {
        for (final e in decoded.entries)
          if (e.key is String && e.value is int)
            e.key as String: e.value as int,
      };
    } catch (e) {
      AppLogger.warning('RecipeCommentSeenStore: read failed ($e)');
      return <String, int>{};
    }
  }

  /// Every account's markers on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(keyPrefix))) {
        await prefs.remove(key);
      }
      changes.value++;
    } catch (e) {
      AppLogger.warning('RecipeCommentSeenStore: clear failed ($e)');
    }
  }
}
