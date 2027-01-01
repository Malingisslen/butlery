import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';
import 'package:butlery/utils/text/ocr_error_corrector.dart';

/// One page's text and the indices of its lines that look crossed out.
typedef StruckPage = ({String text, Set<int> struckLines});

/// Which ingredient rows of the recipes read off a photo look crossed out
/// there (BUT-2602). Only says so: no row is removed or rewritten.
abstract final class StruckRows {
  /// Notes the rows in each recipe's import snapshot, which the recipe form
  /// takes when it opens. A fault here never costs the user the recipes.
  static void note(
    List<Recipe> recipes,
    List<StruckPage> pages, {
    required ParsedRecipeCache? cache,
  }) {
    if (cache == null || pages.every((p) => p.struckLines.isEmpty)) return;
    try {
      final found = find(pages, [for (final r in recipes) r.ingredients]);
      for (var i = 0; i < recipes.length; i++) {
        if (found[i].isEmpty) continue;
        final snapshot = cache.retrieve(recipes[i].id);
        if (snapshot == null) continue;
        cache.store(recipes[i].id, snapshot.copyWith(struckRows: found[i]));
      }
    } catch (e) {
      AppLogger.debug('StruckRows: skipped: $e');
    }
  }

  /// For each recipe's [ingredients], the indices of the rows that a crossed
  /// out line on [pages] became.
  ///
  /// The same words can stand on several lines ("1 dl socker" in the dough and
  /// in the filling). When only some of them are crossed out, the rows are
  /// told apart by their order; if the counts differ, none is marked, because
  /// a mark on the wrong row asks the user to remove food that is in the dish.
  static List<Set<int>> find(
    List<StruckPage> pages,
    List<List<String>> ingredients,
  ) {
    // What each line can read as once the import has cleaned and joined it.
    final struckByReading = <String, List<bool>>{};
    for (final page in pages) {
      final lines = page.text.split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final reading in _readings(lines, i)) {
          (struckByReading[reading] ??= []).add(page.struckLines.contains(i));
        }
      }
    }

    final rowsByReading = <String, List<({int recipe, int row})>>{};
    for (var r = 0; r < ingredients.length; r++) {
      for (var i = 0; i < ingredients[r].length; i++) {
        final key = _key(ingredients[r][i]);
        if (key.isNotEmpty) {
          (rowsByReading[key] ??= []).add((recipe: r, row: i));
        }
      }
    }

    final found = [for (final _ in ingredients) <int>{}];
    rowsByReading.forEach((key, rows) {
      final struck = struckByReading[key];
      if (struck == null || !struck.contains(true)) return;
      final all = !struck.contains(false);
      if (rows.length > struck.length) return;
      if (!all && struck.length != rows.length) return;
      for (var i = 0; i < rows.length; i++) {
        if (all || struck[i]) found[rows[i].recipe].add(rows[i].row);
      }
    });
    return found;
  }

  /// How many lines the import may have joined into one row.
  static const _mostJoined = 3;

  static Set<String> _readings(List<String> lines, int at) {
    final readings = <String>{};
    var joined = '';
    for (var i = at; i < lines.length && i < at + _mostJoined; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) break;
      joined = joined.isEmpty
          ? line
          : joined.endsWith('-')
          ? '${joined.substring(0, joined.length - 1)}$line'
          : '$joined $line';
      final corrected = _corrected(joined);
      readings
        ..add(_key(joined))
        ..add(_key(corrected))
        ..add(
          _key(
            _corrected(
              IngredientProcessor.preprocessOnly(joined, keepRanges: true),
            ),
          ),
        );
    }
    return readings..remove('');
  }

  static String _corrected(String line) => OcrErrorCorrector.correctLine(
    OcrErrorCorrector.correctLine(line).replaceAllMapped(
      _gluedUnit,
      (m) => '${m[1]} ${m[2]}',
    ),
  );

  static final _gluedUnit = RegExp(r'(\d+)([a-zA-ZåäöÅÄÖ|]+)');

  /// [line] without case, spaces and punctuation. What stands between two
  /// digits is kept: "1,5 dl" is not "15 dl".
  static String _key(String line) {
    var text = line.toLowerCase().replaceAll('â', 'å');
    _fractions.forEach((glyph, written) {
      text = text.replaceAll(glyph, ' $written');
    });
    return text
        .replaceAll(_space, '')
        .replaceAll('–', '-')
        .replaceAll(_punctuation, '');
  }

  static const _fractions = {
    '½': '1/2',
    '¼': '1/4',
    '¾': '3/4',
    '⅓': '1/3',
    '⅔': '2/3',
    '⅛': '1/8',
  };
  static final _space = RegExp(r'\s+');
  static final _punctuation = RegExp(
    r'(?<!\d)[^\p{L}\d]|[^\p{L}\d](?!\d)',
    unicode: true,
  );
}
