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

/// Whether [heading], which the page itself draws over [rows], says nothing
/// but what those rows are: "Lax och potatis" over laxfilé and
/// delikatesspotatis, "Dillsås" over crème fraîche, majonnäs and dill.
///
/// "Räksås" over rows without shrimp gets a no: tagging reads the rows.
///
/// Tagging can read more into a sauce than its rows hold ("Pepparsås", milk),
/// so over one or two rows it stays.
bool headingNamesOnlyItsRows(
  String heading,
  Iterable<String> rows, {
  required Set<String>? known,
}) {
  final group = [
    for (final row in rows)
      IngredientLineParts.read(row, additionalKnown: known),
  ];
  final inRows = {
    for (final row in group)
      if (row.choice == null)
        for (final name in row.names) ...name.normalized.split(_notALetter),
  };
  bool stands(String food) => inRows.any(
    (word) =>
        word == food ||
        word.startsWith(food) && _cut.hasMatch(word.substring(food.length)) ||
        // "Kokosmjölk" is no milk, but every potato is one.
        food == 'potatis' && word.endsWith(food),
  );
  bool isMadeOfRows(String word) {
    final of = _madePart.firstMatch(word)?.group(1);
    return of != null && group.length > 2 && (of.isEmpty || stands(of));
  }

  final words = heading
      .toLowerCase()
      .split(_notALetter)
      .where((w) => w.isNotEmpty && w != 'och' && w != 'med')
      .toList();
  return words.isNotEmpty &&
      words.indexed.every((entry) {
        final (i, word) = entry;
        final next = words.elementAtOrNull(i + 1);
        return isMadeOfRows(word) ||
            stands(word) ||
            next != null && _manner.hasMatch(word) && isMadeOfRows(next);
      });
}

final _notALetter = RegExp(r'[^\p{L}]+', unicode: true);
final _cut = RegExp(r'^(?:s?filéer|s?filé|sida|färs|bitar|klyftor|ar|er)$');

/// What rows are put together into, and what it is made of before that.
final _madePart = RegExp(
  r'^(.*?)(?:såsen|sås|salladen|sallad|dressingen|dressing|röran|röra)$',
);

/// How a part tastes or feels, which names no food.
final _manner = RegExp(r'^(?:syrlig|krämig|frisk|kall|varm|het|enkel|snabb)$');
