import 'package:butlery/services/import/page_lines/counted_step_text.dart';
import 'package:butlery/services/import/page_lines/measured_foods.dart';
import 'package:butlery/services/import/page_lines/page_noise_lines.dart';
import 'package:butlery/services/import/page_lines/page_words.dart';
import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';

/// Goes through the page once for food the AI's answer has no row for.
class SkippedFoodSearch {
  SkippedFoodSearch(this.page, this.reading)
    : rowTexts = [for (final row in reading.rows) row.text],
      chosen = {for (final row in reading.rows) ...row.lines},
      noise = PageNoiseLines.find(page, reading),
      counted = PageNoiseLines.countsNoFood(page, reading);

  final List<String> page;
  final PointedReading reading;
  final List<String> rowTexts;
  final Set<int> chosen;
  final Set<int> noise;

  /// The noise where a bare number counts tags, answers or the dish itself.
  final Set<int> counted;

  final found = <int, List<PageRow>>{};
  final inProse = <PageRow>{};
  final _seen = <String>{};

  /// Foods read together with the amount on the line beside them.
  final _paired = <int>{};

  /// What the method measures, and the tagger has to say whether leaving it
  /// out matters: water does not.
  final unjudged = <PageRow>{};

  /// Rows the rules read that no line of the page can be asked about.
  final unasked = <String>[];

  /// Everything the method measures, in its own words.
  final phrases = <({String text, bool isKnown})>[];

  /// Lines this close to the chosen ones stand in the recipe's own list.
  static const _near = 2;

  /// Two chosen lines with no more than this between them are one list.
  static const _listGap = 4;

  late final near = {
    for (final at in chosen)
      for (var i = at - _near; i <= at + _near; i++) i,
  };

  /// What stands between two rows of the list. It is asked about whatever it
  /// says, since no word list knows every food.
  late final _inList = () {
    final rows = chosen.toList()..sort();
    return {
      for (var n = 1; n < rows.length; n++)
        if (rows[n] - rows[n - 1] <= _listGap)
          for (var i = rows[n - 1] + 1; i < rows[n]; i++) i,
    };
  }();

  void _add(
    int line,
    String text, {
    List<int>? lines,
    bool isInProse = false,
    Set<String> missing = const {},
  }) {
    // One food twice in the list is two rows; twice elsewhere is a copy.
    final where = isInProse
        ? 'prose'
        : _inList.contains(line)
        ? '$line'
        : '';
    final key = '$where|${text.toLowerCase()}';
    if (_seen.add(key)) {
      final row = PageRow(text, lines ?? [line]);
      final ofLine = found[line] ??= [];
      // "2 dl cream" was cut out of "2 dl cream cheese".
      if (ofLine.any((other) => _startsWith(other.text, text))) return;
      ofLine
        ..removeWhere((other) => _startsWith(text, other.text))
        ..add(row);
      if (isInProse) inProse.add(row);
      if (reading.stepLines.contains(line) &&
          !missing.any(DishNameAllergens.mayHoldOne)) {
        unjudged.add(row);
      }
    }
  }

  static bool _startsWith(String whole, String start) =>
      whole.length > start.length &&
      whole.toLowerCase().startsWith(start.toLowerCase()) &&
      !_letter.hasMatch(whole[start.length]);

  bool _isCovered(String line) => isCovered(line, rowTexts);

  void readPage() {
    for (final (i, line) in page.indexed) {
      if (chosen.contains(i)) {
        _readChosen(i, line);
      } else if (reading.stepLines.contains(i)) {
        _readStep(i, line);
      } else if (noise.contains(i)) {
        _readMeasured(i, line, unitsOnly: counted.contains(i));
      } else if (PointedReading.isOnlyAmount(line)) {
        _readAmount(i);
      } else if (line.length <= maxRowChars ||
          _inList.contains(i) && _opensOnAmount.hasMatch(line)) {
        _readOther(i, line);
        _readMeasured(i, line);
      } else {
        if (near.contains(i)) _readPieces(i, line);
        _readMeasured(i, line);
      }
    }
  }

  /// What the line gives an amount for, wherever it stands and whatever else
  /// it says. Nothing measured is left out unseen.
  void _readMeasured(
    int i,
    String line, {
    bool unitsOnly = false,
  }) {
    // A row said once more is no prose.
    if (_paired.contains(i) || _seen.contains('|${line.toLowerCase()}')) return;
    final isInProse = !near.contains(i) && !reading.stepLines.contains(i);
    for (final food in MeasuredFoods.of(line, unitsOnly: unitsOnly)) {
      if (PageNoiseLines.countsDish(food, reading) ||
          PageNoiseLines.weighsDish(food, line, reading)) {
        continue;
      }
      final added = [for (final row in found[i] ?? const <PageRow>[]) row.text];
      final missing = ReadingCover.foodsMissing(food, [...rowTexts, ...added]);
      if (missing.isNotEmpty) {
        _add(i, food, isInProse: isInProse, missing: missing);
      }
    }
  }

  /// A food the AI left standing in a line it took another from.
  void _readChosen(int i, String line) {
    if (!reading.rows.any((r) => r.lines.contains(i) && r.text == line)) {
      _readPieces(i, line);
    }
  }

  /// The foods of a line that holds several, each one a row of its own.
  void _readPieces(int i, String line) {
    // A step run together with the list ("1 dl parmesan. Blanda allt") is cut
    // where its sentence ends, and "125 grader. koka pastan" is no amount of
    // food: the foods in it are still found below.
    for (final piece in line.split(_betweenRows)) {
      for (final sentence in MeasuredFoods.sentencesOf(piece)) {
        final row = _withoutStepSentence(
          sentence,
        ).trim().replaceFirst(RegExp(r'\.$'), '');
        if (PageTextRows.opensWithAmountOfFood(row) &&
            !_heatOrTime.hasMatch(row) &&
            !_isCovered(row)) {
          _add(i, row);
        }
      }
    }
    final added = [for (final row in found[i] ?? const <PageRow>[]) row.text];
    for (final food in ReadingCover.foodsMissing(line, [
      ...rowTexts,
      ...added,
    ])) {
      final words = PageWords.foodAt(food, line);
      if (words != null &&
          (chosen.contains(i)
              ? // "lägg" ends in "ägg" and "grädda" opens on "grädd".
                (!ReadingCover.isCookingWord(food) || _isMeasured(words)) &&
                    (_isWorthAsking(words, line) ||
                        DishNameAllergens.mayHoldOne(food))
              : _isMeasured(words))) {
        _add(i, words);
      }
    }
  }

  /// The method adds a food by amount that no row has.
  void _readStep(int i, String line) {
    for (final food in ReadingCover.foodsMissing(line, rowTexts)) {
      final words = PageWords.foodAt(food, line);
      if (words != null &&
          _isMeasured(words) &&
          !ReadingCover.isCookingWord(food) &&
          !PageNoiseLines.countsDish(words, reading)) {
        _add(i, words, missing: {food});
      }
    }
    _readMeasured(i, line, unitsOnly: true);
    phrases.addAll(MeasuredFoods.phrasesIn(CountedStepText.without(line)));
  }

  /// The amount on one line and the food on the next, or the one before.
  void _readAmount(int i) {
    for (final other in [i + 1, i - 1]) {
      if (other < 0 ||
          other >= page.length ||
          chosen.contains(other) ||
          noise.contains(other) ||
          page[other].contains(_amount) ||
          !BareFoodRow.matches(page[other]) && !_inList.contains(other)) {
        continue;
      }
      final pair = PointedReading.joined([other, i], page);
      _paired.add(other);
      found.remove(other);
      if (!_isCovered(pair)) _add(other, pair, lines: [other, i]);
      return;
    }
  }

  void _readOther(int i, String line) {
    if (_paired.contains(i)) return;
    if (_inList.contains(i)) {
      if (line.contains(_letter) &&
          RecipeSectionDetector.componentSubHeadingLabel(line) == null &&
          !RecipeSectionDetector.isSectionHeader(line)) {
        _add(i, line);
      }
      return;
    }
    // Beside the list the same food again is a second use of it.
    if (near.contains(i)
        ? _isRowBesideList(i, line)
        : _isRow(line) && !_isCovered(line) && !_isPriceOf(line, rowTexts)) {
      _add(i, line);
    } else if (reading.headLines.contains(i) && !_isCovered(line)) {
      _add(i, line);
    }
  }

  void readRuled(List<String> ruled) {
    final pageTokens = [
      for (final line in page) tokensOf(line),
    ];
    for (final row in ruled) {
      if (PageNoiseLines.isByForm(row)) continue;
      final missing = ReadingCover.foodsMissing(row, rowTexts);
      if (missing.isEmpty) continue;
      final at = _lineOf(row, pageTokens);
      if (at == null) {
        // Read from several lines at once, so there is none to ask about.
        unasked.add(row);
      } else if (found.containsKey(at) || chosen.contains(at)) {
        continue;
      } else if (row.length <= maxRowChars) {
        if (!noise.contains(at) &&
            (near.contains(at) || _isWorthAsking(row, page[at]))) {
          _add(at, row);
        }
      } else if (!reading.stepLines.contains(at)) {
        // A paragraph the rules took for a row: only what it measures.
        _readPieces(at, row);
      }
    }
  }

  /// A longer line is a sentence and no row.
  static const maxRowChars = 110;

  static final _token = RegExp(r'\p{L}+|[\d½¼¾⅓⅔⅛.,/]+', unicode: true);

  /// Whether a row already says [line]: three words in four, as measured, and
  /// every food in it.
  static bool isCovered(String line, List<String> rows) {
    final words = tokensOf(line);
    return rows.any(
      (row) =>
          words.intersection(tokensOf(row)).length >= 0.75 * words.length &&
          !IngredientRowJudge.differentAmounts(line, row) &&
          ReadingCover.foodsMissing(line, [row]).isEmpty,
    );
  }

  static Set<String> tokensOf(String line) => {
    for (final m in _token.allMatches(line.toLowerCase())) m.group(0)!,
  };

  static final _letter = RegExp(r'\p{L}', unicode: true);
  static final _betweenRows = RegExp(
    r',\s|;|\s\+\s|\s(?:och|and)\s(?=\d)',
  );
  static final _amount = RegExp(r'[\d½¼¾⅓⅔⅛]');

  /// Cuts a trailing step after `. ` even when it opens in lower case
  /// (`"1 dl riven parmesan. koka pastan"`), while keeping `"1 msk. smör"`.
  static String _withoutStepSentence(String text) {
    for (final m in _dotSpace.allMatches(text)) {
      final after = text.substring(m.end);
      if (IngredientRowJudge.opensOnVerb(after) &&
          !PageTextRows.isSaltedFood(after)) {
        return text.substring(0, m.start);
      }
    }
    return text;
  }

  static final _dotSpace = RegExp(r'\.\s+');

  /// "25 minuter i ugn", "125 grader": a time or a heat. Whole words, since
  /// "3 minitomater" and "2 timjan" are food.
  static final _heatOrTime = RegExp(
    '$_beforeUnit(?:(?:min(?:ut(?:er|es?)?|s)?|tim(?:me|mar)?|sek(?:under)?|'
    r'hours?|hrs?|sec(?:onds?|s)?|grader|deg(?:rees?)?)(?!\p{L})|h\s|°)',
    caseSensitive: false,
    unicode: true,
  );

  /// "3 cm tjocka skivor": how big, and nothing to eat.
  static final _timeOrSize = RegExp(
    '$_beforeUnit(?:cm|mm)(?!\\p{L})|${_heatOrTime.pattern}',
    caseSensitive: false,
    unicode: true,
  );

  static const _beforeUnit = r'^[\d\s.,/½¼¾⅓⅔⅛–-]+';

  static final _price = RegExp(
    r'[$€£]\s?\d|\d\s?(?:kr|:-)(?!\p{L})',
    unicode: true,
  );

  /// What a food the recipe already has costs.
  static bool _isPriceOf(String line, List<String> rows) =>
      _price.hasMatch(line) && ReadingCover.foodsMissing(line, rows).isEmpty;

  /// In a line of prose only what is measured is asked about.
  static bool _isWorthAsking(String words, String line) =>
      line.length <= maxRowChars || _isMeasured(words);

  static bool _isMeasured(String words) =>
      words.contains(_amount) && !_timeOrSize.hasMatch(words);

  /// Whether [line], far from the list, reads as an ingredient row.
  static bool _isRow(String line) => PageTextRows.opensWithAmountOfFood(line)
      ? PageTextRows.namesFood(line) ||
            PostFoodWords.namesFood(line) ||
            _isPhrase(line)
      : line.contains(_amount) && BareFoodRow.matches(line);

  /// "2 dl zhoug": all of [line] is an amount and one thing.
  static bool _isPhrase(String line) => MeasuredFoods.phrasesIn(
    line,
  ).any((p) => line.trim().replaceFirst(RegExp(r'\.$'), '').endsWith(p.text));

  /// Whether the line [i], right over or under the list, may belong to it. No
  /// food has to be known: a tick box before it, or the small letter the list
  /// is written with, says that it is a row.
  bool _isRowBesideList(int i, String line) =>
      _opensOnAmount.hasMatch(line) ||
      BareFoodRow.matches(line) ||
      IngredientRowJudge.isPlausibleBareRow(line) &&
          (PostFoodWords.namesFood(line) ||
              i > 0 && _tickBox.hasMatch(page[i - 1]) ||
              _opensSmall.hasMatch(line) &&
                  (chosen.contains(i - 1) || chosen.contains(i + 1)));

  static final _tickBox = RegExp(r'^\s*[▢☐□]\s*$');
  static final _opensSmall = RegExp(r'^\p{Ll}', unicode: true);
  static final _opensOnAmount = RegExp(
    r'^(?:\d[\d\s.,/⁄–-]*|[½¼¾⅓⅔⅛])\s?\p{Ll}|^\d+\s\p{L}',
    unicode: true,
  );

  /// The line the rules read [row] from, or null when they made it of several.
  static int? _lineOf(String row, List<Set<String>> page) {
    final wanted = tokensOf(row);
    int? best;
    var most = 0.0;
    for (final (i, has) in page.indexed) {
      final share = wanted.isEmpty
          ? 0.0
          : wanted.intersection(has).length / wanted.length;
      // The shortest line that has it all: a paragraph has most words.
      if (share > most ||
          share == most &&
              best != null &&
              share > 0 &&
              has.length < page[best].length) {
        most = share;
        best = i;
      }
    }
    return most >= 0.9 ? best : null;
  }
}
