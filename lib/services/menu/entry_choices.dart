/// BUT-2483: which of a dish's stored choices still describe its recipe, and
/// which alternative the shopping list writes for a recipe's choice lines.
///
/// Pure functions, no IO. Safety is never read from here: the allergen
/// verdict is always worked out from the recipe ([AllergenVerdict]).
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';

abstract final class EntryChoices {
  /// [recipe]'s choice line at [index], or null when the recipe offers no
  /// choice there or the line's text has changed since it was tagged.
  static ChoosableLine? lineAt(Recipe recipe, int index) {
    final rows = recipe.core.ingredients;
    if (index < 0 || index >= rows.length) return null;
    for (final line
        in recipe.tagResult?.lineChoices?.lines ?? const <ChoosableLine>[]) {
      if (line.index != index) continue;
      return LineChoices.hashOf(rows[index]) == line.hash ? line : null;
    }
    return null;
  }

  /// The variants that still hold for [recipe]: a choice on a line [lineAt]
  /// finds, made on that same text, naming one of the line's alternatives.
  /// The first one on a line wins. Anything else is ignored, so the dish
  /// reads as if nothing were chosen.
  static List<EntryVariant> current(
    Recipe recipe,
    List<EntryVariant> variants,
  ) {
    final lines = <int>{};
    return [
      for (final variant in variants)
        if (_holds(recipe, variant) && lines.add(variant.ingredientIndex))
          variant,
    ];
  }

  static bool _holds(Recipe recipe, EntryVariant variant) {
    if (variant.kind != EntryVariantKind.choice) return false;
    final line = lineAt(recipe, variant.ingredientIndex);
    return line != null &&
        line.hash == variant.lineHash &&
        line.alternatives.any((a) => a.name == variant.chosen);
  }

  /// The alternative to cook with on each line of [recipe] the week chose one
  /// for, by line index, whoever reads it: a choice may be made for a guest
  /// nobody here shares an allergy with (BUT-2712). A choice of the very
  /// alternative that holds what it was made for is not one to point at.
  static Map<int, String> picksToCook(
    Recipe recipe,
    List<EntryVariant> variants,
  ) => {
    for (final v in current(recipe, variants))
      if (lineAt(
            recipe,
            v.ingredientIndex,
          )?.alternatives.where((a) => a.name == v.chosen).firstOrNull
          case final pick?
          when !pick.allergens.contains(v.reasonKey) &&
              !pick.diets.contains(v.reasonKey))
        v.ingredientIndex: pick.name,
  };

  /// The name the shopping list writes for each of [recipe]'s current choice
  /// lines, by line index: the alternative [variants] chose, else the first
  /// one the line offers. A line the recipe does not offer as a choice is
  /// not in the map and is written as it stands.
  static Map<int, String> shoppingNames(
    Recipe recipe, [
    List<EntryVariant> variants = const [],
  ]) {
    final lines = recipe.tagResult?.lineChoices?.lines;
    if (lines == null) return const {};
    final chosen = {
      for (final v in current(recipe, variants)) v.ingredientIndex: v.chosen,
    };
    return {
      for (final line in lines)
        if (lineAt(recipe, line.index) != null)
          line.index: chosen[line.index] ?? line.alternatives.first.name,
    };
  }
}
