import 'package:clock/clock.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/page_lines/baked_put_on.dart';
import 'package:butlery/services/import/page_lines/bread_words.dart';
import 'package:butlery/services/import/page_lines/category_head.dart';
import 'package:butlery/services/import/page_lines/counted_step_text.dart';
import 'package:butlery/services/import/page_lines/measured_foods.dart';
import 'package:butlery/services/import/page_lines/page_noise_lines.dart';
import 'package:butlery/services/import/page_lines/served_dishes.dart';
import 'package:butlery/services/import/page_lines/slipped_food.dart';
import 'package:butlery/services/import/page_lines/words_as_no_food.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/composite_food.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';

/// What the app's tagger says of a recipe with these ingredient rows, by
/// allergen key. Null when it could not say.
typedef AllergenReader =
    Future<Map<String, TriState>?> Function(List<String> rows);

/// The verdicts a recipe with these rows would show, from [readTags].
AllergenReader allergensThrough(
  Future<TagResult?> Function(Recipe recipe) readTags,
) => (rows) async {
  final recipe = Recipe.personal(
    title: '',
    description: '',
    mealType: 'Middag',
    ingredients: rows,
    instructions: const [],
  );
  final tags = await readTags(recipe);
  // A lookup that ran out of time reads as unknown, and is no answer.
  if (tags == null || tags.hasFailed || tags.isPartial) return null;
  final tagged = recipe.copyWith(tagResult: tags);
  return {
    for (final AllergenEntry(:key) in AllergenConfig.all)
      key: AllergenVerdict.forAllergen(tagged, key).effective,
  };
};

/// Whether leaving a food out can let the recipe read as free from something
/// it contains (BUT-2609). The tagger answers, since it is the tagger that
/// later calls the recipe free: a food it does not read as free from an
/// allergen is in doubt until a row has that allergen, and so is a food it
/// does not know.
class LeftOutFood {
  LeftOutFood(this._read, {required this.title});

  final AllergenReader _read;

  /// The recipe's own name, which the page repeats around the recipe.
  final String title;

  /// Only while the tagger is asked: the AI's second answer comes in between.
  final _spent = clock.stopwatch();
  final _known = <String, Future<Map<String, TriState>?>>{};

  /// The tagger reads from memory. Without an answer in this time every food
  /// left out is in doubt.
  static const _perReading = Duration(seconds: 2);
  static const _inAll = Duration(seconds: 5);

  Future<Map<String, TriState>?> _reading(List<String> rows) =>
      _known[rows.join('\n')] ??= _ask(rows);

  Future<Map<String, TriState>?> _ask(List<String> rows) async {
    if (_spent.elapsed > _inAll) return null;
    _spent.start();
    try {
      return await _read(rows).timeout(_perReading);
    } on Object catch (e) {
      AppLogger.debug('LeftOutFood: no answer: $e');
      return null;
    } finally {
      _spent.stop();
    }
  }

  /// The allergens [test] holds for, or null without an answer, which every
  /// caller has to take as doubt.
  Future<Set<String>?> _where(
    List<String> rows,
    bool Function(TriState? status) test,
  ) async {
    final said = await _reading(rows);
    if (said == null) return null;
    return {
      for (final allergen in AllergenConfig.all)
        if (test(said[allergen.key])) allergen.key,
    };
  }

  static bool _contains(TriState? status) => status == TriState.contains;
  static bool _notFree(TriState? status) => status != TriState.free;

  static Set<String> _containsIn(Map<String, TriState> said) => {
    for (final allergen in AllergenConfig.all)
      if (_contains(said[allergen.key])) allergen.key,
  };

  /// Whether the tagger knows [food] and reads it as free from everything.
  Future<bool> isFreeFromAll(String food) async =>
      (await _where([food], _notFree))?.isEmpty ?? false;

  /// Whether [name] has an allergen that none of [rows] has. A name the tagger
  /// knows nothing of adds none, and without an answer it may.
  Future<bool> addsKnownAllergen(String name, List<String> rows) async =>
      _isNewTo(rows, await _where([name], _contains));

  /// Whether [allergens] holds one that [rows] may lack.
  Future<bool> _isNewTo(List<String> rows, Set<String>? allergens) async =>
      allergens == null ||
      allergens.isNotEmpty && !(await _inRows(rows)).containsAll(allergens);

  /// Whether one of the texts in [leftOut] is a food that [rows] would read as
  /// free without.
  Future<bool> leavesDoubt(Iterable<String> leftOut, List<String> rows) async {
    for (final text in leftOut) {
      if (ReadingCover.foodsMissing(
        text,
        rows,
      ).any((food) => DishNameAllergens.addsOne(food, rows))) {
        return true;
      }
      for (final (:food, :reads) in _foodsOf(text, rows)) {
        if (await _adds(food, rows, reads)) return true;
      }
    }
    return false;
  }

  /// [leavesDoubt] for what the method measures. A phrase with a food the
  /// lists know can go on with words that are none ("1 dl mjölk lite").
  Future<bool> phrasesLeaveDoubt(
    Iterable<({String text, bool isKnown})> phrases,
    List<String> rows,
  ) async {
    for (final (:text, :isKnown) in phrases) {
      if (ReadingCover.wordsMissing(text, rows).isNotEmpty &&
          await _adds(text, rows, isKnown ? _Reads.phrase : _Reads.food)) {
        return true;
      }
    }
    return false;
  }

  /// Whether any text in [texts] (the title, the description and the steps, in
  /// the recipe's order) mentions an allergen-bearing food — with or without
  /// an amount — that [rows] does not safely account for (BUT-2609). Serving
  /// tips and what a step calls optional are not read (`CountedStepText`).
  ///
  /// Uses the tagger first so known non-allergen foods (such as "nötfärs" or
  /// "coconut milk") never cause false doubt, and falls back to
  /// [DishNameAllergens.addsOne] only when the tagger leaves a food word
  /// unknown.
  ///
  /// [shownTitle] is the recipe's name where the page's own had none.
  ///
  /// [namesSwappedOut] answers true for a food word that names an ingredient a
  /// swap replaced (BUT-2488), e.g. "falukorven" after swapping out "600 g
  /// falukorv", without lending that swapped-out row's allergens to [rows].
  Future<bool> mentionsLeaveDoubt(
    List<String> texts,
    List<String> rows, {
    String? shownTitle,
    Future<bool> Function(String food)? namesSwappedOut,
  }) async {
    final counted = CountedStepText.of(texts, title: shownTitle ?? title);
    for (final text in counted) {
      if (text.trim().isEmpty) continue;
      final said = WordsAsNoFood.removedFrom(text);
      if (await _textLeavesDoubt(said, rows, namesSwappedOut)) {
        return true;
      }
    }
    final dish = (shownTitle ?? title).split(_titleGoesOn).first;
    if (BreadWords.areUnlistedIn(counted, rows, dish: dish) &&
        await addsKnownAllergen('bröd', rows)) {
      return true;
    }
    return BakedPutOn.missingIn(counted, rows) != null ||
        await _slipsLeaveDoubt(
          counted.toList(),
          texts,
          rows,
          dish,
          shownTitle ?? title,
          namesSwappedOut,
        ) ||
        await _dishesLeaveDoubt(counted, rows, namesSwappedOut);
  }

  /// Whether a word of [counted] that the food lists do not know as it is
  /// written may be a food with an allergen that [rows] lack. [texts] are the
  /// same texts before the tips were taken out.
  Future<bool> _slipsLeaveDoubt(
    List<String> counted,
    List<String> texts,
    List<String> rows,
    String dish,
    String shownTitle,
    Future<bool> Function(String food)? namesSwappedOut,
  ) async {
    for (final text in counted) {
      final said = WordsAsNoFood.removedFrom(text);
      for (final (:word, :meant) in SlippedFood.namedIn(said, dish: dish)) {
        final same = [
          for (final row in rows)
            if (SlippedFood.isWrittenIn(row, word)) row,
        ];
        for (final food in meant) {
          // The tips are found by the foods in them: "servera med mozarella".
          if (!SlippedFood.countsAs(food, word, texts, shownTitle)) continue;
          if (await namesSwappedOut?.call(food) ?? false) continue;
          // A row with the same slip that is not read as free says enough.
          if (same.isNotEmpty && !await _readsAsFree(same, food)) continue;
          if (await _foodWordLeavesDoubt(food, rows)) return true;
        }
      }
    }
    return false;
  }

  /// Whether [rows] read as free from something [food] holds.
  Future<bool> _readsAsFree(List<String> rows, String food) async {
    final free = await _where(rows, (s) => s == TriState.free);
    final held = await _where([food], _notFree);
    return free == null || held == null || held.any(free.contains);
  }

  /// Whether a dish [texts] name beside the recipe's own may have an allergen
  /// that [rows] lack.
  Future<bool> _dishesLeaveDoubt(
    Iterable<String> texts,
    List<String> rows,
    Future<bool> Function(String food)? namesSwappedOut,
  ) async {
    for (final (:word, :named, :beside) in ServedDishes.namedIn(
      texts,
      rows,
      title: title,
    )) {
      if (await namesSwappedOut?.call(word) ?? false) continue;
      if (!beside) {
        if (DishNameAllergens.addsOne(named, rows)) return true;
      } else if (!ServedDishes.isListed(word) ||
          await _adds(word, rows, _Reads.food)) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _textLeavesDoubt(
    String text,
    List<String> rows,
    Future<bool> Function(String food)? namesSwappedOut,
  ) async {
    final missing = ReadingCover.foodsMissing(text, rows);
    if (missing.isEmpty) return false;
    for (final clause in PostFoodWords.withoutLinks(
      text,
    ).split(_clauseBreak)) {
      final words = PostFoodWords.wordsOf(clause);
      final hits = PostFoodWords.foodsAt(words);
      var i = 0;
      while (i < hits.length) {
        final run = [hits[i]];
        var end = hits[i].at + hits[i].food.split(' ').length;
        i++;
        while (i < hits.length && hits[i].at == end) {
          run.add(hits[i]);
          end = hits[i].at + hits[i].food.split(' ').length;
          i++;
        }
        if (await _runLeavesDoubt(run, missing, rows, namesSwappedOut)) {
          return true;
        }
      }
    }
    return false;
  }

  Future<bool> _runLeavesDoubt(
    List<({int at, String food})> run,
    Set<String> missing,
    List<String> rows,
    Future<bool> Function(String food)? namesSwappedOut,
  ) async {
    final active = [
      for (final (:food, at: _) in run)
        if (!ReadingCover.isCookingWord(food) &&
            PostFoodWords.wordsOf(food).any(missing.contains) &&
            !(await namesSwappedOut?.call(food) ?? false))
          food,
    ];
    if (active.isEmpty) return false;
    final kept = [
      for (final (:food, at: _) in run)
        if (!ReadingCover.isCookingWord(food)) food,
    ];
    if (kept.length == 1) return _foodWordLeavesDoubt(kept.single, rows);
    if (kept.any(_isOwnDish)) {
      for (final food in active) {
        if (await _foodWordLeavesDoubt(food, rows)) return true;
      }
      return false;
    }
    final said = await _reading([kept.join(' ')]);
    if (said == null) return true;
    if (await _isNewTo(rows, _containsIn(said))) return true;
    if (!said.values.contains(TriState.unknown)) return false;
    for (final food in active) {
      if (await _foodWordLeavesDoubt(food, rows)) return true;
    }
    return false;
  }

  Future<bool> _foodWordLeavesDoubt(String span, List<String> rows) async {
    if (_isOwnDish(span)) return DishNameAllergens.addsOne(span, rows);
    if (CategoryHead.isCoveredBy(rows, span)) return false;
    final said = await _reading([span]);
    if (said == null) return true;
    if (await _isNewTo(rows, _containsIn(said))) return true;
    return said.values.contains(TriState.unknown) &&
        DishNameAllergens.addsOne(span, rows);
  }

  /// Whether [span] names the main composite dish before any accompaniment in
  /// [title] (e.g. "köttbullar" in "Klassiska köttbullar med gräddsås", but
  /// never "bearnaisesås" in "Lax med bearnaisesås"): ready-made registry rows
  /// for the main dish carry commercial ingredients a homemade recipe omits.
  bool _isOwnDish(String span) {
    final head = title.split(_titleGoesOn).first;
    return CompositeFood.isNamedIn(span) && PageNoiseLines.isDish(span, head);
  }

  static final _titleGoesOn = RegExp(
    r'[,:;(&+/–-]|\s(?:med|i|på|och|till|with|in|on|and|for)\s',
    caseSensitive: false,
    unicode: true,
  );

  static final _clauseBreak = RegExp(r'[,;.!?():/\[\]–—]+');

  /// Whether [food] may have an allergen that [rows] lack.
  Future<bool> _adds(String food, List<String> rows, _Reads reads) async {
    final isKnown = (await _reading([food]))?.containsValue(TriState.free);
    final countsUnknown = switch (reads) {
      _Reads.food => true,
      _Reads.phrase => isKnown ?? true,
      _Reads.dish => !(isKnown ?? false),
    };
    return _isNewTo(
      rows,
      await _where([food], countsUnknown ? _notFree : _contains),
    );
  }

  /// The allergens [rows] contain whatever the user picks: "smör eller olja"
  /// has no milk once the oil is picked. A row without an answer has none.
  Future<Set<String>> _inRows(List<String> rows) async {
    final found = {
      ...?await _where([
        for (final row in rows)
          if (!CategoryHead.choice.hasMatch(row)) row,
      ], _contains),
    };
    for (final row in rows.where(CategoryHead.choice.hasMatch)) {
      var has = await _where([row], _contains) ?? const <String>{};
      for (final pick in row.split(CategoryHead.choice)) {
        final free = await _where([pick], (s) => s == TriState.free);
        has = free == null ? const {} : has.difference(free);
      }
      found.addAll(has);
    }
    return found;
  }

  /// What in [text] has to be judged: the whole of a row, the foods of a
  /// sentence that no row in [rows] has, and nothing of what is no food.
  List<({String food, _Reads reads})> _foodsOf(
    String text,
    List<String> rows,
  ) {
    if (ReadingCover.wordsMissing(text, rows).isEmpty ||
        PageNoiseLines.isByForm(text) ||
        PageNoiseLines.isDish(text, title)) {
      return const [];
    }
    final missing = ReadingCover.foodsMissing(text, rows);
    final isListed = PostFoodWords.namesFood(text);
    final isMeasured = PageTextRows.opensWithAmountOfFood(text);
    if (!_numbered.hasMatch(text) &&
        (isMeasured || BareFoodRow.matches(text))) {
      return [
        (
          food: text.replaceAll(_noWords, ' '),
          reads:
              CompositeFood.isNamedIn(text.toLowerCase()) &&
                  (!isMeasured || MeasuredFoods.isCount(text))
              ? _Reads.dish
              : missing.isNotEmpty || !isListed || _joined.hasMatch(text)
              ? _Reads.food
              // "2 dl mjölk, fingervarm" is said by a row with milk.
              : _Reads.phrase,
        ),
      ];
    }
    return [
      for (final food in PostFoodWords.foodsIn(text))
        if (PostFoodWords.wordsOf(food).any(missing.contains) &&
            !PageNoiseLines.isDish(food, title))
          (
            food: food,
            reads:
                CompositeFood.isNamedIn(food) &&
                    PostFoodWords.wordsOf(text).length >
                        PostFoodWords.wordsOf(food).length
                ? _Reads.dish
                : _Reads.food,
          ),
      for (final (text: phrase, :isKnown) in MeasuredFoods.phrasesIn(text))
        (food: phrase, reads: isKnown ? _Reads.phrase : _Reads.food),
      if (!isListed && _mayBeName(text)) (food: text, reads: _Reads.food),
    ];
  }

  /// "6. Servera soppan": a step with its number.
  static final _numbered = RegExp(r'^\d+[.)]\s+\p{Lu}', unicode: true);

  /// "2 g (8%) socker" is sugar.
  static final _noWords = RegExp(r'\([^\p{L}]*\)|[|•*]', unicode: true);

  /// "2 dl mjölk och zhoug": a food the lists know, and something beside it.
  static final _joined = RegExp(
    r'[,+&]|(?<!\p{L})(?:och|samt|med|and|with)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// "Zhoug", "färsk zhoug": a food no list knows can stand like this, and a
  /// sentence or a heading cannot.
  static bool _mayBeName(String text) =>
      isShort(text) &&
      !IngredientRowJudge.opensOnVerb(text.toLowerCase()) &&
      !IngredientRowJudge.hasInnerVerb(text.toLowerCase()) &&
      !RecipeSectionDetector.isSectionHeader(text) &&
      RecipeSectionDetector.componentSubHeadingLabel(text) == null;

  static bool isShort(String text) => _fewWords.hasMatch(text.trim());

  static final _fewWords = RegExp(
    r"^[\p{L}'’-]{3,}(?:\s[\p{L}'’-]+){0,2}$",
    unicode: true,
  );
}

enum _Reads {
  /// The whole text is a food, so one the tagger does not know may hold
  /// anything.
  food,

  /// A food the lists know and words after it. One the tagger does not know
  /// counts for what it does read there.
  phrase,

  /// A dish or a sauce that a longer line speaks of. What makers may add to it
  /// ("gräddsås": soy) does not count, and one the tagger does not know may
  /// hold anything.
  dish,
}
