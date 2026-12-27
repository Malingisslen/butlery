/// Who at a meal gets their own swap, and who eats the dish as it is written
/// (BUT-2488 del 5).
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

/// Someone who may get a swap on their own portion: a diner profile, a member
/// who shares, or on a person's own week that person.
class PortionEater {
  const PortionEater({
    required this.memberId,
    required this.allergens,
    required this.diets,
    this.name,
    this.isSelf = false,
  });

  final String memberId;
  final Set<String> allergens;
  final Set<String> diets;

  /// Null when the household has not been told whose need it is.
  final String? name;
  final bool isSelf;

  bool avoids(String? key) => allergens.contains(key) || diets.contains(key);
}

/// The people at one meal, for offering a swap on one portion.
typedef PortionMeal = ({List<PortionEater> eaters, int people, int cooked});

/// What the household has chosen and who is in it, as last read. In memory
/// only: nothing here is ever stored or logged.
class PortionHousehold {
  const PortionHousehold({
    required this.on,
    this.eaters = const [],
    this.people = const {},
    this.readAt,
  });

  /// The household keeps to dishes everyone can eat, so a swap on one person's
  /// portion is not cooked.
  static const off = PortionHousehold(on: false);

  final bool on;

  /// When [eaters] were read; null when they were not.
  final DateTime? readAt;

  /// Whether anyone who may get a swap avoids [need].
  bool explains(String need) => eaters.any((e) => e.avoids(need));
  final List<PortionEater> eaters;

  /// Everyone the household's menu is filtered for, each with what they avoid;
  /// for someone who could not be read that is the common allergens too.
  final Map<String, UserAllergenPreferences> people;

  /// What everyone but [ids] avoids.
  UserAllergenPreferences avoidedWithout(Set<String> ids) => _union([
    for (final MapEntry(:key, :value) in people.entries)
      if (!ids.contains(key)) value,
  ]);

  /// What [eater] avoids: what the household was told and, for someone whose
  /// own list was read, that too.
  UserAllergenPreferences avoidedBy(PortionEater eater) {
    final read = people[eater.memberId];
    return UserAllergenPreferences(
      trackedAllergens: {...eater.allergens, ...?read?.trackedAllergens},
      trackedDietary: {
        ...eater.diets,
        ...?read?.trackedDietary,
      }.difference(DietaryConfig.hiddenFromUsers),
      includeUnknownInMenu: false,
    );
  }

  static UserAllergenPreferences _union(List<UserAllergenPreferences> all) =>
      UserAllergenPreferences(
        trackedAllergens: {for (final p in all) ...p.trackedAllergens},
        trackedDietary: {for (final p in all) ...p.trackedDietary},
        includeUnknownInMenu: all.every((p) => p.includeUnknownInMenu),
      );

  /// Who eats [entry]'s meal in [plan] and how many portions are cooked; null
  /// when no portion can be cooked apart from the others.
  PortionMeal? mealAt(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) {
    final written = recipe.portions ?? 0;
    if (!on || written < 1) return null;
    final present = plan.presentMemberIdsFor(entry.day, entry.meal);
    final everyone = present == null || present.isEmpty;
    return (
      eaters: [
        for (final e in eaters)
          if (everyone || present.contains(e.memberId)) e,
      ],
      people: everyone ? people.length : present.length,
      cooked: _cookedAt(plan, entry, written),
    );
  }

  static int _cookedAt(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    int written,
  ) =>
      // Övrigt is cooked as written until someone says how many eat.
      entry.meal.isMulti && plan.eaterCountFor(entry.day, entry.meal) == null
      ? written
      : plan.servingsFor(entry.day, entry.meal, fallback: written);

  /// How [entry]'s dish is cooked at its meal in [plan]. [total] is how many
  /// portions are cooked, when the caller knows better than the plan (boxes
  /// cooked with the middag).
  DishPortions portionsAt(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe, {
    int? total,
  }) {
    final rows = SwappedRows.portionsIn(recipe, entry.variants);
    final rest = SwappedRows.restOf(entry.variants);
    final written = recipe.portions ?? 0;
    if (!on || rows.isEmpty || written <= 0) return DishPortions(rest: rest);

    final present = plan.presentMemberIdsFor(entry.day, entry.meal);
    final everyone = present == null || present.isEmpty;
    final byRows = <String, (List<int>, List<PortionEater>)>{};
    for (final eater in eaters) {
      if (!everyone && !present.contains(eater.memberId)) continue;
      final own = [
        for (final (i, v) in rows.indexed)
          if (eater.avoids(v.reasonKey)) i,
      ];
      if (own.isEmpty) continue;
      (byRows[own.join(',')] ??= (own, <PortionEater>[])).$2.add(eater);
    }
    if (byRows.isEmpty) return DishPortions(rest: rest);

    final cooked = total ?? _cookedAt(plan, entry, written);
    final eating = byRows.values.fold(0, (sum, g) => sum + g.$2.length);
    final ids = {
      for (final g in byRows.values)
        for (final e in g.$2) e.memberId,
    };
    final others = everyone
        ? people.keys.any((id) => !ids.contains(id))
        : present.any((id) => !ids.contains(id));
    final onlyGroup = byRows.length == 1 && !others;
    // Fewer portions than people: whose food is whose cannot be said.
    if (!onlyGroup && (cooked < eating || (others && cooked == eating))) {
      return DishPortions(rest: rest);
    }
    // By the rows they have, never by who they are: the same person is then
    // not "en annan" in one dish after the other.
    final groups = byRows.values.toList()..sort((a, b) => _byRow(a.$1, b.$1));
    var nameless = 0;
    int nthOf(List<PortionEater> who) =>
        who.every((e) => !e.isSelf && e.name == null) ? ++nameless : 1;
    return DishPortions(
      rest: rest,
      groups: [
        for (final (i, (at, who)) in groups.indexed)
          PortionGroup(
            rows: [for (final r in at) rows[r]],
            eaters: who,
            variants: SwappedRows.withPortion(entry.variants, [
              for (final r in at) rows[r],
            ]),
            share: (
              group: i,
              self: who.any((e) => e.isSelf),
              names: [
                for (final e in who)
                  if (!e.isSelf) ?e.name,
              ],
              unnamed: who.where((e) => !e.isSelf && e.name == null).length,
              nth: nthOf(who),
              portions: onlyGroup ? cooked : who.length,
              total: cooked,
            ),
          ),
      ],
    );
  }

  static int _byRow(List<int> a, List<int> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return a.length.compareTo(b.length);
  }
}

/// A dish as it is cooked at one meal. With no [groups] everybody eats it with
/// [rest]'s swaps.
class DishPortions {
  const DishPortions({required this.rest, this.groups = const []});

  /// The dish's variants without anything on one person's portion.
  final List<EntryVariant> rest;
  final List<PortionGroup> groups;

  Set<String> get eaterIds => {
    for (final g in groups)
      for (final e in g.eaters) e.memberId,
  };

  /// For a view or the shopping list: [rest], and each swap that is made on a
  /// portion with who it is for.
  List<EntryVariant> get shown => groups.isEmpty
      ? rest
      : [
          ...rest,
          for (final g in groups)
            for (final row in g.rows) row.sharedBy(g.share),
        ];
}

/// Those who eat the dish with the same swaps on their portion.
class PortionGroup {
  const PortionGroup({
    required this.rows,
    required this.eaters,
    required this.variants,
    required this.share,
  });

  final List<EntryVariant> rows;
  final List<PortionEater> eaters;

  /// The dish as they eat it, every swap written as one on a whole dish.
  final List<EntryVariant> variants;
  final PortionShare share;
}
