import 'package:collection/collection.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';

/// What became of my edit when it met a save someone else made first
/// (BUT-2561). The names are the `outcome` of `household_week_merged`.
enum HouseholdMergeOutcome {
  /// Both edits are in the week.
  merged('merged'),

  /// Both changed the same dish or meal, and mine replaced theirs: the
  /// later save wins (Malin, 8 Dec).
  sameDish('same_dish'),

  /// The week I built on was not known here, so theirs stands and my dishes
  /// that are not in it are listed.
  lost('lost');

  const HouseholdMergeOutcome(this.analyticsName);
  final String analyticsName;
}

class WeekMergeResult {
  const WeekMergeResult({
    required this.plan,
    required this.outcome,
    this.overridden = const [],
    this.lost = const [],
  });

  /// [HouseholdWeekMerge.merge]'s `theirs` as the revision it is, holding the
  /// merged week, so the save built on it names theirs as its base.
  final WeeklyMenuPlan plan;
  final HouseholdMergeOutcome outcome;

  /// Their dishes my edit replaced.
  final List<WeeklyMenuPlanEntry> overridden;

  /// My dishes that are not in [plan].
  final List<WeeklyMenuPlanEntry> lost;
}

/// The three-way merge of a household week. Pure.
///
/// Dishes are matched by entry id; who is home, who is away, how many eat
/// and the boxes by day and meal. A part only I changed comes from mine, a
/// part only they changed from theirs, and a part we both changed from mine.
/// Two dishes at one lunch or middag, or a dish and a box there, are one
/// meal, so mine stands there too. Every comparison ignores who changed what
/// and when: the stamps are a courtesy, never content.
abstract final class HouseholdWeekMerge {
  /// [base] is the revision [mine] was built on, or null when it is not known
  /// here. [suitsLunchbox] runs the boxes' follow of their middag again on
  /// the merged week; left out, the boxes are merged as they stand.
  static WeekMergeResult merge({
    required WeeklyMenuPlan? base,
    required WeeklyMenuPlan mine,
    required WeeklyMenuPlan theirs,
    bool Function(String recipeId)? suitsLunchbox,
  }) {
    if (base == null) return _withoutBase(mine, theirs);
    var sameDish = false;
    void bothChanged() => sameDish = true;

    final byId = <String, WeeklyMenuPlanEntry>{};
    final fromMine = <String>{};
    final fromTheirs = <String>{};
    final overridden = <WeeklyMenuPlanEntry>[];
    final baseById = _byId(base.entries);
    final mineById = _byId(mine.entries);
    final theirsById = _byId(theirs.entries);
    for (final id in {...theirsById.keys, ...mineById.keys, ...baseById.keys}) {
      final b = baseById[id], m = mineById[id], t = theirsById[id];
      if (sameEntry(b, m)) {
        if (t != null) byId[id] = t;
        if (!sameEntry(b, t)) fromTheirs.add(id);
        continue;
      }
      if (!sameEntry(b, t) && !sameEntry(m, t)) {
        bothChanged();
        if (t != null) overridden.add(t);
      }
      if (m != null) {
        byId[id] = m;
        fromMine.add(id);
      }
    }

    final boxesFromMine = <BoxSlot>{};
    final boxesFromTheirs = <BoxSlot>{};
    final boxes = _mergeKeyed<BoxSlot, Lunchbox>(
      base.lunchboxes,
      mine.lunchboxes,
      theirs.lunchboxes,
      _sameBox,
      onBothChanged: bothChanged,
      fromMine: boxesFromMine,
      fromTheirs: boxesFromTheirs,
    );

    final entries = [
      for (final id in [...theirsById.keys, ...mineById.keys]) ?byId.remove(id),
    ];
    final placed = _onePerMeal(
      entries: entries,
      boxes: boxes,
      mine: (entries: fromMine, boxes: boxesFromMine),
      theirs: (entries: fromTheirs, boxes: boxesFromTheirs),
      overridden: overridden,
    );
    if (placed.displaced) sameDish = true;

    var merged = theirs.copyWith(
      entries: placed.entries,
      lunchboxes: placed.boxes,
      presenceBySlot: _unflat(
        _mergeKeyed(
          _flat(base.presenceBySlot),
          _flat(mine.presenceBySlot),
          _flat(theirs.presenceBySlot),
          _sameList,
          onBothChanged: bothChanged,
        ),
      ),
      awayBySlot: _unflat(
        _mergeKeyed(
          _flat(base.awayBySlot),
          _flat(mine.awayBySlot),
          _flat(theirs.awayBySlot),
          _sameList,
          onBothChanged: bothChanged,
        ),
      ),
      eaterCounts: _unflat(
        _mergeKeyed<_Meal, int>(
          _flat(base.eaterCounts),
          _flat(mine.eaterCounts),
          _flat(theirs.eaterCounts),
          (a, b) => a == b,
          onBothChanged: bothChanged,
        ),
      ),
    );
    if (suitsLunchbox != null) {
      merged = LunchboxFollow.apply(
        before: theirs,
        after: merged,
        suitsLunchbox: suitsLunchbox,
      ).plan;
    }
    merged = LeftoverDinnerFollow.afterMerge(
      merged,
      mine: mine,
      theirs: theirs,
    );
    return WeekMergeResult(
      plan: merged,
      outcome: sameDish
          ? HouseholdMergeOutcome.sameDish
          : HouseholdMergeOutcome.merged,
      overridden: List.unmodifiable(overridden),
    );
  }

  /// Whether [a] and [b] hold the same week: dishes, boxes, who is home, who
  /// is away and how many eat. Revision, stamps and contributors are not
  /// compared.
  static bool sameContent(WeeklyMenuPlan a, WeeklyMenuPlan b) {
    if (a.entries.length != b.entries.length) return false;
    final other = _byId(b.entries);
    if (other.length != b.entries.length) return false;
    for (final e in a.entries) {
      if (!sameEntry(e, other[e.id])) return false;
    }
    return _sameKeyed(a.lunchboxes, b.lunchboxes, _sameBox) &&
        _sameKeyed(
          _flat(a.presenceBySlot),
          _flat(b.presenceBySlot),
          _sameList,
        ) &&
        _sameKeyed(_flat(a.awayBySlot), _flat(b.awayBySlot), _sameList) &&
        _sameKeyed(
          _flat(a.eaterCounts),
          _flat(b.eaterCounts),
          (x, y) => x == y,
        );
  }

  /// Whether [a] and [b] are the same dish in the same place with the same
  /// choices and cook, whoever is named as having changed it. Two nulls are the same absence.
  static bool sameEntry(WeeklyMenuPlanEntry? a, WeeklyMenuPlanEntry? b) {
    if (a == null || b == null) return a == null && b == null;
    return a.id == b.id &&
        a.day == b.day &&
        a.slot == b.slot &&
        a.recipeId == b.recipeId &&
        a.recipeTitle == b.recipeTitle &&
        a.recipeImageUrl == b.recipeImageUrl &&
        a.proposedBy == b.proposedBy &&
        a.recipeOwnerId == b.recipeOwnerId &&
        a.cookId == b.cookId &&
        const ListEquality<String>().equals(a.votedInBy, b.votedInBy) &&
        const ListEquality<EntryVariant>().equals(a.variants, b.variants);
  }

  /// Theirs stands. A dish of mine is listed as not in it unless theirs holds
  /// it, or the same recipe at the same day and meal.
  static WeekMergeResult _withoutBase(
    WeeklyMenuPlan mine,
    WeeklyMenuPlan theirs,
  ) {
    final theirsById = _byId(theirs.entries);
    final lost = [
      for (final e in mine.entries)
        if (!sameEntry(e, theirsById[e.id]) &&
            !theirs.entries.any(
              (t) =>
                  t.recipeId == e.recipeId &&
                  t.day == e.day &&
                  t.slot == e.slot,
            ))
          e,
    ];
    return WeekMergeResult(
      plan: theirs,
      outcome: lost.isEmpty
          ? HouseholdMergeOutcome.merged
          : HouseholdMergeOutcome.lost,
      lost: List.unmodifiable(lost),
    );
  }

  /// At a lunch or middag where my edit put a dish or a box, a dish or box
  /// their edit put there goes: the two are one meal. A part neither edit
  /// moved stays, so a meal that already held two still does.
  static ({
    List<WeeklyMenuPlanEntry> entries,
    Map<BoxSlot, Lunchbox> boxes,
    bool displaced,
  })
  _onePerMeal({
    required List<WeeklyMenuPlanEntry> entries,
    required Map<BoxSlot, Lunchbox> boxes,
    required _Sources mine,
    required _Sources theirs,
    required List<WeeklyMenuPlanEntry> overridden,
  }) {
    final mineAt = <_Meal>{
      for (final e in entries)
        if (!e.slot.isMulti && mine.entries.contains(e.id)) (e.day, e.slot),
      for (final at in boxes.keys)
        if (!at.slot.isMulti && mine.boxes.contains(at)) (at.day, at.slot),
    };
    final dropped = <String>{};
    for (final e in entries) {
      if (theirs.entries.contains(e.id) && mineAt.contains((e.day, e.slot))) {
        dropped.add(e.id);
        overridden.add(e);
      }
    }
    final keptBoxes = {
      for (final MapEntry(key: at, value: box) in boxes.entries)
        if (!theirs.boxes.contains(at) || !mineAt.contains((at.day, at.slot)))
          at: box,
    };
    final displaced = dropped.isNotEmpty || keptBoxes.length != boxes.length;
    return (
      entries: [
        for (final e in entries)
          if (!dropped.contains(e.id)) e,
      ],
      boxes: keptBoxes,
      displaced: displaced,
    );
  }

  static Map<K, V> _mergeKeyed<K, V>(
    Map<K, V> base,
    Map<K, V> mine,
    Map<K, V> theirs,
    bool Function(V a, V b) same, {
    required void Function() onBothChanged,
    Set<K>? fromMine,
    Set<K>? fromTheirs,
  }) {
    bool eq(V? a, V? b) =>
        a == null || b == null ? a == null && b == null : same(a, b);
    final out = <K, V>{};
    for (final k in {...theirs.keys, ...mine.keys, ...base.keys}) {
      final b = base[k], m = mine[k], t = theirs[k];
      final V? v;
      if (eq(b, m)) {
        v = t;
        if (!eq(b, t)) fromTheirs?.add(k);
      } else {
        if (!eq(b, t) && !eq(m, t)) onBothChanged();
        v = m;
        fromMine?.add(k);
      }
      if (v != null) out[k] = v;
    }
    return out;
  }

  static bool _sameKeyed<K, V>(
    Map<K, V> a,
    Map<K, V> b,
    bool Function(V x, V y) same,
  ) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      final other = b[key];
      if (other == null || !same(value, other)) return false;
    }
    return true;
  }

  static Map<String, WeeklyMenuPlanEntry> _byId(
    List<WeeklyMenuPlanEntry> entries,
  ) => {for (final e in entries.reversed) e.id: e};

  static bool _sameBox(Lunchbox a, Lunchbox b) =>
      const DeepCollectionEquality().equals(a.toMap(), b.toMap());

  static bool _sameList(List<String> a, List<String> b) =>
      const ListEquality<String>().equals(a, b);

  static Map<_Meal, V> _flat<V>(Map<DayOfWeek, Map<MealSlot, V>> byDay) => {
    for (final MapEntry(key: day, value: bySlot) in byDay.entries)
      for (final MapEntry(key: slot, :value) in bySlot.entries)
        (day, slot): value,
  };

  static Map<DayOfWeek, Map<MealSlot, V>> _unflat<V>(Map<_Meal, V> flat) {
    final out = <DayOfWeek, Map<MealSlot, V>>{};
    for (final MapEntry(key: (day, slot), :value) in flat.entries) {
      out.putIfAbsent(day, () => {})[slot] = value;
    }
    return out;
  }
}

typedef _Meal = (DayOfWeek, MealSlot);

/// The dish ids and box meals one side's edit put into the merged week.
typedef _Sources = ({Set<String> entries, Set<BoxSlot> boxes});
