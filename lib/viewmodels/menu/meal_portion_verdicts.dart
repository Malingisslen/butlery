part of 'meal_allergen_scope.dart';

enum _Judged { safe, unchecked, unsafe }

/// A dish with a swap on one person's portion, judged portion by portion
/// (BUT-2488 del 5).
extension _PortionVerdicts on MealAllergenScope {
  /// Null when it is not known who eats what, or the dish has no swap on one
  /// person's portion.
  DishPortions? _portionsOf(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) => entry.variants.any((v) => v.isPortionSwap)
      ? portions?.portionsAt(plan, entry, recipe)
      : null;

  /// The worst of what the dish is to those who eat it as the others do and
  /// to each person with a portion of their own. Such a portion must be known
  /// to be free of all that person avoids, diets too, whatever unknown dishes
  /// the household lets through.
  _Judged _judgePortions(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe written,
    DishPortions cooked, {
    Set<String> wish = const {},
    bool marking = false,
  }) {
    var worst = _Judged.safe;
    void add(_Judged one) {
      if (one.index > worst.index) worst = one;
    }

    // What the household avoids and nobody in [portions] does was told after
    // they were read, and any of them may be the one.
    final everyone = portions!.avoidedWithout(const {});
    final late = (
      allergens: household.trackedAllergens.difference(
        everyone.trackedAllergens,
      ),
      diets: household.trackedDietary.difference(everyone.trackedDietary),
    );
    // Otherwise never more than an ordinary dish is held to: [marking] as
    // [householdVerdicts] marks one, and else as the household lets through.
    final told = portions!.avoidedWithout({
      if (isScoped) ...plan.allergenAwayIdsFor(entry.day, entry.meal),
      ...cooked.eaterIds,
    });
    final others = UserAllergenPreferences(
      trackedAllergens: {
        ...told.trackedAllergens.intersection(household.trackedAllergens),
        ...late.allergens,
      },
      trackedDietary: {
        ...told.trackedDietary.intersection(household.trackedDietary),
        ...late.diets,
      },
      includeUnknownInMenu:
          !marking &&
          (told.includeUnknownInMenu || household.includeUnknownInMenu),
    );
    final CookedDish(:recipe, :settled) = SwappedDish.asCooked(
      written,
      cooked.rest,
    );
    final forRest = MealAllergenScope(household: others);
    final asRest = entry.copyWith(variants: cooked.rest);
    if ((settled || others.trackedAllergens.isEmpty) &&
        MealAllergenScope._entrySafe(forRest, recipe, asRest, wish: wish)) {
      add(_Judged.safe);
    } else {
      add(
        MealAllergenScope._entrySafe(forRest._unknownPasses, recipe, asRest)
            ? _Judged.unchecked
            : _Judged.unsafe,
      );
    }

    for (final group in cooked.groups) {
      final portion = SwappedDish.asCooked(written, group.variants);
      for (final eater in group.eaters) {
        final avoided = portions!.avoidedBy(eater);
        final verdict = AllergenVerdict.forEntry(
          portion.recipe,
          group.variants,
          allergens: {
            ...avoided.trackedAllergens,
            ...late.allergens,
            ...wish,
          },
          diets: {...avoided.trackedDietary, ...late.diets},
        );
        final verdicts = {
          for (final v in [
            ...verdict.allergens.values,
            ...verdict.diets.values,
          ])
            v.verdict,
        };
        add(
          verdicts.contains(ChoiceVerdict.contains)
              ? _Judged.unsafe
              : portion.settled && !verdicts.contains(ChoiceVerdict.unknown)
              ? _Judged.safe
              : _Judged.unchecked,
        );
      }
    }
    return worst;
  }
}
