import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Who-changed-what on a household week, decided at its save and nowhere
/// else (BUT-2561). The stamps are a courtesy for the household, so a doubt
/// leaves a dish without a new stamp rather than naming the wrong person.
abstract final class HouseholdWeekAttribution {
  /// A dish's stamp is dropped at the first save after this much time, by
  /// the saving phone's clock; the app stops showing it well before.
  static const Duration dishStampLifetime = Duration(days: 2);

  /// [plan], about to be saved by [actorId] at [now], with its stamps set.
  ///
  /// [baseEntries] are the dishes of the revision [plan] was built on, or null
  /// when that revision is not known here. Against a known base, a new dish
  /// or one with another recipe, day or meal is stamped [actorId] at [now],
  /// and any other dish keeps the base's stamp, whatever stamp [plan] carries.
  /// With no base, no dish gets a new stamp. The week itself is stamped on
  /// every save.
  ///
  /// [plan.contributorUserIds] must already be the list this save writes,
  /// [actorId] in it as `firestore.rules` requires: a dish stamp naming
  /// anyone outside it is removed, so account erasure, which finds a week
  /// through that list, also finds every name on it.
  static WeeklyMenuPlan stamp({
    required WeeklyMenuPlan plan,
    required List<WeeklyMenuPlanEntry>? baseEntries,
    required String actorId,
    required DateTime now,
  }) {
    final fresh = ChangeStamp(by: actorId, at: now);
    final traced = plan.contributorUserIds.toSet();
    final base = baseEntries == null
        ? null
        : {for (final e in baseEntries.reversed) e.id: e};
    ChangeStamp? kept(ChangeStamp? s) =>
        s == null ||
            !traced.contains(s.by) ||
            s.isOlderThan(dishStampLifetime, now)
        ? null
        : s;
    final entries = [
      for (final e in plan.entries)
        e.withChanged(kept(_stampFor(e, base, fresh))),
    ];
    assert(traced.contains(actorId), 'the saver is always a contributor');
    return plan.copyWith(
      entries: entries,
      lastChanged: fresh,
      updatedAt: plan.updatedAt,
    );
  }

  static ChangeStamp? _stampFor(
    WeeklyMenuPlanEntry entry,
    Map<String, WeeklyMenuPlanEntry>? base,
    ChangeStamp fresh,
  ) {
    if (base == null) return entry.changed;
    final before = base[entry.id];
    if (before == null || !sameDish(before, entry)) return fresh;
    return before.changed;
  }

  /// Whether [a] and [b] place the same recipe at the same day and meal,
  /// whatever either says about who changed it.
  static bool sameDish(WeeklyMenuPlanEntry a, WeeklyMenuPlanEntry b) =>
      a.recipeId == b.recipeId &&
      a.day == b.day &&
      a.slot == b.slot &&
      a.course == b.course;
}
