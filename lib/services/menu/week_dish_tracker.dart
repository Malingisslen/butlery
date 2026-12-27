import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Which dishes a save puts in a week, as opposed to those that already stood
/// there (BUT-2541). "Ta med nästa vecka" is over when a save adds the dish;
/// a dish that stood in the week when it was marked is not such a save.
///
/// A dish counts as added when its entry, with that recipe, has not been in
/// any copy of the week seen this session. So a move, a swap taken back and
/// Ångra, which keep the entry's id, add nothing.
class WeekDishTracker {
  final Map<String, _SeenWeek> _weeks = {};

  /// [week] was read from, or is known to stand in, the store.
  void know(WeeklyMenuPlan week) => _note(week);

  /// Whether the revision [plan] was built on has been seen.
  bool knowsBaseOf(WeeklyMenuPlan plan) =>
      _weeks[plan.id]?.revisions.contains(plan.baseRevId) ?? false;

  /// Notes [plan] as saved and returns the dishes it adds. Empty when the
  /// revision it is built on has not been seen: what stood there is then not
  /// known, and a mark kept too long is better than one lost.
  List<WeeklyMenuPlanEntry> saving(WeeklyMenuPlan plan) {
    final known = knowsBaseOf(plan);
    final fresh = _note(plan);
    return known ? fresh : const [];
  }

  /// [plan]'s save was refused, so the dishes it [added] never stood there.
  void refused(WeeklyMenuPlan plan, List<WeeklyMenuPlanEntry> added) {
    final seen = _weeks[plan.id];
    if (seen == null) return;
    seen.revisions.remove(plan.revId);
    for (final entry in added) {
      seen.dishes.remove(_key(entry));
    }
  }

  List<WeeklyMenuPlanEntry> _note(WeeklyMenuPlan week) {
    final seen = _weeks.putIfAbsent(week.id, _SeenWeek.new);
    seen.revisions.add(week.revId);
    return [
      for (final entry in week.entries)
        if (seen.dishes.add(_key(entry))) entry,
    ];
  }

  static (String, String) _key(WeeklyMenuPlanEntry entry) =>
      (entry.id, entry.recipeId);
}

class _SeenWeek {
  final Set<String?> revisions = {};
  final Set<(String, String)> dishes = {};
}
