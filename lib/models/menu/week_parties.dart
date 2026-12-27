/// The parties of a week (BUT-2546): which evenings are one, and what the food
/// there must be. Never a name, a number of guests with a need, or free text.
library;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// The most dishes a party holds beside its main dish.
const int kMaxPartyExtras = 6;

/// A party dish beside the main dish. It is stored as an övrigt row, so that
/// everything reading one middag per day still does, and is eaten at the
/// middag ([WeeklyMenuPlanEntry.meal]).
enum PartyCourse {
  starter,
  side,
  dessert;

  static PartyCourse? fromName(Object? name) =>
      values.where((c) => c.name == name).firstOrNull;
}

/// What the food at a party may have to be: the app's own allergen and diet
/// keys. Pregnancy, halal and kosher are left out on purpose, since they say
/// something about a person rather than about the food.
abstract final class PartyNeeds {
  static const Set<String> allergens = {
    'gluten',
    'mjölk',
    'ägg',
    'fisk',
    'kräftdjur',
    'blötdjur',
    'trädnötter',
    'jordnötter',
    'soja',
    'sesam',
    'selleri',
    'senap',
    'lupin',
    'sulfiter',
    'laktos',
    'skaldjur',
    'nötter',
  };
  static const Set<String> diets = {'vegetarisk', 'vegansk'};

  /// `weekPartiesOk` in `firestore.rules` accepts exactly these.
  static const Set<String> keys = {...allergens, ...diets};
}

/// Party days, each with what its food must be.
typedef WeekParties = Map<DayOfWeek, Set<String>>;

const _daysField = 'parties';
const _needsField = 'partyNeeds';

/// Two fields: the days, kept for good so a save that lacks them can be
/// refused, and the needs, absent when there are none so the server's sweep
/// reads only weeks that still hold some.
Map<String, dynamic> weekPartiesToFirestore(WeekParties? parties) {
  if (parties == null) return const {};
  final needs = StringBuffer();
  for (final day in DayOfWeek.values) {
    final stored = parties[day];
    if (stored == null || stored.isEmpty) continue;
    needs.write('${day.name}:${_ordered(stored).join(',')};');
  }
  return {
    _daysField: [
      for (final day in DayOfWeek.values)
        if (parties.containsKey(day)) '${day.name};',
    ].join(),
    if (needs.isNotEmpty) _needsField: needs.toString(),
  };
}

Iterable<String> _ordered(Set<String> needs) => [
  ...PartyNeeds.keys.where(needs.contains),
  ...needs.where((k) => !PartyNeeds.keys.contains(k)),
];

/// Null for a week that never had a party. A day that has needs is a party day
/// even when the days do not name it, and a key this app does not know is kept
/// and written back, so a need never disappears without anyone removing it.
WeekParties? weekPartiesFromFirestore(Map<String, dynamic> data) {
  if (!data.containsKey(_daysField) && !data.containsKey(_needsField)) {
    return null;
  }
  final parties = <DayOfWeek, Set<String>>{};
  for (final name in _parts(data[_daysField], ';')) {
    if (_dayNamed(name) case final day?) parties[day] = const {};
  }
  for (final row in _parts(data[_needsField], ';')) {
    final colon = row.indexOf(':');
    if (colon < 0) continue;
    final day = _dayNamed(row.substring(0, colon));
    if (day == null) continue;
    parties[day] = Set.unmodifiable(_parts(row.substring(colon + 1), ','));
  }
  return Map.unmodifiable(parties);
}

Iterable<String> _parts(Object? raw, String separator) => raw is String
    ? raw.split(separator).map((s) => s.trim()).where((s) => s.isNotEmpty)
    : const [];

DayOfWeek? _dayNamed(String name) =>
    DayOfWeek.values.where((d) => d.name == name).firstOrNull;

/// [entries] where only an övrigt row on a party day keeps its course: any
/// other one is an ordinary dish.
List<WeeklyMenuPlanEntry> withoutStrayCourses(
  List<WeeklyMenuPlanEntry> entries,
  WeekParties? parties,
) {
  bool strays(WeeklyMenuPlanEntry e) =>
      e.course != null &&
      (e.slot != MealSlot.ovrigt || !(parties?.containsKey(e.day) ?? false));
  if (!entries.any(strays)) return entries;
  return [for (final e in entries) strays(e) ? e.withCourse(null) : e];
}

extension WeeklyMenuPlanParties on WeeklyMenuPlan {
  bool isPartyOn(DayOfWeek day) => parties?.containsKey(day) ?? false;

  /// What the food on [day] must be, passed days included.
  Set<String> storedNeedsOn(DayOfWeek day) => parties?[day] ?? const {};

  /// What the food on [day] must be: nothing once that day is over.
  Set<String> needsOn(DayOfWeek day) =>
      isOver(day) ? const {} : storedNeedsOn(day);

  /// Whether [day] has passed; today has not.
  bool isOver(DayOfWeek day) => _isBefore(day, clock.now());

  /// The dishes of the party on [day] beside its main dish, in the order they
  /// are served.
  List<WeeklyMenuPlanEntry> partyExtrasOn(DayOfWeek day) => [
    for (final course in PartyCourse.values)
      for (final e in entries)
        if (e.day == day && e.course == course) e,
  ];

  /// The dishes to ask about because of the guests in this week, [before]
  /// being the same week earlier: those that became one of a party's dishes,
  /// and those that came to a party's day at another meal, where the guests'
  /// needs were not theirs already. A dish that stays where it was when a
  /// party comes to its day is marked by the week and not asked about.
  List<WeeklyMenuPlanEntry> newGuestDishesSince(WeeklyMenuPlan before) {
    bool atParty(WeeklyMenuPlanEntry e) =>
        e.slot == MealSlot.middag || e.course != null;
    final was = {for (final e in before.entries) e.id: e};
    bool isNew(WeeklyMenuPlanEntry e) {
      final old = was[e.id];
      final had = old == null || (atParty(e) && !atParty(old))
          ? const <String>{}
          // A party moved on from a day that is over brings its own dishes.
          : before.storedNeedsOn(old.day);
      if (had.containsAll(needsOn(e.day))) return false;
      return atParty(e) || old?.day != e.day;
    }

    return [...entries.where(isNew)];
  }

  /// The boxes to ask about because of the guests in this week, [before] being
  /// the same week earlier: those that came to a day with needs, or whose dish
  /// is another, where the needs were not theirs already. A box that stays as
  /// it was when a party comes to its day is marked by the week and not asked
  /// about.
  List<BoxSlot> newGuestBoxesSince(WeeklyMenuPlan before) {
    final left = {...before.lunchboxes};
    bool sameDish(BoxSlot was, Lunchbox now) {
      final old = left[was]!;
      final id = now.recipeIdIn(this);
      return id == old.recipeIdIn(before) &&
          (id != null || now.recipeTitle == old.recipeTitle) &&
          const ListEquality<EntryVariant>().equals(
            now.variantsIn(this),
            old.variantsIn(before),
          );
    }

    bool isNew(BoxSlot at, Lunchbox box) {
      final same = [
        for (final was in left.keys)
          if (sameDish(was, box)) was,
      ];
      final old =
          same.firstWhereOrNull((was) => was == at) ??
          same.firstWhereOrNull((was) => was.day == at.day) ??
          same.firstOrNull;
      if (old == null) return true;
      left.remove(old);
      return old.day != at.day &&
          !before.storedNeedsOn(old.day).containsAll(needsOn(at.day));
    }

    // The boxes that stand still take their own first, so that none of them is
    // read as where a box that moved came from.
    final stood = <BoxSlot>[];
    final others = <BoxSlot>[];
    for (final MapEntry(key: at, value: box) in lunchboxes.entries) {
      (left.containsKey(at) && sameDish(at, box) ? stood : others).add(at);
    }
    return [
      for (final at in [...stood, ...others])
        if (isNew(at, lunchboxes[at]!) && needsOn(at.day).isNotEmpty) at,
    ];
  }

  /// The parties of the days [keep] accepts; null stays null.
  WeekParties? partiesWhere(bool Function(DayOfWeek day) keep) {
    final stored = parties;
    if (stored == null) return null;
    return {
      for (final MapEntry(key: day, value: needs) in stored.entries)
        if (keep(day)) day: needs,
    };
  }

  /// This week with [day] an ordinary evening again: the dishes beside the
  /// main one go. The main dish and how many eat stay.
  WeeklyMenuPlan withoutParty(DayOfWeek day) => !isPartyOn(day)
      ? this
      : copyWith(
          entries: [
            for (final e in entries)
              if (e.day != day || e.course == null) e,
          ],
          parties: partiesWhere((d) => d != day),
        );

  /// This week, whose middagar of [a] and [b] have traded places: a party goes
  /// with its main dish, whole, and so does how many eat it. A party without a
  /// main dish has none to follow and stays with its guests' needs, unless the
  /// other evening's party comes to its day; the two then trade.
  WeeklyMenuPlan withPartiesTraded(DayOfWeek a, DayOfWeek b) {
    bool follows(DayOfWeek from, DayOfWeek to) =>
        isPartyOn(from) && entryAt(to, MealSlot.middag) != null;
    if (a == b || (!follows(a, b) && !follows(b, a))) return this;
    return withPartiesSwapped(a, b);
  }

  /// Whether [entry], moved to [day]'s [slot], becomes the main dish of a
  /// party that stands there, so that its guests are the ones to eat it. Not
  /// between two middagar where the party goes with its own dish.
  bool makesPartyMain(
    WeeklyMenuPlanEntry entry,
    DayOfWeek day,
    MealSlot slot,
  ) =>
      slot == MealSlot.middag &&
      isPartyOn(day) &&
      (entry.slot != MealSlot.middag ||
          (entry.day != day &&
              !isPartyOn(entry.day) &&
              entryAt(day, MealSlot.middag) == null));

  /// Whether [entry], moved to [day]'s [slot], would take a party whose guests
  /// need something to a day that is over, where [needsOn] says nothing and
  /// the next save drops it.
  bool moveEndsNeeds(
    WeeklyMenuPlanEntry entry,
    DayOfWeek day,
    MealSlot slot,
  ) =>
      entry.slot == MealSlot.middag &&
      slot == MealSlot.middag &&
      !makesPartyMain(entry, day, slot) &&
      tradeEndsNeeds(entry.day, day);

  /// [moveEndsNeeds] for the parties of [a] and [b] trading days.
  bool tradeEndsNeeds(DayOfWeek a, DayOfWeek b) {
    bool ends(DayOfWeek from, DayOfWeek to) =>
        needsOn(from).isNotEmpty && _isBefore(to, clock.now());
    return ends(a, b) || ends(b, a);
  }

  /// The parties of [a] and [b] on each other's day, with their other dishes
  /// and how many eat. Who is home that evening belongs to the evening and
  /// stays. Nothing without a party.
  WeeklyMenuPlan withPartiesSwapped(DayOfWeek a, DayOfWeek b) {
    if (a == b || (!isPartyOn(a) && !isPartyOn(b))) return this;
    DayOfWeek other(DayOfWeek day) => switch (day) {
      _ when day == a => b,
      _ when day == b => a,
      _ => day,
    };
    final countA = eaterCountFor(a, MealSlot.middag);
    final countB = eaterCountFor(b, MealSlot.middag);
    return copyWith(
      entries: [
        for (final e in entries)
          e.course == null ? e : e.copyWith(day: other(e.day)),
      ],
      parties: {
        for (final MapEntry(key: day, value: needs) in parties!.entries)
          other(day): needs,
      },
      eaterCounts: withSlotCount(
        withSlotCount(eaterCounts, a, MealSlot.middag, countB),
        b,
        MealSlot.middag,
        countA,
      ),
    );
  }

  /// [parties] as the next save stores them. Needs go two days after their
  /// day and not at midnight, so that a phone with the wrong date does not
  /// take tonight's needs from the whole household. A need a dish of that day
  /// was chosen for stays: the server takes the two together the next Monday
  /// (`purge-passed-party-needs.ts`), and finds the dish's reason by the need.
  WeekParties? get storableParties {
    final stored = parties;
    if (stored == null) return null;
    final limit = clock.now().subtract(const Duration(days: 1));
    final kept = {
      for (final MapEntry(key: day, value: needs) in stored.entries)
        day: _isBefore(day, limit)
            ? needs.intersection(_reasonsOn(day))
            : needs,
    };
    return kept.entries.every((e) => e.value.length == stored[e.key]!.length)
        ? stored
        : kept;
  }

  Set<String> _reasonsOn(DayOfWeek day) => {
    for (final e in entries)
      if (e.day == day)
        for (final v in e.variants) ?v.reasonKey,
  };

  bool _isBefore(DayOfWeek day, DateTime now) {
    final monday = weekStartDate;
    final date = DateTime.utc(
      monday.year,
      monday.month,
      monday.day + day.index,
    );
    return date.isBefore(DateTime.utc(now.year, now.month, now.day));
  }
}
