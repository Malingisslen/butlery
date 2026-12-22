import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// Whether tagging reads the food that [heading] names from [rows] as well,
/// so that taking the heading out of the ingredient list removes no food
/// from any allergen verdict (BUT-2621).
///
/// Asked with the reading tagging itself uses ([IngredientLineParts]), never
/// with a text comparison: "50 g margarin, till räkorna" mentions räkor but
/// is read as margarine. A row that offers a choice does not count, since a
/// household may pick the other alternative.
///
/// The heading has to be read as the word it is. A compound cut to its first
/// part answers false: the register's "pepparsås" carries milk, and a row
/// with pepper does not.
///
/// [known] is the ingredient names tagging reads with; null means the static
/// list.
bool headingFoodIsInRows(
  String heading,
  Iterable<String> rows, {
  required Set<String>? known,
}) {
  final names = IngredientLineParts.read(heading, additionalKnown: known).names;
  if (names.length != 1) return false;

  final food = names.single.normalized;
  final written = heading.trim().toLowerCase();
  if (food != written &&
      food != SwedishPluralization.normalizeToSingular(written)) {
    return false;
  }
  return rows.any((row) {
    final read = IngredientLineParts.read(row, additionalKnown: known);
    return read.choice == null && read.names.any((n) => n.normalized == food);
  });
}
