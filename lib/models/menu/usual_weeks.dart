import 'package:collection/collection.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// One of the household's usual weeks ("Barnvecka"): which evenings get a
/// middag, which days get a lunchbox and who is not there.
class NamedUsualWeek {
  const NamedUsualWeek({
    required this.id,
    required this.name,
    required this.dinnerDays,
    this.lunchboxDays = const {},
    this.away = const {},
    this.count,
  });

  static const int maxNameLength = 24;

  final String id;
  final String name;
  final Set<DayOfWeek> dinnerDays;
  final Set<DayOfWeek> lunchboxDays;

  /// Roster member ids who do not eat this week. Those away, not those home,
  /// so that someone who joins the household later counts as home.
  final Set<String> away;

  /// How many eat, for a household with no family entered; null otherwise.
  final int? count;

  /// The members of [roster] who eat this week, or null for everyone. When
  /// nobody is left, as when those who ate have moved out, the list is old and
  /// not a choice, so it reads as everyone.
  List<String>? eatersOf(Iterable<String> roster) {
    final all = roster.toList();
    final eating = [
      for (final id in all)
        if (!away.contains(id)) id,
    ];
    return eating.isEmpty || eating.length == all.length ? null : eating;
  }

  NamedUsualWeek copyWith({
    String? name,
    Set<DayOfWeek>? dinnerDays,
    Set<DayOfWeek>? lunchboxDays,
    Set<String>? away,
    int? Function()? count,
  }) => NamedUsualWeek(
    id: id,
    name: name ?? this.name,
    dinnerDays: dinnerDays ?? this.dinnerDays,
    lunchboxDays: lunchboxDays ?? this.lunchboxDays,
    away: away ?? this.away,
    count: count == null ? this.count : count(),
  );

  static const _sets = SetEquality<Object>();

  @override
  bool operator ==(Object other) =>
      other is NamedUsualWeek &&
      other.id == id &&
      other.name == name &&
      other.count == count &&
      _sets.equals(other.dinnerDays, dinnerDays) &&
      _sets.equals(other.lunchboxDays, lunchboxDays) &&
      _sets.equals(other.away, away);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    count,
    _sets.hash(dinnerDays),
    _sets.hash(lunchboxDays),
    _sets.hash(away),
  );
}

/// The usual weeks of a person or a household, and which one applies when.
///
/// With a [pattern] two of them take turns, and a pick turns one calendar week
/// around or names another usual week for it. Without one the person changes
/// week by hand, and a pick stands from its week until the next pick.
class UsualWeeks {
  UsualWeeks({
    required List<NamedUsualWeek> weeks,
    this.pattern,
    Map<String, String> picks = const {},
    this.current,
    this.leftoverDinners = true,
  }) : assert(weeks.isNotEmpty && weeks.length <= maxWeeks),
       weeks = List.unmodifiable(weeks),
       picks = Map.unmodifiable(picks);

  static const String field = 'usualWeeks';
  static const int maxWeeks = 4;
  static const int maxPicks = 12;
  static const int maxPeople = 50;

  /// The pick that turns the pattern around for one calendar week.
  static const String flip = 'flip';

  final List<NamedUsualWeek> weeks;
  final UsualWeekPattern? pattern;

  /// `IsoWeekUtils.weekKeyOf` → [flip] or a usual week's id.
  final Map<String, String> picks;

  /// The week last chosen by hand before every pick; only without [pattern].
  final String? current;

  /// Whether an evening may be made of leftovers, the same for every week.
  final bool leftoverDinners;

  NamedUsualWeek? byId(String? id) => weeks.firstWhereOrNull((w) => w.id == id);

  /// The usual week at [slot] on [date].
  NamedUsualWeek weekAt(DateTime date, MealSlot slot) {
    final key = IsoWeekUtils.weekKeyOf(date);
    final pattern = this.pattern;
    if (pattern == null) return _byHand(key);
    final pick = picks[key];
    return byId(pick) ??
        byId(pattern.weekIdAt(date, slot, flipped: pick == flip)) ??
        weeks.first;
  }

  NamedUsualWeek _byHand(String key) {
    // The keys are zero-padded, so they sort by time.
    final latest = picks.keys
        .where((k) => k.compareTo(key) <= 0 && byId(picks[k]) != null)
        .fold<String?>(
          null,
          (best, k) => best == null || k.compareTo(best) > 0 ? k : best,
        );
    return byId(latest == null ? current : picks[latest]) ?? weeks.first;
  }

  /// The picks as they are once the calendar week [weekKey] is set to [pick],
  /// null taking its pick away, and past weeks are dropped. The newest dropped
  /// one stays in force as `current` when there is no pattern.
  UsualWeeks withPick(String weekKey, String? pick, {required DateTime now}) {
    final thisWeek = IsoWeekUtils.weekKeyOf(now);
    final kept = {
      for (final e in picks.entries)
        if (e.key.compareTo(thisWeek) >= 0) e.key: e.value,
    };
    if (pick == null) {
      kept.remove(weekKey);
    } else {
      kept[weekKey] = pick;
      if (kept.length > maxPicks) {
        // The one furthest ahead is the one least likely to be missed.
        kept.remove(
          kept.keys
              .where((k) => k != weekKey)
              .reduce((a, b) => a.compareTo(b) > 0 ? a : b),
        );
      }
    }
    final before = IsoWeekUtils.weekKeyOf(
      DateTime(now.year, now.month, now.day - 7),
    );
    return UsualWeeks(
      weeks: weeks,
      pattern: pattern,
      picks: kept,
      current: pattern == null ? _byHand(before).id : null,
      leftoverDinners: leftoverDinners,
    );
  }

  /// These weeks with [pattern], null for "Jag byter själv". Every pick was
  /// made against the earlier pattern, so none is kept.
  UsualWeeks withPattern(UsualWeekPattern? pattern, {String? current}) =>
      UsualWeeks(
        weeks: weeks,
        pattern: pattern,
        current: pattern == null ? current ?? weeks.first.id : null,
        leftoverDinners: leftoverDinners,
      );

  UsualWeeks withLeftoverDinners(bool wanted) => UsualWeeks(
    weeks: weeks,
    pattern: pattern,
    picks: picks,
    current: current,
    leftoverDinners: wanted,
  );

  /// These weeks with [week] in place of the one with its id, or added last.
  UsualWeeks withWeek(NamedUsualWeek week) => UsualWeeks(
    weeks: byId(week.id) == null
        ? [...weeks, week]
        : [for (final w in weeks) w.id == week.id ? week : w],
    pattern: pattern,
    picks: picks,
    current: current,
    leftoverDinners: leftoverDinners,
  );

  /// These weeks without [id]. A pattern it was part of goes with it, and the
  /// other week of that pattern then applies until someone changes; no third
  /// week steps into the pattern on its own.
  UsualWeeks without(String id) {
    assert(weeks.length > 1);
    final left = [
      for (final w in weeks)
        if (w.id != id) w,
    ];
    final pattern = this.pattern;
    if (pattern != null && pattern.names(id)) {
      final other = pattern.first == id ? pattern.second : pattern.first;
      return UsualWeeks(
        weeks: left,
        current: other,
        leftoverDinners: leftoverDinners,
      );
    }
    return UsualWeeks(
      weeks: left,
      pattern: pattern,
      picks: {
        for (final e in picks.entries)
          if (e.value != id) e.key: e.value,
      },
      current: current == id ? null : current,
      leftoverDinners: leftoverDinners,
    );
  }

  static const _list = ListEquality<NamedUsualWeek>();
  static const _map = MapEquality<String, String>();

  @override
  bool operator ==(Object other) =>
      other is UsualWeeks &&
      _list.equals(other.weeks, weeks) &&
      other.pattern == pattern &&
      _map.equals(other.picks, picks) &&
      other.current == current &&
      other.leftoverDinners == leftoverDinners;

  @override
  int get hashCode => Object.hash(
    _list.hash(weeks),
    pattern,
    _map.hash(picks),
    current,
    leftoverDinners,
  );
}
