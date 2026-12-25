/// The substitution table read by food (BUT-2488).
library;

import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/services/cooking/substitution_table.dart';

/// One row of the table: any of [from] may be swapped for [to].
class SubstitutionRow {
  const SubstitutionRow({
    required this.from,
    required this.to,
    required this.name,
    required this.ratio,
    required this.fits,
    required this.cookedApart,
    required this.counted,
    this.note,
  });

  /// Registry ids of the foods this row speaks for.
  final List<String> from;

  /// Registry id of the substitute, and the name it is written with.
  final String to;
  final String name;

  /// Amount of the substitute for one part of the food.
  final double ratio;

  /// The allergen and diet keys the row was written for. Whether a substitute
  /// is safe is always read from the registry, and no view shows this as a
  /// promise.
  final Set<String> fits;

  /// The swap works for one portion, made in a pan of its own.
  final bool cookedApart;

  /// See [IngredientSubstitution.counted].
  final bool counted;

  /// How it behaves in cooking, for the person to read.
  final String? note;

  IngredientSubstitution get suggestion => IngredientSubstitution(
    name: name,
    ratio: ratio,
    context: note,
    counted: counted,
  );
}

abstract final class Substitutions {
  static final Map<String, List<SubstitutionRow>> _byFood = () {
    final byFood = <String, List<SubstitutionRow>>{};
    for (final row in kSubstitutionTable) {
      for (final id in row.from) {
        (byFood[id] ??= []).add(row);
      }
    }
    return byFood;
  }();

  static final Set<String> _names = {
    for (final row in kSubstitutionTable) row.name,
  };

  /// The rows for the food [ingredientId], best first as the table has them.
  static List<SubstitutionRow> forFood(String ingredientId) =>
      _byFood[ingredientId] ?? const [];

  /// Whether the table still has [name] as a substitute, so a swap the app
  /// made by itself lapses with the row that suggested it.
  static bool offers(String name) => _names.contains(name);
}
