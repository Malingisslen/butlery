import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// `usualWeeks` as it is stored on the account's settings and on a household.
abstract final class UsualWeeksFields {
  static const String weeks = 'weeks';
  static const String pattern = 'pattern';
  static const String picks = 'picks';
  static const String current = 'current';
  static const String leftovers = 'leftovers';

  /// The [serverEpoch] the saved copy was built on.
  static const String epoch = 'epoch';

  /// Beside `usualWeeks`, not in it, so that it outlives the weeks. It is the
  /// server's to raise.
  static const String serverEpoch = 'usualWeeksEpoch';

  /// Everyone named in some week's [away], since Firestore cannot search the
  /// lists inside [weeks].
  static const String people = 'people';

  static const String id = 'id';
  static const String name = 'name';
  static const String dinners = 'dinners';
  static const String lunchboxes = 'lunchboxes';
  static const String away = 'away';
  static const String count = 'count';

  static const String start = 'start';
  static const String first = 'first';
  static const String second = 'second';
}

/// [epoch] is the document's [UsualWeeksFields.serverEpoch] as it was when the
/// copy that [usual] was made from was read, not as it is at the save.
Map<String, dynamic> usualWeeksToFirestore(
  UsualWeeks usual, {
  required int epoch,
}) {
  final pattern = usual.pattern;
  return {
    UsualWeeksFields.weeks: [
      for (final w in usual.weeks)
        {
          UsualWeeksFields.id: w.id,
          UsualWeeksFields.name: w.name,
          UsualWeeksFields.dinners: _days(w.dinnerDays),
          UsualWeeksFields.lunchboxes: _days(w.lunchboxDays),
          UsualWeeksFields.away: w.away.toList()..sort(),
          UsualWeeksFields.count: ?w.count,
        },
    ],
    UsualWeeksFields.people: {
      for (final w in usual.weeks) ...w.away,
    }.toList()..sort(),
    if (pattern != null)
      UsualWeeksFields.pattern: {
        UsualWeeksFields.start: _dateText(pattern.start),
        UsualWeeksFields.first: pattern.first,
        UsualWeeksFields.second: pattern.second,
      },
    UsualWeeksFields.picks: usual.picks,
    UsualWeeksFields.current: ?usual.current,
    UsualWeeksFields.leftovers: usual.leftoverDinners,
    UsualWeeksFields.epoch: epoch,
  };
}

String _dateText(DateTime date) => date.toIso8601String().substring(0, 10);

/// The weekdays' numbers in order, "13567": one text costs the rules one check
/// where a list of names costs one per name.
String _days(Set<DayOfWeek> days) => [
  for (final d in DayOfWeek.values)
    if (days.contains(d)) d.isoWeekday,
].join();

/// Null for anything that is not at least one readable week, so a damaged
/// field means "no usual weeks saved" and never stops a profile or a household
/// from loading. A part that points at a week that is not there is left out.
UsualWeeks? usualWeeksFromFirestore(Object? raw) {
  if (raw is! Map) return null;
  final rows = raw[UsualWeeksFields.weeks];
  if (rows is! List) return null;
  final weeks = <NamedUsualWeek>[];
  for (final row in rows) {
    final week = _week(row);
    if (week == null || weeks.any((w) => w.id == week.id)) continue;
    if (weeks.length < UsualWeeks.maxWeeks) weeks.add(week);
  }
  if (weeks.isEmpty) return null;
  final ids = {for (final w in weeks) w.id};
  final pattern = _pattern(raw[UsualWeeksFields.pattern], ids);
  final picks = raw[UsualWeeksFields.picks];
  final current = raw[UsualWeeksFields.current];
  final leftovers = raw[UsualWeeksFields.leftovers];
  return UsualWeeks(
    weeks: weeks,
    pattern: pattern,
    picks: {
      if (picks is Map)
        for (final e in picks.entries)
          if (e.key case final String key
              when IsoWeekUtils.weekStartOfKey(key) != null)
            if (e.value case final String pick
                when ids.contains(pick) ||
                    (pick == UsualWeeks.flip && pattern != null))
              key: pick,
    },
    current: pattern == null && current is String && ids.contains(current)
        ? current
        : null,
    leftoverDinners: leftovers is bool ? leftovers : true,
  );
}

NamedUsualWeek? _week(Object? row) {
  if (row is! Map) return null;
  final id = row[UsualWeeksFields.id];
  final name = row[UsualWeeksFields.name];
  final dinners = row[UsualWeeksFields.dinners];
  if (id is! String || id.isEmpty || id == UsualWeeks.flip) return null;
  if (name is! String || name.trim().isEmpty) return null;
  // Without it no day would get a middag, which nobody chose.
  if (dinners is! String) return null;
  final count = row[UsualWeeksFields.count];
  return NamedUsualWeek(
    id: id,
    name: name,
    dinnerDays: _daysFrom(dinners),
    lunchboxDays: _daysFrom(row[UsualWeeksFields.lunchboxes]),
    away: {
      if (row[UsualWeeksFields.away] case final List<Object?> away)
        ...away.whereType<String>(),
    },
    count: count is int && count > 0 ? count : null,
  );
}

Set<DayOfWeek> _daysFrom(Object? raw) => {
  if (raw is String)
    for (final d in DayOfWeek.values)
      if (raw.contains('${d.isoWeekday}')) d,
};

UsualWeekPattern? _pattern(Object? raw, Set<String> ids) {
  if (raw is! Map) return null;
  final start = raw[UsualWeeksFields.start];
  final first = raw[UsualWeeksFields.first];
  final second = raw[UsualWeeksFields.second];
  if (start is! String || first is! String || second is! String) return null;
  if (first == second || !ids.contains(first) || !ids.contains(second)) {
    return null;
  }
  final date = DateTime.tryParse(start);
  // `tryParse` reads 30 February as 2 March, which is another change day.
  if (date == null || _dateText(date) != start) return null;
  return UsualWeekPattern(start: date, first: first, second: second);
}

/// The document's [UsualWeeksFields.serverEpoch], 0 where the server has never
/// raised it.
int usualWeeksEpochOf(Map<String, dynamic> document) =>
    switch (document[UsualWeeksFields.serverEpoch]) {
      final int epoch => epoch,
      _ => 0,
    };

/// What a household or an account holds of usual weeks: [usual] is null when
/// none are saved, and [epoch] is what the next save has to name either way.
class SavedUsualWeeks {
  const SavedUsualWeeks({this.usual, this.epoch = 0});

  SavedUsualWeeks.of(Map<String, dynamic> document)
    : usual = usualWeeksFromFirestore(document[UsualWeeks.field]),
      epoch = usualWeeksEpochOf(document);

  static const SavedUsualWeeks none = SavedUsualWeeks();

  final UsualWeeks? usual;
  final int epoch;

  @override
  bool operator ==(Object other) =>
      other is SavedUsualWeeks && other.usual == usual && other.epoch == epoch;

  @override
  int get hashCode => Object.hash(usual, epoch);
}
