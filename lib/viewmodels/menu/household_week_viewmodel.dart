import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// "Ändrad av {name}" under a dish: who, and whether it was today (else
/// yesterday). Never carries a clock time (BUT-961).
typedef ChangeNote = ({String name, bool today});

/// What the household week shows beyond the week itself (BUT-2561 del 2c):
/// the roster for names, whether the signed-in adult may edit, and which of
/// others' latest changes this device has not shown yet. All of it is local
/// reads: the roster is the one the calendar reads, the seen posts live on
/// the device.
///
/// A stamp is a courtesy the app writes and any member's client can forge, so
/// nothing here decides a permission. A stamp whose author is not on the
/// roster now (left, removed, unknown) gives no line, never a uid.
class HouseholdWeekViewModel extends BaseViewModel {
  HouseholdWeekViewModel({
    required Future<List<HouseholdRosterMember>?> Function() loadRoster,
    required String? Function() currentUserId,
    required bool Function() isAdult,
    required SeenChangesStore seen,
    Stream<void>? dinersChanged,
  }) : _loadRoster = loadRoster,
       _currentUserId = currentUserId,
       _isAdult = isAdult,
       _seen = seen {
    _dinersSub = dinersChanged?.listen((_) {
      if (_rosterRead != null) unawaited(refreshRoster());
    });
  }

  final Future<List<HouseholdRosterMember>?> Function() _loadRoster;
  final String? Function() _currentUserId;
  final bool Function() _isAdult;
  final SeenChangesStore _seen;
  StreamSubscription<void>? _dinersSub;

  Future<List<HouseholdRosterMember>?>? _rosterRead;

  /// The number of the newest read started, and of the one [_roster] is from.
  int _rosterRound = 0;
  int _rosterFrom = 0;
  List<HouseholdRosterMember> _roster = const [];
  WeeklyMenuPlan? _shown;
  String? _loadedFor;

  // The notes for [_computedFor], rebuilt when the plan or the seen set moves.
  WeeklyMenuPlan? _computedFor;
  Map<String, ChangeNote> _notes = const {};
  ChangeNote? _bulk;

  /// The week on screen belongs to a household.
  bool get active => _shown?.householdId != null;

  /// A signed-in account that is not an adult reads the week and changes
  /// nothing: `firestore.rules` refuses its writes already.
  bool get isTeen => active && !_isAdult();

  List<HouseholdRosterMember> get roster => _roster;

  /// Whether [roster] has been read, empty or not.
  bool get rosterKnown => _rosterFrom > 0;

  String? get currentUserId => _currentUserId();

  /// Names for the top row, accounts first as the roster lists them.
  List<String> get memberNames => [
    for (final m in _roster)
      if (m.displayName.trim().isNotEmpty) m.displayName.trim(),
  ];

  /// The name of the roster member [id] (an account or a child's profile), or
  /// null when [id] is null, not on the roster or has no name.
  String? nameOf(String? id) {
    if (id == null) return null;
    for (final m in _roster) {
      final name = m.displayName.trim();
      if (m.memberId == id && name.isNotEmpty) return name;
    }
    return null;
  }

  /// One read of the roster for the calendar and the top row alike. A first
  /// read that failed is made again on the next call.
  Future<List<HouseholdRosterMember>?> sharedRoster() =>
      _rosterRead ??= _readRoster();

  /// Reads the roster again (BUT-2729). A failed read replaces nothing: the
  /// answer is then the roster already known, or null when there is none.
  Future<List<HouseholdRosterMember>?> refreshRoster() =>
      _rosterRead = _readRoster();

  Future<List<HouseholdRosterMember>?> _readRoster() async {
    final round = ++_rosterRound;
    final read = await _loadRoster();
    // An older read that answers last must not replace a newer one.
    if (read != null && round > _rosterFrom && !isDisposed) {
      _roster = read;
      _rosterFrom = round;
      _computedFor = null;
      notifyListeners();
    }
    if (!rosterKnown && round == _rosterRound) _rosterRead = null;
    return rosterKnown ? _roster : null;
  }

  /// The week menu shows [plan]. Called after a frame, never from build.
  /// Leaving a week for another counts as having seen it.
  Future<void> show(WeeklyMenuPlan? plan) async {
    final previous = _shown;
    if (identical(previous, plan)) return;
    if (previous != null && plan?.id != previous.id) _markSeen(previous);
    final wasActive = active;
    _shown = plan;
    if (plan?.householdId != null) {
      final uid = _currentUserId();
      if (uid != null && _loadedFor != uid) {
        _loadedFor = uid;
        await _seen.load(uid);
      }
      if (isDisposed) return;
      await sharedRoster();
    }
    if (isDisposed) return;
    _computedFor = null;
    if (wasActive || active) notifyListeners();
  }

  /// The user opened [entry]: its change has been seen.
  void markEntrySeen(WeeklyMenuPlanEntry entry) {
    final stamp = entry.changed;
    if (stamp == null) return;
    _seen.markSeen([(entryId: entry.id, changedAt: stamp.at)]);
    _computedFor = null;
    notifyListeners();
  }

  /// The week menu is closing on the week on screen.
  void leave() {
    final shown = _shown;
    if (shown != null) _markSeen(shown);
  }

  void _markSeen(WeeklyMenuPlan plan) {
    if (plan.householdId == null) return;
    final me = _currentUserId();
    _seen.markSeen([
      for (final e in plan.entries)
        if (e.changed case final s? when s.by != me)
          (entryId: e.id, changedAt: s.at),
    ]);
  }

  /// The line under [entry], or null: only someone else's change that this
  /// device has not shown, from today or yesterday, by a member on the roster.
  ChangeNote? noteFor(WeeklyMenuPlan plan, WeeklyMenuPlanEntry entry) {
    _compute(plan);
    return _notes[entry.id];
  }

  /// One line for the week when a single save by someone else changed three
  /// dishes or more; the per-dish lines of those dishes are then not shown.
  ChangeNote? bulkNote(WeeklyMenuPlan plan) {
    _compute(plan);
    return _bulk;
  }

  static const int bulkThreshold = 3;

  void _compute(WeeklyMenuPlan plan) {
    if (identical(_computedFor, plan)) return;
    _computedFor = plan;
    _notes = const {};
    _bulk = null;
    final me = _currentUserId();
    if (plan.householdId == null || me == null) return;
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final names = {
      for (final m in _roster)
        if (m.isUser) m.memberId: m.displayName.trim(),
    };
    final open = <String, ({ChangeNote note, String key})>{};
    for (final e in plan.entries) {
      final stamp = e.changed;
      if (stamp == null || stamp.by == me) continue;
      final name = names[stamp.by];
      if (name == null || name.isEmpty) continue;
      if (_seen.isSeen(e.id, stamp.at)) continue;
      final at = stamp.at.toLocal();
      final days = today.difference(DateTime(at.year, at.month, at.day)).inDays;
      if (days < 0 || days > 1) continue;
      open[e.id] = (
        note: (name: name, today: days == 0),
        key: '${stamp.by}|${stamp.at.millisecondsSinceEpoch}',
      );
    }
    final bySave = <String, List<String>>{};
    open.forEach((id, v) => (bySave[v.key] ??= []).add(id));
    final bulkIds = <String>{};
    for (final ids in bySave.values) {
      if (ids.length < bulkThreshold) continue;
      final note = open[ids.first]!.note;
      // The newest big save is the line; it names the week, not the dishes.
      _bulk ??= note;
      bulkIds.addAll(ids);
    }
    _notes = {
      for (final e in open.entries)
        if (!bulkIds.contains(e.key)) e.key: e.value.note,
    };
  }

  @override
  void dispose() {
    unawaited(_dinersSub?.cancel());
    _seen.dispose();
    super.dispose();
  }
}
