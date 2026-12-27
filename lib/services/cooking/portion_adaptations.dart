part of 'dish_adaptations.dart';

/// Those a swap can be made for alone, and which of their needs each row is
/// swapped for.
typedef PortionOffer = ({List<PortionEater> who, Map<int, Set<String>> needs});

/// Swaps on one person's portion (BUT-2488 del 5).
extension PortionAdaptations on DishAdaptations {
  /// The swaps the app may make by itself on the portions of those in
  /// [household] who cannot eat [recipe] as written, or null when it cannot be
  /// sure. Everyone else must be able to eat the written dish, each food must
  /// be one that is cooked apart both in the table and in this recipe, and each
  /// of those portions must read free of all that person avoids. What was not
  /// told to the household stops the swap and never steers it.
  /// [dishWide] is what no portion may hold: the week's wish.
  Future<SuggestedSwap?> automaticPortions(
    Recipe recipe, {
    required PortionHousehold household,
    Set<String> dishWide = const {},
    List<PantryItem> pantry = const [],
  }) async {
    if (!household.on || (recipe.portions ?? 0) < 1) return null;
    final avoided = {
      for (final e in household.eaters)
        e: DishAdaptations._keysOf(household.avoidedBy(e)),
    };
    final held = await _held(recipe, const [], {
      ...dishWide,
      ...DishAdaptations._keysOf(household.avoidedWithout(const {})),
      for (final keys in avoided.values) ...keys,
    });
    if (held.isEmpty || held.any(dishWide.contains)) return null;
    final hindered = {
      for (final MapEntry(:key, :value) in avoided.entries)
        if (value.any(held.contains)) key: value.intersection(held),
    };
    if (hindered.isEmpty ||
        hindered.entries.any((e) => !e.value.every(e.key.avoids))) {
      return null;
    }
    final rest = DishAdaptations._keysOf(
      household.avoidedWithout({for (final e in hindered.keys) e.memberId}),
    );
    if (held.any(rest.contains)) return null;

    final swaps = <int, String>{};
    final needs = <int, Set<String>>{};
    for (final row in await _rowsOf(recipe, const [])) {
      final here = {
        for (final key in held)
          if (await _holds(row.now, {key})) key,
      };
      if (here.isEmpty) continue;
      final who = [
        for (final e in hindered.keys)
          if (here.any(e.avoids)) e,
      ];
      if (!row.whole ||
          swaps.length == DishAdaptations.maxAutomaticSwaps ||
          !DivisibleDish.canServeApart(recipe, row.index)) {
        return null;
      }
      final options = await _options(
        recipe,
        row,
        here,
        UserAllergenPreferences(
          trackedAllergens: {
            for (final e in who) ...e.allergens,
            ...dishWide.where(DishAdaptations._isAllergen),
          },
          trackedDietary: {
            for (final e in who) ...e.diets,
            ...dishWide.where((k) => !DishAdaptations._isAllergen(k)),
          },
        ),
        pantry,
        fromTableOnly: true,
        apartOnly: true,
      );
      if (options.isEmpty) return null;
      swaps[row.index] = options.first.row;
      needs[row.index] = DishPortionRules.needsCovering(who, here);
    }
    if (swaps.isEmpty) return null;
    final variants = EntryChoiceWriter.variantsWith(
      const [],
      recipe,
      swaps,
      auto: true,
      portionFor: needs,
    );
    if (variants == null) return null;
    for (final e in household.eaters) {
      await SwappedDish.whenRead(
        recipe,
        DishPortionRules._portionOf(e, recipe, variants),
      );
    }
    final fits =
        DishAdaptations._free(recipe, const [], {...rest, ...dishWide}) &&
        hindered.keys.every(
          (e) => DishAdaptations._free(
            recipe,
            DishPortionRules._portionOf(e, recipe, variants),
            {
              ...avoided[e]!,
              ...dishWide,
            },
          ),
        );
    return fits
        ? SuggestedSwap(variants: variants, freeOf: dishWide, onPortion: true)
        : null;
  }

  /// Whom the swaps on [rows] of [recipe] can be made for alone, when they are
  /// made for [keys]; null when a food there cannot be cooked apart, or when
  /// they are everyone who eats at [meal]. That each new food can be too is
  /// [SwapOption.apart].
  Future<PortionOffer?> portionOffer(
    Recipe recipe, {
    required Set<String> keys,
    required Iterable<int> rows,
    required PortionMeal meal,
  }) async {
    final who = [
      for (final e in meal.eaters)
        if (keys.any(e.avoids)) e,
    ];
    if (who.isEmpty || who.length >= meal.people || who.length >= meal.cooked) {
      return null;
    }
    final needs = <int, Set<String>>{};
    for (final row in await _rowsOf(recipe, const [])) {
      if (!rows.contains(row.index)) continue;
      if (!row.whole || !DivisibleDish.canServeApart(recipe, row.index)) {
        return null;
      }
      final held = {
        for (final key in keys)
          if (await _holds(row.now, {key})) key,
      };
      final covering = DishPortionRules.needsCovering(who, held);
      if (covering.isEmpty) return null;
      needs[row.index] = covering;
    }
    return needs.length == rows.length ? (who: who, needs: needs) : null;
  }
}

abstract final class DishPortionRules {
  /// The fewest needs in [held] such that everyone in [who] has one of them.
  static Set<String> needsCovering(
    Iterable<PortionEater> who,
    Set<String> held,
  ) {
    var left = [
      for (final e in who)
        if (held.any(e.avoids)) e,
    ];
    final keys = held.toList()
      ..sort((a, b) {
        final byKind =
            (DishAdaptations._isAllergen(a) ? 0 : 1) -
            (DishAdaptations._isAllergen(b) ? 0 : 1);
        return byKind != 0 ? byKind : a.compareTo(b);
      });
    final needs = <String>{};
    while (left.isNotEmpty) {
      int served(String key) => left.where((e) => e.avoids(key)).length;
      final best = keys.reduce((a, b) => served(b) > served(a) ? b : a);
      needs.add(best);
      left = [
        for (final e in left)
          if (!e.avoids(best)) e,
      ];
    }
    return needs;
  }

  static List<EntryVariant> _portionOf(
    PortionEater eater,
    Recipe recipe,
    List<EntryVariant> variants,
  ) => SwappedRows.withPortion(variants, [
    for (final v in SwappedRows.portionsIn(recipe, variants))
      if (eater.avoids(v.reasonKey)) v,
  ]);

  /// Whether [entry]'s dish, taken with swaps on portions, is surely free for
  /// everyone at its meal in [plan], and of [dishWide].
  static bool portionsFit(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
    PortionHousehold household,
    Set<String> dishWide,
  ) {
    final cooked = household.portionsAt(plan, entry, recipe);
    return cooked.groups.isNotEmpty &&
        DishAdaptations._free(recipe, cooked.rest, {
          ...DishAdaptations._keysOf(household.avoidedWithout(cooked.eaterIds)),
          ...dishWide,
        }) &&
        cooked.groups.every(
          (g) => g.eaters.every(
            (e) => DishAdaptations._free(recipe, g.variants, {
              ...DishAdaptations._keysOf(household.avoidedBy(e)),
              ...dishWide,
            }),
          ),
        );
  }
}
