import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// The recipes whose stored page text the owner deleted and the server has not
/// yet confirmed, kept on this device so the list outlives a restart (källtext,
/// ADR-0048). A queued recipe write that read its row before the delete would
/// otherwise write the text again. An id leaves the list when the server
/// answers the delete; until then no text is written for it.
///
/// Holds recipe ids only, keyed by the account so another account on the same
/// phone reads nothing; cleared by `LocalUserDataRegistry` on an explicit sign-out.
/// An in-process copy answers first, so a failing device storage still holds
/// the guard in the process that deleted. Pure
/// local storage with no Firebase handle, so not a `BaseService` (listed in
/// `lib/services/CLAUDE.md`). Never throws: a failed device read answers
/// "not on the list" beyond the in-process copy, a failed write is logged.
class DeletedSourceTextsStore {
  const DeletedSourceTextsStore();

  static const String keyPrefix = 'deleted_source_texts_v1_';

  static final Set<String> _inProcess = {};

  static String _key(String userId) => '$keyPrefix$userId';
  static String _entry(String userId, String recipeId) => '$userId/$recipeId';

  /// Whether this process itself put the id on the list and has not yet seen
  /// the server answer; false for an id that was on the device from an earlier
  /// process.
  bool heldInProcess(String userId, String recipeId) =>
      _inProcess.contains(_entry(userId, recipeId));

  Future<bool> contains(String userId, String recipeId) async {
    if (_inProcess.contains(_entry(userId, recipeId))) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_key(userId)) ?? const <String>[]).contains(
        recipeId,
      );
    } catch (e) {
      AppLogger.warning('DeletedSourceTextsStore: read failed ($e)');
      return false;
    }
  }

  Future<void> add(String userId, String recipeId) {
    _inProcess.add(_entry(userId, recipeId));
    return _change(userId, (ids) => ids.add(recipeId), 'add');
  }

  Future<void> remove(String userId, String recipeId) {
    _inProcess.remove(_entry(userId, recipeId));
    return _change(userId, (ids) => ids.remove(recipeId), 'remove');
  }

  Future<void> _change(
    String userId,
    void Function(Set<String> ids) change,
    String what,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = (prefs.getStringList(_key(userId)) ?? const <String>[])
          .toSet();
      change(ids);
      if (ids.isEmpty) {
        await prefs.remove(_key(userId));
      } else {
        await prefs.setStringList(_key(userId), ids.toList());
      }
    } catch (e) {
      AppLogger.warning('DeletedSourceTextsStore: $what failed ($e)');
    }
  }

  /// Every account's list on this device.
  static Future<void> clearAll() async {
    _inProcess.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(keyPrefix))) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('DeletedSourceTextsStore: clear failed ($e)');
    }
  }
}
