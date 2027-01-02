import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';

/// Which scope's "none" is remembered: each asks its own question. For [week]
/// it also covers a household of one and one not linked to a group, which
/// share no week; for [pantry] it is no household at all.
enum HouseholdAbsenceKind { week, pantry }

/// One scope's household answer per person, kept in memory for the session so
/// it costs one read. A failed answer is never kept. With [absence], a
/// remembered "none" answers when the device cannot tell ([isUnknown]).
class KeptHouseholdAnswers<T extends Object> {
  KeptHouseholdAnswers({
    required Future<T?> Function(String userId) ask,
    required bool Function(Object error) isUnknown,
    HouseholdAbsenceStore? absence,
  }) : _ask = ask,
       _isUnknown = isUnknown,
       _absence = absence;

  final Future<T?> Function(String userId) _ask;
  final bool Function(Object error) _isUnknown;
  final HouseholdAbsenceStore? _absence;
  final Map<String, Future<T?>> _known = {};

  Future<T?> answerFor(String userId) {
    final known = _known[userId];
    if (known != null) return known;
    final absence = _absence;
    late final Future<T?> pending;
    pending = absence == null
        ? _ask(userId)
        : absence.answer(
            userId,
            _ask(userId),
            isUnknown: _isUnknown,
            isCurrent: () => identical(_known[userId], pending),
            dropKept: () => _known.remove(userId),
          );
    _known[userId] = pending;
    pending.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_known[userId], pending)) _known.remove(userId);
      },
    );
    return pending;
  }

  /// [membershipMayHaveChanged] is false when only the choice between the
  /// person's households did: someone in none still is.
  void drop({required bool membershipMayHaveChanged}) {
    _known.clear();
    if (membershipMayHaveChanged) unawaited(_absence?.forget());
  }
}

/// Remembers on this device that a person's last known answer was "none"
/// (BUT-2840). Firestore's cache cannot say it: an empty cached query looks
/// the same for someone in no household and someone whose households were
/// never fetched, so a person without a household lost their week and pantry
/// at every offline start.
///
/// Only the scopes that choose between the own and the household's week and
/// pantry may use it. `HouseholdRepository.shareStanding` stays strict, since
/// the child profile warning needs to hear "unknown". Never throws.
class HouseholdAbsenceStore {
  HouseholdAbsenceStore(
    this._kind, {
    required String? Function() currentUserId,
  }) : _currentUserId = currentUserId;

  static const String keyPrefix = 'household_none_v1_';

  final HouseholdAbsenceKind _kind;
  final String? Function() _currentUserId;

  /// Accounts whose membership may have changed in this process. The server
  /// can make a household a moment after the group was marked as one, so a
  /// "none" read after that is not kept for a later start.
  final Set<String> _changed = {};

  String get _kindPrefix => '$keyPrefix${_kind.name}_';

  /// [asked], remembered when it says "none". When it fails because the
  /// device cannot tell ([isUnknown]) and the last answer was "none", that
  /// answer, after [dropKept], so the next question is asked anew and a
  /// household joined elsewhere is found once there is a connection.
  /// [isCurrent] is false once the answer was dropped while it was awaited.
  ///
  /// Only for the account that is signed in both when it is asked and when it
  /// is answered: the repositories answer "none" about anyone else.
  Future<T?> answer<T extends Object>(
    String userId,
    Future<T?> asked, {
    required bool Function(Object error) isUnknown,
    required bool Function() isCurrent,
    required void Function() dropKept,
  }) async {
    final ownAccount = _currentUserId() == userId;
    final T? value;
    try {
      value = await asked;
    } catch (e) {
      if (!ownAccount || !isUnknown(e)) rethrow;
      // A membership change meanwhile has emptied the memory ([forget]).
      if (!await _holds(userId) || _currentUserId() != userId) rethrow;
      if (isCurrent()) dropKept();
      return null;
    }
    if (ownAccount && isCurrent()) {
      unawaited(_write(userId, none: value == null));
    }
    return value;
  }

  Future<bool> _holds(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('$_kindPrefix$userId') ?? false;
    } catch (e) {
      AppLogger.warning('HouseholdAbsenceStore: read failed ($e)');
      return false;
    }
  }

  Future<void> _write(String userId, {required bool none}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Last before the write: a sign-out clears the keys only after the
      // account is gone.
      if (_currentUserId() != userId) return;
      if (none && _changed.contains(userId)) return;
      final key = '$_kindPrefix$userId';
      if ((prefs.getBool(key) ?? false) == none) return;
      await (none ? prefs.setBool(key, true) : prefs.remove(key));
    } catch (e) {
      AppLogger.warning('HouseholdAbsenceStore: write failed ($e)');
    }
  }

  /// For when membership may have changed: nothing is remembered, and "none"
  /// is not again until the app has been started anew.
  Future<void> forget() {
    final userId = _currentUserId();
    if (userId != null) _changed.add(userId);
    return _clear(_kindPrefix);
  }

  /// Every account's answer on this device.
  static Future<void> clearAll() => _clear(keyPrefix);

  static Future<void> _clear(String prefix) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Started together: the in-memory copy is emptied at once, so a read
      // that follows [forget] finds nothing for any account.
      await Future.wait([
        for (final key in prefs.getKeys().where((k) => k.startsWith(prefix)))
          prefs.remove(key),
      ]);
    } catch (e) {
      AppLogger.warning('HouseholdAbsenceStore: clear failed ($e)');
    }
  }
}
