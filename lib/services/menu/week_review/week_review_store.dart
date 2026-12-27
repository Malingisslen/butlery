import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';

/// A dinner of the week asked for next week, by its entry: the entry names the
/// recipe and its owner, so no uid is kept here (K11).
typedef WeekReviewNextWeek = ({
  String entryId,
  String? householdId,
  DateTime? previousAt,
});

/// What one settling of a week took, so Ångra on this phone can put it back
/// (Malin's card P3: Ångra only on the phone that took it). Holds no uid and
/// no person (K11): the household id names a household, not a member.
class WeekReviewUndo {
  final String weekKey;
  final DateTime weekStart;

  /// The household whose week it was, or null for the person's own week.
  final String? householdId;

  /// The household whose pantry was taken from, or null for the own pantry.
  final String? pantryHouseholdId;

  /// When this phone settled the week: the band and Ångra last three days
  /// from here (K8: `review.at` is unknown while offline).
  final DateTime takenAt;

  final List<WeekReviewPantryTake> takes;

  /// The cook events written: `eventId`, `recipeId`, `bumped` (the person's
  /// count of the recipe was raised with it), `prev` (its `lastCookedAt`
  /// before, millis or null) and, for a recipe they are invited to, `copyId`.
  final List<Map<String, dynamic>> cooks;

  /// The household week's entries this settling marked cooked. A mark that
  /// stood before is not here, so Ångra leaves it.
  final List<String> marks;

  /// The dinners this answer asked for next week ([WeekReviewNextWeek]).
  final List<WeekReviewNextWeek> nextWeek;

  const WeekReviewUndo({
    required this.weekKey,
    required this.weekStart,
    required this.householdId,
    required this.pantryHouseholdId,
    required this.takenAt,
    required this.takes,
    required this.cooks,
    this.marks = const [],
    this.nextWeek = const [],
  });

  WeekReviewUndo withNextWeek(List<WeekReviewNextWeek> nextWeek) =>
      WeekReviewUndo(
        weekKey: weekKey,
        weekStart: weekStart,
        householdId: householdId,
        pantryHouseholdId: pantryHouseholdId,
        takenAt: takenAt,
        takes: takes,
        cooks: cooks,
        marks: marks,
        nextWeek: nextWeek,
      );

  /// One of [cooks], as [WeekReviewUndo] keeps it.
  static Map<String, dynamic> cookRecord(WeekReviewCook c) => {
    'eventId': c.eventId,
    'recipeId': c.recipeId,
    'bumped': c.bumpsRecipe,
    'prev': c.previousLastCookedAt?.millisecondsSinceEpoch,
    'copyId': ?c.invitedCopyId,
  };

  List<String> get eventIds => [for (final c in cooks) c['eventId'] as String];

  /// The counts Ångra lowers again.
  List<WeekReviewUnbump> get unbumps => [
    for (final c in cooks)
      if (c['bumped'] == true)
        WeekReviewUnbump(
          recipeId: c['recipeId'] as String,
          eventId: c['eventId'] as String,
          lastCookedAt: c['prev'] is int
              ? DateTime.fromMillisecondsSinceEpoch(c['prev'] as int)
              : null,
          invitedCopyId: c['copyId'] as String?,
        ),
  ];

  Map<String, dynamic> toJson() => {
    'weekKey': weekKey,
    'weekStart': weekStart.millisecondsSinceEpoch,
    'householdId': householdId,
    'pantryHouseholdId': pantryHouseholdId,
    'takenAt': takenAt.millisecondsSinceEpoch,
    'takes': [for (final t in takes) t.toJson()],
    'cooks': cooks,
    'marks': marks,
    if (nextWeek.isNotEmpty)
      'nextWeek': [
        for (final n in nextWeek)
          {
            'entryId': n.entryId,
            'householdId': n.householdId,
            'prev': n.previousAt?.millisecondsSinceEpoch,
          },
      ],
  };

  static WeekReviewUndo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final weekKey = raw['weekKey'];
    final weekStart = raw['weekStart'];
    final takenAt = raw['takenAt'];
    if (weekKey is! String || weekStart is! int || takenAt is! int) {
      return null;
    }
    final householdId = raw['householdId'];
    final pantryHouseholdId = raw['pantryHouseholdId'];
    return WeekReviewUndo(
      weekKey: weekKey,
      weekStart: DateTime.fromMillisecondsSinceEpoch(weekStart),
      householdId: householdId is String ? householdId : null,
      pantryHouseholdId: pantryHouseholdId is String ? pantryHouseholdId : null,
      takenAt: DateTime.fromMillisecondsSinceEpoch(takenAt),
      takes: [
        for (final t in (raw['takes'] as List? ?? const []))
          if (t is Map)
            ?WeekReviewPantryTake.fromJson(Map<String, dynamic>.from(t)),
      ],
      cooks: [
        for (final c in (raw['cooks'] as List? ?? const []))
          if (c is Map && c['eventId'] is String && c['recipeId'] is String)
            Map<String, dynamic>.from(c),
      ],
      marks: [
        for (final id in (raw['marks'] as List? ?? const []))
          if (id is String) id,
      ],
      nextWeek: [
        for (final n in (raw['nextWeek'] as List? ?? const []))
          if (n is Map && n['entryId'] is String)
            (
              entryId: n['entryId'] as String,
              householdId: n['householdId'] is String
                  ? n['householdId'] as String
                  : null,
              previousAt: n['prev'] is int
                  ? DateTime.fromMillisecondsSinceEpoch(n['prev'] as int)
                  : null,
            ),
      ],
    );
  }
}

/// How long the band, and Ångra with it, stays after a settling.
const Duration kWeekReviewBandFor = Duration(days: 3);

/// "Hur gick veckan" on this device only: which weeks this account has
/// settled or put away (so Hem reads nothing more about them, S-66), and the
/// last settling's [WeekReviewUndo]. Keyed by the account, cleared by
/// `LocalUserDataRegistry` on sign-out. Never throws.
///
/// A pure SharedPreferences store, like `lunchbox_days_store.dart`, so it
/// does not extend `BaseService`.
class WeekReviewStore {
  const WeekReviewStore();

  static const String keyPrefix = 'week_review_v1_';

  static String _doneKey(String userId) => '${keyPrefix}done_$userId';
  static String _hiddenKey(String userId) => '${keyPrefix}hidden_$userId';
  static String _undoKey(String userId) => '${keyPrefix}undo_$userId';
  static String _bandKey(String userId) => '${keyPrefix}band_$userId';

  /// Week ids kept: enough for the weeks a window can name.
  static const int _keep = 4;

  Future<bool> isDone(String userId, String weekId) =>
      _has(_doneKey(userId), weekId);

  Future<void> markDone(String userId, String weekId) =>
      _add(_doneKey(userId), weekId);

  /// The card's cross (Malin's card P2): the card goes on this phone and
  /// nothing is taken; the week is settled silently from Thursday.
  Future<bool> isHidden(String userId, String weekId) =>
      _has(_hiddenKey(userId), weekId);

  Future<void> hide(String userId, String weekId) =>
      _add(_hiddenKey(userId), weekId);

  /// Until when this phone shows the band without Ångra for [weekId]: a
  /// week another member settled (K10), seen once in the week's document.
  /// [groceriesTaken] is what the band may claim.
  Future<({DateTime until, bool groceriesTaken})?> band(
    String userId,
    String weekId,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_bandKey(userId));
      if (raw == null) return null;
      final map = jsonDecode(raw);
      if (map is! Map || map['week'] != weekId || map['until'] is! int) {
        return null;
      }
      return (
        until: DateTime.fromMillisecondsSinceEpoch(map['until'] as int),
        groceriesTaken: map['taken'] == true,
      );
    } catch (e) {
      AppLogger.warning('WeekReviewStore: band read failed ($e)');
      return null;
    }
  }

  Future<void> setBand(
    String userId,
    String weekId,
    DateTime until, {
    bool groceriesTaken = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _bandKey(userId),
        jsonEncode({
          'week': weekId,
          'until': until.millisecondsSinceEpoch,
          'taken': groceriesTaken,
        }),
      );
    } catch (e) {
      AppLogger.warning('WeekReviewStore: band write failed ($e)');
    }
  }

  /// A write the server refused late: the week is open again here, and no
  /// Ångra stays that would put back what was never taken.
  Future<void> forget(String userId, String weekId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final done = prefs.getStringList(_doneKey(userId)) ?? const <String>[];
      await prefs.setStringList(_doneKey(userId), [
        for (final id in done)
          if (id != weekId) id,
      ]);
      final undo = await readUndo(userId);
      if (undo != null && undo.weekKey == weekId) {
        await prefs.remove(_undoKey(userId));
      }
    } catch (e) {
      AppLogger.warning('WeekReviewStore: forget failed ($e)');
    }
  }

  /// The last settling's record while its three days last, else null (and
  /// the stale record is dropped).
  Future<WeekReviewUndo?> readUndo(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_undoKey(userId));
      if (raw == null) return null;
      final undo = WeekReviewUndo.fromJson(jsonDecode(raw));
      if (undo == null ||
          clock.now().difference(undo.takenAt) >= kWeekReviewBandFor) {
        await prefs.remove(_undoKey(userId));
        return null;
      }
      return undo;
    } catch (e) {
      AppLogger.warning('WeekReviewStore: undo read failed ($e)');
      return null;
    }
  }

  Future<void> writeUndo(String userId, WeekReviewUndo undo) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_undoKey(userId), jsonEncode(undo.toJson()));
    } catch (e) {
      AppLogger.warning('WeekReviewStore: undo write failed ($e)');
    }
  }

  Future<void> clearUndo(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_undoKey(userId));
    } catch (e) {
      AppLogger.warning('WeekReviewStore: undo clear failed ($e)');
    }
  }

  Future<bool> _has(String key, String weekId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(key) ?? const <String>[]).contains(weekId);
    } catch (e) {
      AppLogger.warning('WeekReviewStore: read failed ($e)');
      return false;
    }
  }

  Future<void> _add(String key, String weekId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = prefs.getStringList(key) ?? const <String>[];
      if (ids.contains(weekId)) return;
      final kept = [...ids, weekId];
      await prefs.setStringList(
        key,
        kept.length > _keep ? kept.sublist(kept.length - _keep) : kept,
      );
    } catch (e) {
      AppLogger.warning('WeekReviewStore: write failed ($e)');
    }
  }

  /// Every account's records on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(keyPrefix)) await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('WeekReviewStore: clear failed ($e)');
    }
  }
}
