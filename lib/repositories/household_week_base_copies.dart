import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Revisions of household weeks this device has read from the server or sent
/// itself, by week id and `revId`: the base a save is compared against to
/// tell which dishes it changed (BUT-2561). In memory only, and for one
/// account and one household at a time, so a copy never outlives the scope
/// it was read in.
///
/// Per week it keeps the newest revision the server has confirmed and every
/// revision since the oldest own save still unconfirmed, as a later save can
/// be built on any of them.
class HouseholdWeekBaseCopies {
  static const int maxPerWeek = 20;

  /// Weeks kept at once, the least recently recorded dropped first.
  static const int maxWeeks = 12;

  String? _uid;
  String? _householdId;
  final Map<String, List<_Copy>> _byWeek = {};

  /// [plan] as the server holds it.
  void recordServer(String uid, WeeklyMenuPlan plan) =>
      _record(uid, plan, confirmed: true);

  /// [plan] as this device is sending it, before the server answers.
  void recordPending(String uid, WeeklyMenuPlan plan) =>
      _record(uid, plan, confirmed: false);

  /// The server took [plan].
  void confirm(String uid, WeeklyMenuPlan plan) =>
      _record(uid, plan, confirmed: true);

  /// The server did not take [plan], so no save can be built on it.
  void forget(String uid, WeeklyMenuPlan plan) {
    if (uid != _uid) return;
    final copies = _byWeek[plan.id];
    copies?.removeWhere((c) => !c.confirmed && c.plan.revId == plan.revId);
    if (copies != null) _prune(copies);
  }

  /// The revision [revId] of week [weekId], or null when it is not here.
  WeeklyMenuPlan? lookup(String uid, String weekId, String revId) {
    if (uid != _uid) return null;
    for (final c in _byWeek[weekId] ?? const <_Copy>[]) {
      if (c.plan.revId == revId) return c.plan;
    }
    return null;
  }

  /// The dishes of the revision [plan] was built on, or null when it is not
  /// here. None when [plan] names no base: `firestore.rules` takes such a
  /// save only as the week's creation, and every server writer of a
  /// household week sets a `revId`.
  List<WeeklyMenuPlanEntry>? entriesBefore(String uid, WeeklyMenuPlan plan) {
    final baseRevId = plan.baseRevId;
    if (baseRevId == null) return const [];
    return lookup(uid, plan.id, baseRevId)?.entries;
  }

  void clear() {
    _byWeek.clear();
    _uid = null;
    _householdId = null;
  }

  void _record(String uid, WeeklyMenuPlan plan, {required bool confirmed}) {
    final revId = plan.revId;
    if (revId == null) return;
    if (uid != _uid || plan.householdId != _householdId) {
      clear();
      _uid = uid;
      _householdId = plan.householdId;
    }
    final copies = _byWeek.remove(plan.id) ?? <_Copy>[];
    _byWeek[plan.id] = copies;
    final at = copies.indexWhere((c) => c.plan.revId == revId);
    if (at == -1) {
      copies.add(_Copy(plan, confirmed));
    } else {
      copies[at] = _Copy(plan, confirmed || copies[at].confirmed);
    }
    _prune(copies);
    while (_byWeek.length > maxWeeks) {
      _byWeek.remove(_byWeek.keys.first);
    }
  }

  static void _prune(List<_Copy> copies) {
    final newestConfirmed = copies.lastIndexWhere((c) => c.confirmed);
    final oldestPending = copies.indexWhere((c) => !c.confirmed);
    final keepFrom =
        [
              newestConfirmed,
              oldestPending,
            ]
            .where((i) => i >= 0)
            .fold<int?>(null, (a, i) => a == null || i < a ? i : a);
    if (keepFrom != null && keepFrom > 0) copies.removeRange(0, keepFrom);
    if (copies.length > maxPerWeek) {
      copies.removeRange(0, copies.length - maxPerWeek);
    }
  }
}

class _Copy {
  final WeeklyMenuPlan plan;
  final bool confirmed;
  const _Copy(this.plan, this.confirmed);
}
