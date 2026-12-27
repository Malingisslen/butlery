import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_on_headings.dart';
import 'package:butlery/services/import/post_text/run_on_recipe_text.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// A sentence that lists the ingredients of a recipe written as running text
/// (BUT-2749).
abstract final class RunOnSentence {
  /// The rows of "Till degen - 125 g smör, 3 msk socker och 1 krm salt.", or
  /// null when the line can not be cut. A line left whole is never read as free
  /// of anything, so it is cut only when every word of it is known: a food, or
  /// one of the words listed here.
  static List<String>? rowsIn(String line) {
    final hidden = _withoutParentheses(line);
    final start = RunTogetherSigns.wordStart
        .allMatches(hidden)
        .where((m) => _isOfFood(line.substring(m.start)))
        .firstOrNull
        ?.start;
    if (start == null) return null;
    final lead = line.substring(0, start).trim();
    if (lead.isNotEmpty && !_isLabel(lead)) return null;

    final said = line.substring(start).trim().replaceFirst(_fullStop, '');
    final masked = _withoutParentheses(said);
    final cuts = _between.allMatches(masked).toList();
    if (cuts.isEmpty) return null;
    final rows = <String>[];
    var from = 0;
    for (final m in [...cuts, null]) {
      final piece = said.substring(from, m?.start).trim();
      if (!_isOfFood(piece) || !_isKnown(_after(piece))) return null;
      rows.addAll(RunOnRecipeText.withoutTail(piece));
      from = m?.end ?? from;
    }
    return rows;
  }

  /// "Du behöver till degen -", "Fyllning:".
  static bool _isLabel(String lead) =>
      _label.hasMatch(lead) || _partLabel.hasMatch(lead);

  /// Whether [line] says something before its first amount.
  static bool opensOnLead(String line) =>
      !RunTogetherSigns.amount.hasMatch(line);

  /// The part of the recipe [line] opens on naming: "degen" in "Till degen -".
  /// The dough's butter is not a repeat of the filling's.
  static String? partIn(String line) =>
      _partOfLead.firstMatch(line)?.group(1)?.toLowerCase();

  /// How many times [text] says how much of a food: "4 dl vatten" and
  /// "3 äpplen", not "2 på toppen".
  static int amountsOfFoodIn(String text) {
    var count = 0;
    // "Cirka 2 liter" and "1 1/2 liter" hold a second amount inside the first.
    var end = 0;
    for (final word in RunTogetherSigns.wordStart.allMatches(text)) {
      if (word.start < end) continue;
      final said = text.substring(word.start);
      if (!_isMeasured(said)) continue;
      count++;
      end = word.start + RunTogetherSigns.amount.firstMatch(said)!.end;
    }
    return count;
  }

  /// Whether [read] has every word of [row].
  static bool keepsAllOf(String row, String read) => PostFoodWords.wordsOf(
    read,
  ).toSet().containsAll(PostFoodWords.wordsOf(row));

  static const _part =
      '(?:deg(?:en)?|fyllning(?:en)?|innehållet|smet(?:en)?|botten|bottnen|'
      'sås(?:en)?|topping(?:en)?|toppen|glasyr(?:en)?|dressing(?:en)?|'
      'marinad(?:en)?|garnering(?:en)?|servering(?:en)?|smul(?:et|degen)|'
      'dough|filling|stuffing|batter|crust|base|sauce|frosting|icing|glaze|'
      'marinade|serving)';
  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _label = _re(
    '^(?:${RunOnHeadings.listWord}(?:\\s+(?:till|för|for)(?:\\s+the)?\\s+$_part)?|'
    '(?:till|för|for)(?:\\s+the)?\\s+$_part)\\s*[:–-]\$',
  );

  /// Alone it is a heading. After "du behöver" the sauce may be bought.
  static final _partLabel = _re('^$_part\\s*[:–-]\$');

  static const _known = {
    'of', 'gram', 'grams', 'milliliter', 'milliliters', 'liter', 'liters', //
    'stor', 'stora', 'stort', 'liten', 'litet', 'små', 'medelstor',
    'medelstora', 'gul', 'gula', 'röd', 'röda', 'grön', 'gröna', 'vit', 'vita',
    'svart', 'svarta', 'färsk', 'färska', 'färskt', 'torkad', 'torkade',
    'torkat', 'hackad', 'hackade', 'hackat', 'finhackad', 'finhackade',
    'grovhackad', 'grovhackade', 'riven', 'rivna', 'rivet', 'skivad',
    'skivade', 'strimlad', 'strimlade', 'tärnad', 'tärnade', 'pressad',
    'pressade', 'krossad', 'krossade', 'skalad', 'skalade', 'kokt', 'kokta',
    'okokt', 'okokta', 'mald', 'malen', 'malda', 'smält', 'rumsvarmt', 'kallt',
    'ljummet', 'ljummen', 'large', 'small', 'medium', 'big', 'fresh', 'dried',
    'ground', 'chopped', 'sliced', 'diced', 'minced', 'grated', 'melted',
    'softened', 'sifted', 'peeled', 'crushed', 'beaten', 'whole',
  };
  static final _purpose = _re(
    r'(?:till|för|for|to)\s+(?:the\s+)?(?:formen|plåten|pannan|pensling|stekning|'
    r'tin|pan|frying|greasing|brushing)(?!\p{L})|\(smörj(?:a|er)? formen\)',
  );

  /// Nothing after a parenthesis: "1 krm salt (smält) nötsås" is read as salt.
  static final _plain = _re(
    r'^(?:[\p{L}\s/,]|(?<=\p{L})-(?=\p{L}))+(?:\([\p{L}\s/,]+\)\s*)?$',
  );
  static final _apart = _re(r'[,/()]|(?<!\p{L})(?:och|eller|and|or)(?!\p{L})');
  static final _partOfLead = _re(
    '^[^\\d${RunTogetherSigns.frac}:–-]*?(?<!\\p{L})($_part)\\s*[:–-]',
  );
  static final _fullStop = RegExp(r'\s*[.!]$');
  static final _between = _re(
    '(?:\\s*,\\s+(?:(?:och|samt|and)\\s+)?|\\s+(?:och|samt|and)\\s+)'
    '(?=${RunTogetherSigns.about}[\\d${RunTogetherSigns.frac}])',
  );
  static final _letters = _re(r'^\W*\p{L}{2}');
  static final _parenthesis = RegExp(r'\([^()]*\)');

  static String _withoutParentheses(String text) =>
      text.replaceAllMapped(_parenthesis, (m) => '_' * m[0]!.length);

  static String _after(String piece) =>
      piece.substring(RunTogetherSigns.amount.firstMatch(piece)!.end);

  /// Whether [what] an amount is of is food and known words only, with a sign
  /// or a word between two foods, since only one of "salt mandel" is read.
  static bool _isKnown(String what) {
    final text = what.replaceAll(_purpose, ' ');
    if (!_plain.hasMatch(text) || !PostFoodWords.namesFood(text)) return false;
    return text.split(_apart).every((part) {
      final words = PostFoodWords.wordsOf(part);
      final foods = PostFoodWords.foodsAt(words);
      final ofFood = {
        for (final f in foods)
          for (var i = 0; i < f.food.split(' ').length; i++) f.at + i,
      };
      return foods.length < 2 &&
          words.indexed.every(
            (w) => ofFood.contains(w.$1) || _known.contains(w.$2),
          );
    });
  }

  /// Whether [text] opens on an amount of something: not "50 g hackad".
  static bool _isOfFood(String text) {
    final amount = RunTogetherSigns.amount.firstMatch(text);
    if (amount == null) return false;
    final what = text.substring(amount.end).trim();
    return _letters.hasMatch(what) &&
        (PostFoodWords.namesFood(what) ||
            !RunTogetherSigns.prepared.hasMatch(what.split(' ').first));
  }

  static bool _isMeasured(String text) {
    final amount = RunTogetherSigns.amount.firstMatch(text);
    return amount != null &&
        (amount[1] != null ||
            PostFoodWords.namesFood(
              text.substring(amount.end).trim().split(' ').take(2).join(' '),
            ));
  }
}
