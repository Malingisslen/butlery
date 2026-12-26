import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/week_dish_tracker.dart';

/// The signed-in person's own recipes marked "Ta med nästa vecka", as the
/// device holds them.
abstract interface class NextWeekMarks {
  /// When [recipeId], a recipe of the person's own, was marked; null when it
  /// is not.
  DateTime? markedAt(String recipeId);

  /// Shows [recipeId] as marked at [at], or as not marked, without a write.
  void show(String recipeId, DateTime? at);
}

/// What one week save does to the marks: [added] are the dishes it puts in
/// the week, [marks] what is to be written on the person's own recipes in the
/// same batch, null taking a mark off.
class WeekSaveTake {
  const WeekSaveTake._(this.plan, this.added, this.marks, this._before);

  final WeeklyMenuPlan plan;
  final List<WeeklyMenuPlanEntry> added;
  final Map<String, DateTime?> marks;
  final Map<String, DateTime?> _before;
}

typedef _Taken = ({String? revId, Map<String, DateTime> marks});

/// Takes the marks a week save fulfils, and gives them back when the save
/// built right on it takes the dishes out again (Ångra) (BUT-2541).
class NextWeekTakes {
  NextWeekTakes({NextWeekMarks? marks}) : _marks = marks;

  final NextWeekMarks? _marks;
  final WeekDishTracker _tracker = WeekDishTracker();
  final Map<String, _Taken> _lastTaken = {};

  void know(WeeklyMenuPlan week) => _tracker.know(week);

  bool knowsBaseOf(WeeklyMenuPlan plan) => _tracker.knowsBaseOf(plan);

  /// Call right before [plan] is saved, and [refused] when that fails. The
  /// device shows the marks as changed at once, as it does the week.
  WeekSaveTake saving(WeeklyMenuPlan plan, {required String? currentUserId}) {
    final added = _tracker.saving(plan);
    final marks = _marks;
    final previous = _lastTaken.remove(plan.id);
    if (marks == null || currentUserId == null) {
      return WeekSaveTake._(plan, added, const {}, const {});
    }
    final before = <String, DateTime?>{};
    final after = <String, DateTime?>{};
    void change(String recipeId, DateTime? from, DateTime? to) {
      before[recipeId] = from;
      after[recipeId] = to;
    }

    if (previous != null && previous.revId == plan.baseRevId) {
      final standing = {for (final e in plan.entries) e.recipeId};
      for (final MapEntry(key: id, value: at) in previous.marks.entries) {
        if (standing.contains(id) || marks.markedAt(id) != null) continue;
        change(id, null, at);
      }
    }
    final taken = <String, DateTime>{};
    // A dish written into a week that has ended is a note of what was eaten.
    final ended = plan.weekStartDate.isBefore(
      IsoWeekUtils.weekStartOf(clock.now()),
    );
    if (!ended) {
      for (final entry in added) {
        final owner = entry.recipeOwnerId.orEmpty();
        if (owner.isNotEmpty && owner != currentUserId) continue;
        final at = marks.markedAt(entry.recipeId);
        if (at == null) continue;
        taken[entry.recipeId] = at;
        change(entry.recipeId, at, null);
      }
    }
    if (taken.isNotEmpty) {
      _lastTaken[plan.id] = (revId: plan.revId, marks: taken);
    }
    after.forEach(marks.show);
    return WeekSaveTake._(plan, added, after, before);
  }

  /// The save of [take] was refused; [stored] is the week the server holds,
  /// when it is known.
  void refused(WeekSaveTake take, {WeeklyMenuPlan? stored}) {
    _tracker.refused(take.plan, take.added);
    if (stored != null) _tracker.know(stored);
    if (_lastTaken[take.plan.id]?.revId == take.plan.revId) {
      _lastTaken.remove(take.plan.id);
    }
    take._before.forEach((id, at) => _marks?.show(id, at));
  }
}
