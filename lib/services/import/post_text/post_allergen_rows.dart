import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/post_food_sentence.dart';
import 'package:butlery/services/import/post_text/post_food_statements.dart';
import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/utils/text/compound_head.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';

/// Puts back the food a post names outside its ingredient rows.
///
/// Allergen tagging reads the ingredient list and nothing else. A bare
/// heading ("Jordnötssås") leaves that list to name a group, and a sentence
/// such as "Innehåller cashew" was never in it, so both are added as rows
/// unless the rows already name the same food. A row too many is noise the
/// user can delete; a food too few reads as free from it.
///
/// A heading with a colon ("Sesamsås:") is not put back (BUT-2626, see the
/// accepted deviations).
abstract final class PostAllergenRows {
  /// With [onlyOutright], [text] is about the dish and not the recipe's own:
  /// only what its sentences state is added, no headings.
  static ({Recipe recipe, List<int> added}) keep(
    Recipe recipe,
    String text, {
    bool onlyOutright = false,
  }) {
    final rows = [...recipe.ingredients];
    // Nothing was read, so there is no list to be missing from.
    if (rows.isEmpty) return (recipe: recipe, added: const []);
    final structured = recipe.core.structuredIngredients == null
        ? null
        : [...recipe.structuredIngredients];
    final added = <int>[];

    void insert(int at, String row, String? section) {
      rows.insert(at, row);
      structured?.insert(
        at,
        StructuredIngredientDeriver.derive(row).copyWithSection(section),
      );
      for (var i = 0; i < added.length; i++) {
        if (added[i] >= at) added[i]++;
      }
      added.add(at);
    }

    for (final heading
        in onlyOutright ? const <_Heading>[] : _headings(text, structured)) {
      for (final food in _foodRows(heading.label)) {
        if (_isSaid(food.food, rows)) continue;
        final at = _firstRowUnder(heading, rows, structured);
        insert(
          at ?? rows.length,
          food.row,
          at == null ? null : structured?[at].section,
        );
      }
    }
    // One row per food: of "Innehåller mjölk, ägg" tagging reads the milk.
    for (final stated in PostFoodStatements.foodsIn(text)) {
      if (!_isSaid(stated.food, rows)) insert(rows.length, stated.row, null);
    }

    if (added.isEmpty) return (recipe: recipe, added: const []);
    return (
      recipe: recipe.copyWith(
        ingredients: rows,
        structuredIngredients: structured,
      ),
      added: added..sort(),
    );
  }

  static const _maxHeadingLength = 80;
  static const _maxHeadingWords = 12;

  static final _lineBreak = RegExp(r'\r\n?|\n');
  static final _number = RegExp(r'\(?[\d½¼¾⅓⅔⅛]+\S*');
  static final _spaces = RegExp(r'\s+');
  static final _amountRow = RegExp(r'^[^\wåäöÅÄÖ]*(?:ca\.?\s*)?[\d½¼¾⅓⅔⅛]');
  static final _edge = RegExp(r'^[^\p{L}]+|[^\p{L})]+$', unicode: true);
  static final _forThe = RegExp(
    r'^(?:till|för|for|to)\s+(?:den\s+|det\s+|the\s+)?',
    caseSensitive: false,
  );
  static final _endsSentence = RegExp(r'[.!?,;]\s*$');

  /// Words for a part of a dish that say nothing about what is in it.
  static const _generic = {
    'sås', 'såsen', 'dressing', 'dressingen', 'marinad', 'marinaden', //
    'deg', 'degen', 'glasyr', 'glasyren', 'frosting', 'frostingen', 'icing',
    'sauce', 'dough', 'kryddor', 'kryddorna', 'kryddblandning',
    'kryddblandningen', 'spices', 'buljong', 'buljongen', 'stock', 'broth',
    'seasoning',
  };

  static List<_Heading> _headings(
    String text,
    List<RecipeIngredient>? structured,
  ) {
    final found = <String, _Heading>{};
    void add(String raw, String? nextRow) {
      if (_amountRow.hasMatch(raw)) return;
      // "Sesamsås (4 port)" is still a sauce made of sesame.
      final label = raw
          .replaceAll(_number, ' ')
          .replaceAll(_spaces, ' ')
          .replaceAll(_edge, '')
          .replaceFirst(_forThe, '')
          .trim();
      if (label.length > _maxHeadingLength ||
          label.split(' ').length > _maxHeadingWords ||
          RecipeSectionDetector.isGenericBlockMarker(label) ||
          _foodRows(label).isEmpty) {
        return;
      }
      found.putIfAbsent(label.toLowerCase(), () => _Heading(label, nextRow));
    }

    final colonFoods = <String>{};
    final lines = [
      for (final l in text.split(_lineBreak))
        if (l.trim().isNotEmpty) l.trim(),
    ];
    for (var i = 0; i < lines.length; i++) {
      final next = i + 1 < lines.length ? lines[i + 1] : null;
      final overRow = next != null && _amountRow.hasMatch(next);
      if (lines[i].endsWith(':')) {
        // "Mjölk:" is an ingredient label and no heading.
        if (LineRoles.of(lines[i]).kind == LineRoleKind.ingredient) {
          add(lines[i], overRow ? next : null);
        } else {
          colonFoods.addAll(PostFoodWords.foodsIn(lines[i]));
          colonFoods.removeAll(_generic);
        }
      } else if (overRow && !_endsSentence.hasMatch(lines[i])) {
        add(lines[i], next);
      }
    }
    for (final entry in structured ?? const <RecipeIngredient>[]) {
      final section = entry.section;
      // The AI may word a colon heading its own way.
      if (section != null &&
          !PostFoodWords.foodsIn(section).any(
            (food) => colonFoods.any(
              (c) => _isSameFood(food, c),
            ),
          )) {
        add(section, null);
      }
    }
    return found.values.toList();
  }

  /// One row per food in a heading of several words. As one row, "Krämig
  /// jordnötssås med lime" is read by tagging as its lime.
  static List<StatedFood> _foodRows(String label) => [
    for (final named in PostFoodStatements.namedIn(label))
      if (!_generic.contains(named.food))
        label.contains(' ') ? named : (food: label, row: label),
  ];

  static int? _firstRowUnder(
    _Heading heading,
    List<String> rows,
    List<RecipeIngredient>? structured,
  ) {
    final key = _key(heading.label);
    if (structured != null) {
      final at = structured.indexWhere(
        (e) => e.section != null && _key(e.section!).endsWith(key),
      );
      if (at >= 0) return at;
    }
    final next = heading.nextRow;
    if (next == null) return null;
    final at = rows.indexWhere((r) => _key(r) == _key(next));
    return at < 0 ? null : at;
  }

  static String _key(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9åäöé½¼¾⅓⅔⅛]'), '');

  static List<String> _foodsStated(String row) => [
    for (final w in PostFoodWords.foodsIn(row))
      if (!w.startsWith('allerg')) w,
  ];

  /// Whether every food [said] names is read from [rows] by tagging itself. A
  /// row that offers a choice does not count, since the cook may pick the
  /// other food, and "glutenfri pasta" names no gluten.
  static bool _isSaid(String said, List<String> rows) {
    final names = [
      for (final row in rows)
        if (IngredientLineParts.read(PostFoodTokens.withoutFreeOf(row)) case (
          :final names,
          choice: null,
        ))
          for (final name in names)
            if (PostFoodWords.wordsOf(name.parsed) case final words
                when !words.any((w) => _isCutFrom(row, w)))
              words,
    ];
    return _foodsStated(said)
        .where((w) => !_generic.contains(w))
        .every((food) => names.any((name) => _isNamedBy(name, food)));
  }

  /// Whether [word] is only the opening of a word in [row] that is another
  /// food, as "mjölk" is in "mjölksyrad gurka".
  static bool _isCutFrom(String row, String word) {
    final written = PostFoodWords.wordsOf(row);
    return !written.contains(word) &&
        written.any((w) => w.startsWith(word) && !_isSameFood(w, word));
  }

  static const _describing = {
    'rostad',
    'rostade',
    'vispad',
    'osaltat',
    'ekologisk',
    'ekologiska',
    'large', //
    'small', 'medium', 'whole', 'fresh', 'raw', 'organic', 'unsalted',
    'salted', 'melted', 'softened', 'roasted', 'toasted', 'chopped', 'ground',
    'grated', 'shredded', 'sliced', 'cold', 'warm', 'heavy',
  };

  /// "Oat milk" and "hemp milk" are no milk, so a name counts only when its
  /// other words just say how the food is.
  static bool _isNamedBy(List<String> name, String food) {
    final parts = [
      for (final part in food.split(' ')) {part, ..._asRead(part)},
    ];
    bool isPart(String word) =>
        parts.any((forms) => forms.any((f) => _isSameFood(f, word)));
    return parts.every(
          (forms) => name.any((w) => forms.any((f) => _isSameFood(f, w))),
        ) &&
        name.every(
          (w) =>
              isPart(w) ||
              _describing.contains(w) ||
              IngredientAlternatives.describesOnly(w),
        );
  }

  /// [food] in the form tagging reads it: "räkor" as "räka".
  static Set<String> _asRead(String food) => {
    for (final name in IngredientLineParts.read(food).names)
      ...PostFoodWords.wordsOf(name.parsed),
  };

  /// "Kycklingen" is "kyckling" and "mjölkpulver" is milk, while
  /// "mjölksyrad", "mandelpotatis" and "havremjölk" are other foods. A name
  /// under four letters needs the whole word: "fet" is not "feta".
  static bool _isSameFood(String a, String b) {
    if (a == b) return true;
    if (a.length < 4 || b.length < 4) return false;
    final x = SwedishCharacterNormalizer.normalize(a);
    final y = SwedishCharacterNormalizer.normalize(b);
    return CompoundHead.headStart(x, y) == 0 ||
        CompoundHead.headStart(y, x) == 0;
  }
}

class _Heading {
  const _Heading(this.label, this.nextRow);

  final String label;

  /// The amount row right under the heading in the post.
  final String? nextRow;
}
