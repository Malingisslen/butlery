import 'dart:async';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// Which of another member's changes to a household week this device has
/// shown the signed-in account (BUT-2561 del 2c), so "Ändrad av Erik i dag"
/// goes once the week has been seen. Device only: a change seen on one phone
/// shows as unseen on another. Keyed by the account and cleared by
/// `LocalUserDataRegistry`. Never throws.
///
/// A post is `<entryId>|<changedAtMs>` and nothing else, so the store holds no
/// name and no recipe. Posts older than [maxAge] go on every load and write,
/// since a change that old is no longer shown anyway.
class SeenChangesStore {
  SeenChangesStore({
    this.writeDelay = const Duration(milliseconds: 600),
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences ?? SharedPreferences.getInstance;

  static const String keyPrefix = 'menu_seen_changes_v1_';
  static const Duration maxAge = Duration(days: 2);

  final Duration writeDelay;
  final Future<SharedPreferences> Function() _preferences;

  String? _userId;
  Set<String> _posts = {};
  Timer? _pending;
  Future<void>? _loading;

  static String _key(String userId) => '$keyPrefix$userId';
  static String _post(String entryId, DateTime changedAt) =>
      '$entryId|${changedAt.millisecondsSinceEpoch}';

  /// Reads [userId]'s posts into memory once; a second call for the same
  /// account waits for the first. Another account starts from nothing.
  Future<void> load(String userId) {
    if (_userId == userId) return _loading ?? Future.value();
    _flushNow();
    _userId = userId;
    _posts = {};
    return _loading = _read(userId);
  }

  Future<void> _read(String userId) async {
    try {
      final prefs = await _preferences();
      final stored = prefs.getStringList(_key(userId)) ?? const <String>[];
      if (_userId != userId) return;
      _posts = {...stored, ..._posts}..removeWhere(_isStale);
    } catch (e) {
      AppLogger.warning('SeenChangesStore: read failed (${e.runtimeType})');
    }
  }

  bool _isStale(String post) {
    final ms = int.tryParse(post.split('|').last);
    if (ms == null) return true;
    return DateTime.fromMillisecondsSinceEpoch(
      ms,
    ).isBefore(clock.now().subtract(maxAge));
  }

  /// In memory only, so a cell asks it while building without a prefs read.
  bool isSeen(String entryId, DateTime changedAt) =>
      _posts.contains(_post(entryId, changedAt));

  void markSeen(Iterable<({String entryId, DateTime changedAt})> changes) {
    final before = _posts.length;
    for (final c in changes) {
      _posts.add(_post(c.entryId, c.changedAt));
    }
    if (_posts.length == before) return;
    _pending?.cancel();
    _pending = Timer(writeDelay, _flushNow);
  }

  void _flushNow() {
    _pending?.cancel();
    _pending = null;
    final userId = _userId;
    if (userId == null) return;
    _posts.removeWhere(_isStale);
    final posts = _posts.toList();
    unawaited(_write(userId, posts));
  }

  Future<void> _write(String userId, List<String> posts) async {
    try {
      final prefs = await _preferences();
      await prefs.setStringList(_key(userId), posts);
    } catch (e) {
      AppLogger.warning('SeenChangesStore: write failed (${e.runtimeType})');
    }
  }

  /// Writes what is waiting and stops the timer.
  void dispose() => _flushNow();

  /// Every account's posts on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(keyPrefix))) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('SeenChangesStore: clear failed (${e.runtimeType})');
    }
  }
}
