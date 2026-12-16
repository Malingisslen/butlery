import 'package:butlery/services/nutrition/nutrition_table.dart';

/// The nearest known relative of a name the table does not know, for
/// nutrition only: "gösfilé" is counted as gös, "hjortfärs" as hjort. The
/// caller marks such a line as estimated; it never reaches the allergens.
///
/// Only one compound word is split, and both parts must be known: a last
/// part naming a cut takes the first part's food, any other last part counts
/// only when both parts sit in the same dictionary group, so "jordnötssmör"
/// never becomes butter and "matjesfiléer" never becomes chicken.
abstract final class NutritionRelative {
  /// Last parts that name a cut or form of the food before them, so the food
  /// is the first part: "gösfilé", "laxbitar", "fläskkotletter".
  static const _cuts = {
    'file',
    'fileer',
    'filer',
    'fars',
    'färs',
    'bit',
    'bitar',
    'kotlett',
    'kotletter',
    'stek',
    'skivor',
    'strimlor',
    'kuber',
    'tärningar',
  };

  static const _minPart = 3;

  /// The key and match of the relative for the first of [candidates] (most
  /// specific first, already normalised) that has one; null when none does.
  static ({String key, IngredientMatch match})? find(
    NutritionTable table,
    List<String> candidates,
  ) {
    for (final candidate in candidates) {
      final words = candidate.split(' ');
      final found = _split(table, words.last);
      if (found != null) return found;
    }
    return null;
  }

  static ({String key, IngredientMatch match})? _split(
    NutritionTable table,
    String word,
  ) {
    // The longest known last part first: "kycklinglårfilé" tries
    // "lårfilé" before "filé".
    for (var i = _minPart; i <= word.length - _minPart; i++) {
      final first = word.substring(0, i);
      final last = word.substring(i);
      final firstKey = _firstPart(table, first);
      if (_cuts.contains(last) && firstKey != null) {
        final match = table.curated(firstKey);
        if (match != null) return (key: firstKey, match: match);
      }
      final match = table.curated(last);
      if (match == null) continue;
      final lastGroup = table.group(last);
      if (lastGroup == null) continue;
      if (firstKey != null && table.group(firstKey) == lastGroup) {
        return (key: last, match: match);
      }
    }
    return null;
  }

  /// The first part as the dictionary knows it, with the compound's linking
  /// "s" dropped ("jordnöts" → "jordnöt") or its dropped "e" put back
  /// ("grädd" → "grädde") when only that form is known.
  static String? _firstPart(NutritionTable table, String first) {
    if (table.group(first) != null || table.curated(first) != null) {
      return first;
    }
    if (first.length > _minPart && first.endsWith('s')) {
      final bare = first.substring(0, first.length - 1);
      if (table.group(bare) != null || table.curated(bare) != null) {
        return bare;
      }
    }
    // "grädd" in "gräddmjölk" drops the final e of "grädde".
    final withE = '${first}e';
    if (table.group(withE) != null || table.curated(withE) != null) {
      return withE;
    }
    return null;
  }
}
