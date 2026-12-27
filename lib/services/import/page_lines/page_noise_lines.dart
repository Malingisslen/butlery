import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/services/tagging/composite_food.dart';

/// Lines of a page that name food and are no ingredient by their own form: a
/// tag list, a table of contents, "8 svar till …" (BUT-2609).
///
/// A line left out here is asked about only for the foods it gives an amount
/// for (`MeasuredFoods`), so doubt keeps the line.
abstract final class PageNoiseLines {
  static Set<int> find(List<String> page, PointedReading reading) {
    final title = PostFoodWords.wordsOf(reading.title);
    return {
      ...countsNoFood(page, reading),
      ...PageTextRows.find(page),
      for (final (i, line) in page.indexed)
        if (_isQuestion(line) ||
            _isPartHeading(line) ||
            _saysServings(line) ||
            _isDishItself(line, title) ||
            _opensOnTitle(line, reading.title))
          i,
    };
  }

  /// The lines of [find] where a bare number is a count of tags, of answers or
  /// of the dish: "24 lussekatter" in its title, "Fisk (30)".
  static Set<int> countsNoFood(List<String> page, PointedReading reading) {
    final title = PostFoodWords.wordsOf(reading.title);
    return {
      ...reading.groupHeads,
      ...reading.titleLines,
      ..._countedTags(page),
      for (final (i, line) in page.indexed)
        if (isByForm(line) || _isServings(line, title)) i,
    };
  }

  static final _byForm = [
    // "1.6.2 Gräddsås". An amount stands before a small letter.
    RegExp(r'^\d+(?:\.\d+)+\.?\s+\p{Lu}', unicode: true),
    RegExp(
      r'^\d+\s+(?:svar|reaktion(?:er)?|kommentar(?:er)?|comments?|replies|'
      r'responses|reviews?|thoughts|recension(?:er)?|betyg|röster)(?!\p{L})',
      caseSensitive: false,
      unicode: true,
    ),
    // "#fläsk", "Taggar: #fläsk #middag"
    RegExp(r'^#\p{L}|#\p{L}.*#\p{L}', unicode: true),
  ];

  /// Whether [line] is noise wherever it stands.
  static bool isByForm(String line) => _byForm.any((f) => f.hasMatch(line));

  static bool _isQuestion(String line) =>
      line.contains('?') && !PageTextRows.opensWithAmountOfFood(line);

  /// "Ingredienser, fyllning:". "Mjölk:" alone is a food.
  static bool _isPartHeading(String line) =>
      line.trimRight().endsWith(':') &&
      !BareFoodRow.matches(line.trimRight().replaceFirst(RegExp(r':$'), ''));

  static final _servings = RegExp(
    r'^\d+(?:\s*[-–]\s*\d+)?\s*(?:port(?:ion(?:er)?)?|pers(?:on(?:er)?)?|'
    r'sats(?:er)?|servings?)\.?(?!\p{L})(.*)$',
    caseSensitive: false,
    unicode: true,
  );

  /// "6 port", "4 portioner korvstroganoff" of a recipe by that name.
  /// "4 portioner kokt ris" is a row.
  static bool _isServings(String line, List<String> title) {
    final of = _servings.firstMatch(line.trim())?.group(1);
    return of != null && _allIn(title, PostFoodWords.wordsOf(of));
  }

  /// "För 8-12 personer (6-8 om ni är hungriga)". "Ris till 4 personer" is a
  /// row.
  static bool _saysServings(String line) =>
      portionsInText(line) != null &&
      !line.startsWith(RegExp(r'\d')) &&
      !BareFoodRow.matches(line);

  /// "Lasagne" on a page with that recipe. Only for a dish made of other
  /// foods: "Smör" is a row under "Brynt smör" too.
  static bool _isDishItself(String line, List<String> title) {
    final words = PostFoodWords.wordsOf(line);
    return words.isNotEmpty &&
        !line.contains(RegExp(r'\d')) &&
        CompositeFood.isNamedIn(words.last) &&
        _allIn(title, words);
  }

  /// "40 lussekatter", "4 st pannkakor" of the recipe itself: how much it
  /// makes.
  static bool countsDish(String measured, PointedReading reading) {
    final dish = _count.firstMatch(measured)?.group(1);
    return dish != null &&
        _isDishItself(dish, PostFoodWords.wordsOf(reading.title));
  }

  /// "40 gram köttbullar", read from "Forma köttbullar på 40 gram styck" in
  /// [line] of the recipe itself: how much one piece of the dish weighs. Only
  /// for what is shaped and what the title opens on: "Toppa med pesto, 50 g
  /// vardera" adds a food, also to "Pasta med pesto".
  static bool weighsDish(String measured, String line, PointedReading reading) {
    final said = _weighed.firstMatch(measured);
    if (said == null) return false;
    final dish = said.group(2)!;
    final titleOpens = reading.title.toLowerCase().split(_titleGoesOn).first;
    return _isDishItself(dish, PostFoodWords.wordsOf(titleOpens)) &&
        RegExp(
          '$_shape${RegExp.escape(dish)}[^.!?\\d]{0,40}'
          '${RegExp.escape(said.group(1)!)}$_aPiece',
          caseSensitive: false,
          unicode: true,
        ).hasMatch(line);
  }

  static final _titleGoesOn = RegExp(
    r'[,:;(&+/–-]|\s(?:med|i|på|och|till|with|in|on|and|for)\s',
  );
  static final _weighed = RegExp(
    r'^(\d[\d\s.,/–-]*(?:g|gram|grams|oz|ounces?))\s+(\D+)$',
    caseSensitive: false,
  );
  static const _shape =
      r'(?<!\p{L})(?:forma|rulla|shape|roll|form)\s+(?:(?!och\s|and\s)\p{L}+\s+){0,3}';
  static const _aPiece =
      r'\s+(?:styck(?:et)?|per\s+styck|vardera|each|apiece|per\s+piece)(?!\p{L})';

  /// Whether [text] names the dish and nothing beside it: "lussekatter", or the
  /// title with a number before it.
  static bool isDish(String text, String title) {
    final words = PostFoodWords.wordsOf(title);
    return _isDishItself(text, words) ||
        title.contains(' ') && _allIn(words, PostFoodWords.wordsOf(text));
  }

  static final _count = RegExp(r'^[\d\s–-]+(?:st\s+)?(\D+)$');

  /// "Köttbullar med gräddsås 4-6 port". A title of one word can be a food.
  static bool _opensOnTitle(String line, String title) =>
      title.contains(' ') && line.toLowerCase().startsWith(title.toLowerCase());

  static bool _allIn(List<String> title, List<String> words) => words.every(
    (word) => title.any((said) => ReadingCover.isSameWord(word, said)),
  );

  static final _countedTag = RegExp(r'^\D+\(\d+\)$');
  static const _tagRun = 4;

  /// "Bröd (23)", "Fisk (30)", …: how many posts each tag has.
  static Set<int> _countedTags(List<String> page) {
    final found = <int>{};
    for (var i = 0; i < page.length; i++) {
      var end = i;
      while (end < page.length && _countedTag.hasMatch(page[end])) {
        end++;
      }
      if (end - i >= _tagRun) found.addAll([for (var n = i; n < end; n++) n]);
      if (end > i) i = end;
    }
    return found;
  }
}
