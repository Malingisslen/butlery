import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// Bread in the forms the food lists lack: "tunnbrödet", "frallor", "pittas".
/// What is rolled in it or laid on it is eaten with it, so it counts like the
/// "pitabröd" the lists do have.
abstract final class BreadWords {
  /// Whether [texts] put food in or on bread that neither [rows] nor the
  /// recipe's own name, [dish], speaks of.
  static bool areUnlistedIn(
    Iterable<String> texts,
    List<String> rows, {
    required String dish,
  }) => !_names(dish) && !rows.any(_names) && texts.any(_speaksOf);

  static bool _speaksOf(String text) =>
      _inRolls.hasMatch(text) || PostFoodWords.wordsOf(text).any(isBread);

  static bool _names(String text) =>
      PostFoodWords.wordsOf(text).any((w) => isBread(w) || _plain.hasMatch(w));

  static bool isBread(String word) => _word.hasMatch(word);

  /// "Tunnbrödet": the one the recipe has spoken of.
  static bool isDefinite(String word) => _definite.hasMatch(word);

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _word = _re(
    // Breadcrumbs are no bread, and a bread tin no food.
    r'^(?!strö)(?:\p{L}+bröd(?:et|en)|\p{L}*(?:baguetten|baguetter|baguetterna)|'
    r'\p{L}*(?:fralla|frallan|frallor|frallorna)|pitt?as?|pitor(?:na)?|'
    r'(?:focaccian|ciabattan|ciabattor(?:na)?)|\p{L}+breads|baguettes|'
    r'wraps|baps?|crostinis?|bruschettas?|toasties?)$',
  );
  static final _definite = _re(
    r'(?:bröde[tn]|tten|tterna|llan|llorna|ian|tan|torna)$',
  );
  static final _plain = _re(
    r'^(?!strö)\p{L}*(?:bröd|bread|limpa|limpor|knäcke|baguette|tortillas?|'
    r'naan|buns?|rolls?|focaccia|ciabatta)$',
  );

  /// "Rolls" alone is also a verb, and the shape of other food.
  static final _inRolls = _re(
    r'(?<!\p{L})(?:(?:in|on|onto|(?<!(?:shape|form|roll|cut|divide)\s(?:\p{L}+\s+){0,4})into)\s+(?:the\s+)?|'
    r'(?:fill|split|toast|warm)\s+the\s+)'
    r'(?:(?:warm|soft|bread|crusty|brioche|toasted|split|white)\s+){0,2}rolls(?!\p{L})',
  );
}
