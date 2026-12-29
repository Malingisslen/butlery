import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_junk_words.dart';
import 'package:butlery/services/import/post_text/post_lines.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/recipe_link_finder.dart';

/// Finds the rows under a post that only hand over a link.
abstract final class PostLinkRows {
  /// The rows that hand over a link ("Stekpanna: https://…") and the heading
  /// or the plea over them ("Min köksutrustning:"). A row that names a food
  /// stays, also when the food is said elsewhere, and so does a step.
  static Set<int> of(
    List<String> lines, {
    required bool Function(String) isStep,
  }) {
    bool handsOver(String label) =>
        !PostLines.opensWithAmount.hasMatch(label) &&
        !isStep(label) &&
        (_container.hasMatch(label) ||
            PostFoodWords.foodsIn(label).every(PostJunkWords.tool.hasMatch));
    // The rows that state an amount of a food: what a bought food is held
    // against. Steps (numbered or under a steps heading) never count.
    final amountRows = <String>[];
    var inSteps = false;
    for (final line in lines) {
      if (PostLines.isListHeading(line)) {
        inSteps = false;
      } else if (PostLines.isStepsHeading(line)) {
        inSteps = true;
      } else if (!inSteps &&
          PostLines.opensWithAmount.hasMatch(line) &&
          !_link.hasMatch(line) &&
          !_stepNumber.hasMatch(line) &&
          !isStep(line)) {
        amountRows.add(line);
      }
    }
    final rows = {
      for (var i = 0; i < lines.length; i++)
        if (_link.hasMatch(lines[i]) &&
            (handsOver(lines[i].replaceAll(_link, ' ')) ||
                _isBoughtFood(lines[i], amountRows, isStep)))
          i,
    };
    for (final i in rows.toList()) {
      final above = i == 0 ? '' : lines[i - 1].trim();
      if (lines[i].trim().replaceFirst(_link, '').isEmpty &&
          _pointsAtLink.hasMatch(above) &&
          handsOver(above)) {
        rows.add(i - 1);
      }
    }
    var below = false;
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      if (rows.contains(i)) {
        below = true;
        continue;
      }
      if (below &&
          line.endsWith(':') &&
          !line.contains(_digit) &&
          !PostLines.isHeading(line) &&
          handsOver(line)) {
        rows.add(i);
      }
      below = false;
    }
    return rows;
  }

  /// "almond flour - https://amzn.to/…": a food the writer sells a link to,
  /// under or beside the list that already gives its amount. It is no row of
  /// the list, and leaving it out loses no food: every non-filler word of the
  /// label is already in [amountRows], and no bare dairy/gluten word ("flour",
  /// "milk", "butter", "cream") is matched against a plant/nut compound
  /// ("almond flour", "coconut milk", "peanut butter", "coconut cream"). A
  /// food no such row has stays, since the row may be the only place that says
  /// it, and so does a link to a recipe page or a row with a number.
  static bool _isBoughtFood(
    String line,
    List<String> amountRows,
    bool Function(String) isStep,
  ) {
    final link = _link.firstMatch(line)?.group(0);
    if (link == null || RecipeLinkFinder.isRecipePage(link)) return false;
    final label = line.replaceAll(_link, ' ');
    if (_digit.hasMatch(label) ||
        isStep(label) ||
        PostFoodWords.wordsOf(label).length > _maxBoughtWords) {
      return false;
    }
    final foods = PostFoodWords.foodsIn(label);
    if (foods.isEmpty) return false;
    final labelWords = PostFoodWords.wordsOf(label);
    if (ReadingCover.wordsMissing(label, amountRows).isNotEmpty) return false;
    return labelWords.every(
      (word) =>
          !_bareAllergenWords.contains(word) ||
          !_onlyMaskedByCompound(word, labelWords, amountRows),
    );
  }

  static const _bareAllergenWords = {
    'flour', 'milk', 'butter', 'cream', //
    'mjöl', 'mjölk', 'smör', 'grädde',
  };

  /// Words that turn a dairy/wheat staple into a different, often plant-based
  /// food when they stand right before it ("almond flour", "coconut milk",
  /// "peanut butter", "coconut cream").
  static const _plantOrNutPrefixes = {
    'almond', 'rice', 'oat', 'oats', 'soy', 'soya', 'coconut', 'peanut', //
    'cashew', 'hazelnut', 'walnut', 'pistachio', 'pecan', 'macadamia', 'hemp',
    'sesame', 'sunflower', 'chickpea', 'corn', 'tapioca', 'potato', 'buckwheat',
    'quinoa', 'cocoa', 'cacao', 'shea', 'mango', 'avocado', 'plant', 'vegan',
    'havre', 'soja', 'mandel', 'kokos', 'jordnöt', 'ris', 'majs', 'potatis',
    'bovete', 'kikärt', 'kakao', 'vegansk', 'växtbaserad', 'mjölkfri',
    'glutenfri',
  };

  /// True when every occurrence of [word] in [amountRows] is preceded by a
  /// plant/nut prefix that does not also precede [word] in [labelWords].
  static bool _onlyMaskedByCompound(
    String word,
    List<String> labelWords,
    List<String> amountRows,
  ) {
    final labelHasPrefix = {
      for (var i = 0; i < labelWords.length; i++)
        if (labelWords[i] == word &&
            i > 0 &&
            _plantOrNutPrefixes.contains(labelWords[i - 1]))
          labelWords[i - 1],
    };
    for (final row in amountRows) {
      final rowWords = PostFoodWords.wordsOf(row);
      for (var i = 0; i < rowWords.length; i++) {
        if (rowWords[i] != word) continue;
        final prev = i > 0 ? rowWords[i - 1] : null;
        if (prev == null ||
            !_plantOrNutPrefixes.contains(prev) ||
            labelHasPrefix.contains(prev)) {
          return false;
        }
      }
    }
    return true;
  }

  static const _maxBoughtWords = 8;

  static final _stepNumber = RegExp(
    r'^\W*\d{1,2}(?:[.)]|\uFE0F?\u20E3)(?:\s|$)',
  );

  // Only words that ask for a click: any other row may be a food no list here
  // knows.
  static final _pointsAtLink = RegExp(
    r'^[^\p{L}\p{N}]*(?:missa\s+inte|kolla\s+(?:in|även|också)|se\s+(?:även|också)|'
    r'titta\s+(?:även|också)|läs\s+mer|hitta\s+(?:mer|fler)|'
    r"don['’]t\s+miss|check\s+out|watch\s+(?:next|also|more))(?!\p{L})",
    caseSensitive: false,
    unicode: true,
  );

  // "Plastflaska med olja i": what is sold is the bottle.
  static final _container = RegExp(
    r'^[^\p{L}\p{N}]*\p{L}*(?:flaska|kanna|spruta)\s+med\s+(?:olja|vatten)\s+i[^\p{L}\p{N}]*$',
    caseSensitive: false,
    unicode: true,
  );

  static final _link = RegExp(r'https?://\S+|www\.\S+', caseSensitive: false);

  static final _digit = RegExp(r'\p{N}', unicode: true);
}
