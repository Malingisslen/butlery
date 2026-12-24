import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/tagging/free_of_claim.dart';
import 'package:butlery/services/tagging/merged_row.dart';

/// The one place that says which key an ingredient line is stored under in
/// `households/{hid}.ingredientMeanings` (BUT-2483), and which lines never get
/// one. Tagging, the retagging check, the views and nutrition all ask here.
///
/// An answer can turn a line "not checked" into "free of", so a line whose
/// text says more than one food's name gets no key at all: refusing is a
/// question the household cannot answer, guessing is an allergen nobody sees.
abstract final class HouseholdMeaningKey {
  static const _number = r'[\d½¼¾⅓⅔⅛]+(?:[.,/][\d]+)?(?:\s*[½¼¾⅓⅔⅛]|\s+\d/\d)?';
  static const _range = '$_number(?:\\s*[-–]\\s*$_number)?';

  /// Units besides the ones a run-together row is recognised by.
  static const _moreUnits =
      'flaska|flaskor|ask|askar|tub|tuber|förpackning|förpackningar|kvist|'
      'kvistar';

  static const _unit = '(?:${MergedRow.units}|(?:$_moreUnits))';
  static const _wordEnd = r'(?![\p{L}\p{M}])';

  static final _leadingAmount = RegExp(
    '^(?:(?:ca\\.?|cirka)\\s*)?$_range(?:\\s*$_unit$_wordEnd\\.?)?'
    '(?=\\s|\$)(?!\\s*%)',
    caseSensitive: false,
    unicode: true,
  );
  static final _trailingAmount = RegExp(
    '\\s$_range\\s*$_unit$_wordEnd\\.?\$',
    caseSensitive: false,
    unicode: true,
  );

  /// Marks that put a second food, or a remark, on the line.
  static final _separator = RegExp(
    r'[,;:()\[\]{}/+&|•*=\n\r]|\s[-–—]\s|[–—]|\.\s*\S',
  );

  /// Words that tie the name to something else: a second food, what it comes
  /// with or lies in, what it replaces, or what it is without. A name never
  /// needs one, so a line with any of them says more than a name.
  static const _functionWords = {
    ...{'och', 'o', 'samt', 'plus', 'jämte', 'även', 'x', 'både', 'med', 'm'},
    ...{
      'mm',
      'inkl',
      'inklusive',
      'exkl',
      'exklusive',
      'utan',
      'u',
      'ej',
      'inte',
      'fri',
    },
    ...{'eller', 'el', 'alt', 'alternativt', 'resp', 'respektive', 'ev'},
    ...{'eventuellt', 'annars', 'gärna', 'helst', 'typ', 'tex', 'ex'},
    ...{'exempelvis', 'exempel', 'liknande', 'motsvarande', 'dylikt', 'valfri'},
    ...{'valfritt', 'valfria', 'annan', 'annat', 'andra', 'istället'},
    ...{'stället', 'i', 'på', 'till', 'för', 'från', 'av', 'som', 'om'},
    ...{'vid', 'efter', 'mot', 'över', 'under', 'innan', 'mellan', 'hos'},
    ...{'per', 'enligt', 'la', 'al', 'con', 'rester', 'rest', 'blandat'},
    ...{'and', 'n', 'or', 'with', 'w', 'without', 'for', 'instead', 'in'},
    ...{'of', 'from', 'to', 'on', 'at', 'as', 'by', 'like', 'such', 'other'},
    ...{'than', 'any', 'each', 'both', 'optional'},
  };
  static final _numberLeft = RegExp(r'\d+(?!\d|\s*%)|[½¼¾⅓⅔⅛]');

  /// The key of [rawLine], from every word of it but the amount and its unit,
  /// or null when the line may not have an answer.
  static String? of(String rawLine) => _read(rawLine)?.key;

  /// The whole name an answer to [rawLine] is about, as written, or null when
  /// the line's text rules an answer out.
  static String? nameIn(String rawLine) => _read(rawLine)?.name;

  static ({String name, String key})? _read(String rawLine) {
    if (MergedRow.isMerged(rawLine)) return null;
    final name = rawLine
        .trim()
        .replaceFirst(_leadingAmount, '')
        .replaceFirst(_trailingAmount, '')
        .trim();
    if (name.isEmpty ||
        _separator.hasMatch(name) ||
        _numberLeft.hasMatch(name) ||
        FreeOfClaim.isSaidIn(name)) {
      return null;
    }
    final key = NutritionKey.wholeStorageKey(name);
    // Read off the key, so that how a word is written cannot hide it.
    return key == null || key.split('_').any(_functionWords.contains)
        ? null
        : (name: name, key: key);
  }

  /// [ingredient] and what the app says it holds, as a recipe keeps the answer
  /// it was tagged with. Everything a verdict reads off a registry row is in
  /// it, so a corrected row makes the stored reading lapse.
  static String stamp(IngredientData ingredient) {
    final held = jsonEncode([
      ingredient.swedish,
      ingredient.english,
      ingredient.group,
      ingredient.properties.toList()..sort(),
    ]);
    final digest = sha256.convert(utf8.encode(held)).toString();
    return '${ingredient.id}#${digest.substring(0, 16)}';
  }
}
