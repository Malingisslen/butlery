import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

/// Which recipes this phone has already tried against the ingredient registry
/// it holds, so that a start with nothing new tries none (BUT-2710). A recipe
/// whose content, tagging or registry differs from the note is tried again.
///
/// Holds recipe ids and hashes only, keyed by the account; cleared by
/// `LocalUserDataRegistry` on an explicit sign-out. Pure local storage with no
/// Firebase handle, so not a `BaseService` (listed in
/// `lib/services/CLAUDE.md`). Never throws: a failed read only costs trying
/// the recipes again.
class RetagCheckedStore {
  const RetagCheckedStore();

  static const String keyPrefix = 'retag_checked_v1_';

  /// What a recipe was tried as, against ingredients read at [readAt].
  static String noteFor(Recipe recipe, DateTime readAt) {
    final core = recipe.core.toJson();
    final result = recipe.core.tagResult;
    final tried = jsonEncode([
      for (final field in _tagged) core[field],
      result?.generatorVersion,
      result?.generatedAt.millisecondsSinceEpoch,
      readAt.millisecondsSinceEpoch,
      kTagGeneratorVersion,
    ]);
    return sha1.convert(utf8.encode(tried)).toString().substring(0, 16);
  }

  /// What the tagger reads of a recipe.
  static const _tagged = [
    'ingredients',
    'embeddedParts',
    'title',
    'description',
    'cuisine',
    'instructions',
    'timeMinutes',
    'prepTimeMinutes',
    'portions',
  ];

  Future<Map<String, String>> read(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('$keyPrefix$userId');
      if (stored == null) return {};
      return Map<String, String>.from(jsonDecode(stored) as Map);
    } catch (e) {
      AppLogger.warning('RetagCheckedStore: read failed ($e)');
      return {};
    }
  }

  Future<void> write(String userId, Map<String, String> notes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$keyPrefix$userId', jsonEncode(notes));
    } catch (e) {
      AppLogger.warning('RetagCheckedStore: write failed ($e)');
    }
  }

  /// Every account's notes on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(keyPrefix))) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('RetagCheckedStore: clear failed ($e)');
    }
  }
}
