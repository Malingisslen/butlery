import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:meta/meta.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_base_copies.dart';
import 'package:butlery/repositories/interfaces/week_plan_watcher.dart';

/// One answer of the listener: the stored week, or null when there is none.
typedef HouseholdWeekSnapshot = ({
  WeeklyMenuPlan? week,
  bool fromCache,
  bool pendingWrites,
});

/// What [HouseholdWeekLive.read] could say: [week] counts only when
/// [answered], else the caller reads the week itself.
typedef HouseholdWeekLiveRead = ({bool answered, WeeklyMenuPlan? week});

/// The one listener on the household week on screen (BUT-2561). Owned by the
/// household week repository, which hands it the document stream and its
/// membership check; `userId` in [watchWeek] is the household id, as in the
/// repository's reads.
///
/// A read of the watched week waits for the listener's first answer from the
/// server and is then answered from it without a read of its own. A copy from
/// the cache never answers, because several people write this week. The
/// listener never asks for metadata changes, and nothing it logs names a
/// person.
class HouseholdWeekLive implements WeekPlanWatcher {
  HouseholdWeekLive({
    required Stream<HouseholdWeekSnapshot> Function(String hid, String week)
    listen,
    required Future<bool> Function(String householdId) mayListen,
    required HouseholdWeekBaseCopies baseCopies,
    required String? Function() currentUserId,
    this.firstAnswerTimeout = const Duration(seconds: 2),
    this.debounce = const Duration(milliseconds: 300),
    this.pauseGrace = const Duration(seconds: 30),
  }) : _listen = listen,
       _mayListen = mayListen,
       _baseCopies = baseCopies,
       _currentUserId = currentUserId;

  /// How long a read waits for the server before reading the week itself.
  /// Offline the server never answers, so this is what opening a household
  /// week costs without a connection.
  final Duration firstAnswerTimeout;

  /// A week flipped past quickly is never listened to.
  final Duration debounce;

  /// How long the listener stays open with the app in the background.
  final Duration pauseGrace;

  final Stream<HouseholdWeekSnapshot> Function(String, String) _listen;
  final Future<bool> Function(String) _mayListen;
  final HouseholdWeekBaseCopies _baseCopies;
  final String? Function() _currentUserId;

  final StreamController<WeeklyMenuPlan> _weeks =
      StreamController<WeeklyMenuPlan>.broadcast();
  final StreamController<Duration> _firstTimes =
      StreamController<Duration>.broadcast();

  _Target? _target;
  _Target? _listening;
  StreamSubscription<HouseholdWeekSnapshot>? _sub;
  Completer<void>? _firstAnswer;
  bool _answered = false;
  WeeklyMenuPlan? _latest;
  Future<void>? _starting;
  Timer? _debounceTimer;
  Timer? _pauseTimer;
  bool _paused = false;
  int _generation = 0;

  /// Households whose listener the server refused, not listened to again
  /// until [resetWatching].
  final Set<String> _refused = {};

  static const HouseholdWeekLiveRead _notAnswered = (
    answered: false,
    week: null,
  );

  @override
  Stream<WeeklyMenuPlan> get watchedWeeks => _weeks.stream;

  @override
  Stream<Duration> get firstAnswerTimes => _firstTimes.stream;

  @visibleForTesting
  bool get isListening => _sub != null;

  @override
  Future<void> watchWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final target = (householdId: userId, weekKey: weekKeyOf(weekStart));
    if (target == _target &&
        (_sub != null ||
            _starting != null ||
            (_debounceTimer?.isActive ?? false))) {
      return;
    }
    _target = target;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => unawaited(_start()));
  }

  /// Week [weekKey] of [householdId] from the listener when it is the week
  /// watched. Waits for the listener's first answer from the server, at most
  /// [firstAnswerTimeout], and shares that wait with every read meanwhile; a
  /// read made during the debounce starts the listener at once.
  Future<HouseholdWeekLiveRead> read(String householdId, String weekKey) async {
    final want = (householdId: householdId, weekKey: weekKey);
    if (want != _target || _refused.contains(householdId)) return _notAnswered;
    if (_listening == want && _answered) return (answered: true, week: _latest);
    if (_debounceTimer?.isActive ?? false) unawaited(_start());
    final starting = _starting;
    if (starting != null) await starting;
    final first = _firstAnswer;
    if (first == null || _listening != want) return _notAnswered;
    try {
      await first.future.timeout(firstAnswerTimeout);
    } on TimeoutException {
      return _notAnswered;
    }
    return _listening == want && _answered
        ? (answered: true, week: _latest)
        : _notAnswered;
  }

  @override
  void pauseWatching() {
    _paused = true;
    _pauseTimer?.cancel();
    _pauseTimer = Timer(pauseGrace, _close);
  }

  @override
  void resumeWatching() {
    _paused = false;
    _pauseTimer?.cancel();
    if (_target != null && _sub == null) unawaited(_start());
  }

  @override
  void stopWatching() {
    _target = null;
    _debounceTimer?.cancel();
    _pauseTimer?.cancel();
    _close();
  }

  @override
  void resetWatching() {
    stopWatching();
    _refused.clear();
    _baseCopies.clear();
  }

  @override
  WeeklyMenuPlan? knownRevision(String weekId, String revId) {
    final uid = _currentUserId();
    return uid == null ? null : _baseCopies.lookup(uid, weekId, revId);
  }

  static String weekKeyOf(DateTime weekStart) =>
      IsoWeekUtils.weekKeyOf(weekStart);

  /// [ref]'s answers, without metadata-only changes.
  static Stream<HouseholdWeekSnapshot> snapshotsOf(
    DocumentReference<Map<String, dynamic>> ref,
    WeeklyMenuPlan Function(DocumentSnapshot<Map<String, dynamic>>) parse,
  ) => ref.snapshots().map(
    (s) => (
      week: s.exists ? parse(s) : null,
      fromCache: s.metadata.isFromCache,
      pendingWrites: s.metadata.hasPendingWrites,
    ),
  );

  Future<void> _start() {
    _debounceTimer?.cancel();
    final run = _startNow();
    _starting = run;
    return run.whenComplete(() {
      if (identical(_starting, run)) _starting = null;
    });
  }

  Future<void> _startNow() async {
    final target = _target;
    if (target == null || _paused || _refused.contains(target.householdId)) {
      return;
    }
    if (_listening == target && _sub != null) return;
    _close();
    final generation = _generation;
    final bool allowed;
    try {
      allowed = await _mayListen(target.householdId);
    } catch (e) {
      AppLogger.warning('Household week listener not started: ${_codeOf(e)}');
      return;
    }
    if (generation != _generation || target != _target || !allowed) return;
    _listening = target;
    final first = _firstAnswer = Completer<void>();
    final waited = Stopwatch()..start();
    _sub = _listen(target.householdId, target.weekKey).listen(
      (s) => _onSnapshot(s, first, waited),
      onError: (Object e) => _onError(e, target),
    );
  }

  void _onSnapshot(
    HouseholdWeekSnapshot s,
    Completer<void> first,
    Stopwatch waited,
  ) {
    // A copy with this device's unsent save in it is what this device shows
    // until the server has answered for that save.
    _latest = s.week;
    if (!s.fromCache && !_answered) {
      _answered = true;
      if (!first.isCompleted) first.complete();
      _firstTimes.add(waited.elapsed);
    }
    final week = s.week;
    if (week == null || s.fromCache || s.pendingWrites) return;
    final uid = _currentUserId();
    if (uid != null) _baseCopies.recordServer(uid, week);
    _weeks.add(week);
  }

  void _onError(Object e, _Target target) {
    final code = _codeOf(e);
    AppLogger.warning('Household week listener closed: $code');
    _close();
    if (code != 'permission-denied') return;
    _refused.add(target.householdId);
    _weeks.addError(
      PermissionDeniedException(
        'Household week listener refused',
        resource: FirestoreCollections.householdWeeks,
        operation: 'listen',
      ),
    );
  }

  void _close() {
    _generation++;
    unawaited(_sub?.cancel());
    _sub = null;
    _listening = null;
    _answered = false;
    _latest = null;
    final first = _firstAnswer;
    _firstAnswer = null;
    if (first != null && !first.isCompleted) first.complete();
  }

  static String _codeOf(Object e) =>
      e is FirebaseException ? e.code : e.runtimeType.toString();
}

typedef _Target = ({String householdId, String weekKey});
