import 'package:collection/collection.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/party_merge.dart';

/// What became of my edit when it met a save someone else made first
/// (BUT-2561). The names are the `outcome` of `household_week_merged`.
enum HouseholdMergeOutcome {
  /// Both edits are in the week.
  merged('merged'),

  /// Both changed the same dish or meal, and mine replaced theirs: the
  /// later save wins (Malin, 8 Dec).
  sameDish('same_dish'),

  /// The week I built on was not known here, so theirs stands and my dishes
  /// that are not in it are listed. The list is empty when what went was a
  /// party of mine.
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
/// meal, so mine stands there too. A party's middag is never a box.
/// Every comparison ignores who changed what
/// and when: the stamps are a courtesy, never content.
abstract final class HouseholdWeekMerge {
  /// [base] is the revision [mine] was built on, or null when it is not known
  /// here. [suitsLunchbox] runs the boxes' follow of their middag again on
  /// the merged week; left out, the boxes are merged as they stand.
  ///
  /// [gone] are people no longer in the household. They come out of [base]
  /// too: out of [mine] alone, meals I never touched would look changed by me
  /// and replace theirs.
  static WeekMergeResult merge({
    required WeeklyMenuPlan? base,
    required WeeklyMenuPlan mine,
    required WeeklyMenuPlan theirs,
    bool Function(String recipeId)? suitsLunchbox,
    Recipe? Function(String recipeId)? recipeFor,
    Set<String> gone = const {},
  }) {
    if (base == null) return _withoutBase(mine, theirs);
    if (gone.isNotEmpty) {
      base = HouseholdWeekRemovedPeople.without(base, gone);
      mine = HouseholdWeekRemovedPeople.without(mine, gone);
    }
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

    final parties = PartyMerge.merge(base: base, mine: mine, theirs: theirs);
    final boxCount = boxes.length;
    boxes.removeWhere(
      (at, _) =>
          at.slot == MealSlot.middag && (parties?.containsKey(at.day) ?? false),
    );
    if (boxes.length != boxCount) bothChanged();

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
      entries: withoutStrayCourses(placed.entries, parties),
      parties: parties,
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
      // Worked out by each phone, not chosen, so two that differ are no
      // conflict to tell anyone about: theirs stands.
      usualEaters: _unflat(
        _mergeKeyed(
          _flat(base.usualEaters),
          _flat(theirs.usualEaters),
          _flat(mine.usualEaters),
          (a, b) => a == b,
          onBothChanged: () {},
        ),
      ),
    );
    if (suitsLunchbox != null) {
      merged = LunchboxFollow.apply(
        before: theirs,
        after: merged,
        suitsLunchbox: suitsLunchbox,
        recipeFor: recipeFor,
      ).plan;
    }
    final room = _withinSwapCap(merged, fromMine, theirsById);
    merged = LeftoverDinnerFollow.afterMerge(
      room.plan,
      mine: mine,
      theirs: theirs,
    );
    return WeekMergeResult(
      plan: merged,
      outcome: room.lost.isNotEmpty
          ? HouseholdMergeOutcome.lost
          : sameDish
          ? HouseholdMergeOutcome.sameDish
          : HouseholdMergeOutcome.merged,
      overridden: List.unmodifiable(overridden),
      lost: List.unmodifiable(room.lost),
    );
  }

  /// [week] with no more swaps than it stores (BUT-2488). Two
  /// people can each fill the last room, and a swap left out when the week is
  /// written would leave the dish shown as something it is not, so my latest
  /// swapped dishes go back to how theirs stand and are reported as lost.
  static ({WeeklyMenuPlan plan, List<WeeklyMenuPlanEntry> lost}) _withinSwapCap(
    WeeklyMenuPlan week,
    Set<String> fromMine,
    Map<String, WeeklyMenuPlanEntry> theirs,
  ) {
    int swapsOn(WeeklyMenuPlanEntry e) =>
        e.variants.where((v) => !v.isChoice).length;
    var over =
        week.entries.fold(0, (sum, e) => sum + swapsOn(e)) -
        (week.householdId == null
            ? kMaxWeekVariants
            : kMaxHouseholdWeekVariants);
    if (over <= 0) return (plan: week, lost: const []);
    final entries = [...week.entries];
    final lost = <WeeklyMenuPlanEntry>[];
    for (var i = entries.length - 1; i >= 0 && over > 0; i--) {
      final mine = entries[i];
      if (!fromMine.contains(mine.id)) continue;
      final stored = theirs[mine.id];
      // Never my dish without its swaps: it would be judged as written. A dish
      // theirs does not hold goes out; another recipe of theirs comes back
      // where mine stood.
      final back = stored == null
          ? null
          : stored.recipeId == mine.recipeId
          ? mine.copyWith(variants: stored.variants)
          : stored.copyWith(day: mine.day, slot: mine.slot);
      final kept = back == null ? 0 : swapsOn(back);
      if (kept >= swapsOn(mine)) continue;
      over -= swapsOn(mine) - kept;
      if (back == null) {
        entries.removeAt(i);
      } else {
        entries[i] = back;
      }
      lost.add(mine);
    }
    return (plan: week.copyWith(entries: entries), lost: lost);
  }

  /// Whether [a] and [b] hold the same week: dishes, boxes, who is home, who
  /// is away, how many eat and the parties. Revision, stamps and contributors are not
  /// compared.
  static bool sameContent(WeeklyMenuPlan a, WeeklyMenuPlan b) {
    if (a.entries.length != b.entries.length) return false;
    final other = _byId(b.entries);
    if (other.length != b.entries.length) return false;
    for (final e in a.entries) {
      if (!sameEntry(e, other[e.id])) return false;
    }
    return PartyMerge.sameParties(a.parties, b.parties) &&
        _sameKeyed(a.lunchboxes, b.lunchboxes, _sameBox) &&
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
        ) &&
        _sameKeyed(
          _flat(a.usualEaters),
          _flat(b.usualEaters),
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
        a.course == b.course &&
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
  /// it, or the same recipe at the same day and meal. My parties are kept
  /// ([PartyMerge.onTop]).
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
    final plan = PartyMerge.onTop(mine, theirs);
    final keptParties = DayOfWeek.values.every(
      (day) => !mine.isPartyOn(day) || plan.isPartyOn(day),
    );
    return WeekMergeResult(
      plan: plan,
      outcome: lost.isEmpty && keptParties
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
