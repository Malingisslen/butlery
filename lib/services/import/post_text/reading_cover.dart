import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// Whether an AI reading of a text may replace what the rules read in it.
///
/// A food the rules found and the AI left out could be an allergen, so doubt
/// always keeps the rules' reading.
abstract final class ReadingCover {
  static final _token = RegExp(r'\p{L}+|[\d½¼¾⅓⅔⅛]+', unicode: true);
  static final _letter = RegExp(r'\p{L}', unicode: true);

  static const _minWordLength = 3;

  /// Words of a list that name nothing, so an answer may leave them out.
  static const _filler = {
    'och', 'eller', 'samt', 'med', 'till', 'från', 'för', 'and', 'with', //
    'cirka', 'ungefär', 'några', 'lite', 'gärna', 'eventuellt', 'valfri',
    'valfritt', 'the', 'for', 'some',
  };

  /// "1 citron (skal och saft)".
  static const _partOfFood = {'saft', 'saften', 'juice', 'zest'};
  static final _definite = RegExp(r'^(.{3,}?)(?:en|et|na)$');
  static final _definiteAfterVowel = RegExp(r'^(.{2,}[aeiouyåäö])[nt]$');

  static List<String> ingredientsOf(Recipe recipe) => _filled(
    recipe.ingredients,
  );

  static List<String> _filled(List<String> lines) => [
    for (final line in lines)
      if (line.trim().isNotEmpty) line,
  ];

  /// Whether [answer] names more ingredients than [ruled], every food [ruled]
  /// names, and steps when [ruled] has steps.
  static bool improvesOn(Recipe answer, Recipe? ruled) {
    final read = ingredientsOf(answer);
    final found = ruled == null ? const <String>[] : ingredientsOf(ruled);
    if (read.length <= found.length) return false;
    final steps = _filled(answer.instructions);
    if (steps.isEmpty &&
        ruled != null &&
        _filled(ruled.instructions).isNotEmpty) {
      return false;
    }

    final inIngredients = _formsIn(read);
    final anywhere = {...inIngredients, ..._formsIn(steps)};
    return found.every((line) => _covered(line, inIngredients, anywhere));
  }

  /// Whether every food named in [lines] is among [recipe]'s ingredients. A
  /// group's name ("Tomatsås:") with rows under it is no ingredient.
  static bool holdsFoodsOf(List<String> lines, Recipe recipe) {
    final inIngredients = _formsIn(ingredientsOf(recipe));
    bool isHeading(int i) => lines[i].trim().endsWith(':');
    for (var i = 0; i < lines.length; i++) {
      if (isHeading(i) && i + 1 < lines.length && !isHeading(i + 1)) continue;
      for (final food in PostFoodWords.foodsIn(lines[i])) {
        if (_partOfFood.contains(food)) continue;
        final words = PostFoodWords.wordsOf(food);
        if (!words.every((w) => _forms(w).any(inIngredients.contains))) {
          return false;
        }
      }
    }
    return true;
  }

  /// The words of the foods [line] names that no row in [rows] does.
  static Set<String> foodsMissing(String line, Iterable<String> rows) {
    final inRows = {
      for (final line in rows)
        for (final word in PostFoodWords.wordsOf(line)) ..._sameWords(word),
    };
    return {
      for (final food in PostFoodWords.foodsIn(line))
        for (final word in PostFoodWords.wordsOf(food))
          if (!_partOfFood.contains(word) &&
              !_sameWords(word).any(inRows.contains))
            word,
    };
  }

  /// The words of [line] that no row in [rows] has, amounts and words that
  /// name nothing left out.
  static Set<String> wordsMissing(String line, Iterable<String> rows) {
    final inRows = {
      for (final row in rows)
        for (final word in PostFoodWords.wordsOf(row)) ..._sameWords(word),
    };
    final words = PostFoodWords.wordsOf(line);
    return {
      for (final (i, word) in words.indexed)
        if (word.length > 1 &&
            !_filler.contains(word) &&
            // "2 dl port" ends on the wine.
            (i == words.length - 1 || !UnitDefinitions.isKnownUnit(word)) &&
            !_sameWords(word).any(inRows.contains))
          word,
    };
  }

  /// Whether [a] and [b] are one word, whatever its ending: "ris" and "riset".
  static bool isSameWord(String a, String b) =>
      _sameWords(a.toLowerCase()).any(_sameWords(b.toLowerCase()).contains);

  /// The forms of [word] in both languages: "eggs" is "egg".
  static Set<String> _sameWords(String word) => {
    ..._forms(word),
    if (word.length > 3 && word.endsWith('s'))
      word.substring(0, word.length - 1),
    if (word.length > 5 && word.endsWith('oes'))
      word.substring(0, word.length - 2),
  };

  /// Whether no row of a list cut short is left in [steps], where no one looks
  /// for an allergen. Such rows stand first, or carry an amount, so only the
  /// first sentence and what follows a number are held to the ingredients:
  /// "stek i smör" further down is a step like any other.
  static bool stepsHoldNoRow(String steps, Recipe recipe) {
    final inIngredients = _formsIn(ingredientsOf(recipe));
    return [
      steps.split(_sentenceEnd).first,
      for (final m in _afterNumber.allMatches(steps)) m.group(0)!,
    ].every(
      (part) => PostFoodWords.foodsIn(part)
          .expand(PostFoodWords.wordsOf)
          .every(
            (word) =>
                _partOfFood.contains(word) ||
                _cookingWords.contains(word) ||
                _forms(word).any(
                  (form) =>
                      inIngredients.any((known) => _sameFood(form, known)),
                ),
          ),
    );
  }

  /// Whether a step's [word] is a verb or a part of the dish that the food
  /// lists read as food.
  static bool isCookingWord(String word) => _cookingWords.contains(word);

  static final _sentenceEnd = RegExp(r'[.!?](?:\s|$)');
  static final _afterNumber = RegExp(r'[\d½¼¾⅓⅔⅛][^.!?\d½¼¾⅓⅔⅛]*');

  /// Words of a step that the food lists read as food.
  static const _cookingWords = {
    'lägg', 'krydda', 'kryddorna', 'grädda', 'gräddning', 'glasyr', //
    'glasyren', 'sås', 'såsen',
  };

  // "Ostron" is no "ost", and "pepparkakor" no "peppar".
  static final _otherFood = RegExp(r'^(?:ron|kak)');

  /// "Yoghurtblandningen" and "yoghurt", "lax" and "laxbitar", but not
  /// "smörgåsbröd" and "smör": there the rest of the word is a food too.
  static bool _sameFood(String a, String b) {
    if (a == b) return true;
    final (short, long) = a.length < b.length ? (a, b) : (b, a);
    return short.length >= _minWordLength &&
        long.length >= short.length + _minWordLength &&
        long.startsWith(short) &&
        !_otherFood.hasMatch(long.substring(short.length)) &&
        !PostFoodWords.isFood(long.substring(short.length));
  }

  /// Every food in [line] must be an ingredient, and every other word of it be
  /// kept somewhere, since it may name a food no list knows ("skagenröra på
  /// bröd").
  ///
  /// From the first cooking verb on the line is a step that lost its line
  /// break ("200 g spaghetti Koka pastan"): there a food without an amount may
  /// be named by a step instead, and other words count for nothing.
  static bool _covered(
    String line,
    Set<String> inIngredients,
    Set<String> anywhere,
  ) {
    final words = <String>[];
    final amountBefore = <int>{};
    final text = PostFoodWords.withoutLinks(line).toLowerCase();
    for (final m in _token.allMatches(text)) {
      final token = m.group(0)!;
      if (_letter.hasMatch(token)) {
        words.add(token);
      } else {
        amountBefore.add(words.length);
      }
    }
    bool kept(String word, Set<String> where) =>
        _forms(word).any(where.contains);

    final verb = [
      for (var i = 0; i < words.length; i++)
        if (IngredientRowJudge.opensOnVerb('${words.sublist(i).join(' ')} ')) i,
    ].firstOrNull;
    final listed = verb ?? words.length;

    final inFood = <int>{};
    var from = 0;
    for (final (:at, :food) in PostFoodWords.foodsAt(words)) {
      final end = at + food.split(' ').length;
      final hasAmount = amountBefore.any((i) => i >= from && i <= at);
      final where = at < listed || hasAmount ? inIngredients : anywhere;
      for (var i = at; i < end; i++) {
        if (!kept(words[i], where)) return false;
        inFood.add(i);
      }
      from = end;
    }
    for (var i = 0; i < listed; i++) {
      final word = words[i];
      if (inFood.contains(i) ||
          word.length < _minWordLength ||
          _filler.contains(word) ||
          SwedishPluralization.isMeasurementUnit(word)) {
        continue;
      }
      if (!kept(word, anywhere)) return false;
    }
    return true;
  }

  static Set<String> _formsIn(Iterable<String> lines) => {
    for (final line in lines)
      for (final word in PostFoodWords.wordsOf(line)) ..._forms(word),
  };

  /// [word] with its plural and definite endings taken off, since the AI is
  /// told to write "löken" as "lök". Never shortened past that: "mjölk" must
  /// not pass for "mjöl".
  static Set<String> _forms(String word) {
    final bare = {
      word,
      ?_definite.firstMatch(word)?.group(1),
      ?_definiteAfterVowel.firstMatch(word)?.group(1),
    };
    return {
      ...bare,
      for (final form in bare) SwedishPluralization.normalizeToSingular(form),
    };
  }
}
