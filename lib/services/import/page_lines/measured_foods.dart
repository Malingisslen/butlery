import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/tagging/describing_words.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// The foods a line of prose gives an amount for (BUT-2609): "1 dl jordnötter"
/// in "Till 4 portioner behöver du även 1 dl jordnötter". What is found here is
/// a food of some recipe whatever the rest of the line is about, so no rule
/// about the line's form may leave it out unseen.
abstract final class MeasuredFoods {
  static final _token = RegExp(
    r'\p{L}+|\p{N}+(?:[.,/⁄]\p{N}+)*',
    unicode: true,
  );
  static final _letter = RegExp(r'^\p{L}', unicode: true);

  /// "1 msk. smör" and "ca. 2 dl" go on after the stop.
  static final _sentenceEnd = RegExp(
    r'(?<=[;:!?])\s+|(?<=\.)(?<!(?<!\p{L})(?:[Cc]a|[Cc]irca|[Aa]pprox|[Uu]ngef)\.)'
    r'\s+(?=\p{Lu}|\p{N})',
    unicode: true,
  );

  /// [line] cut into its sentences.
  static List<String> sentencesOf(String line) => line.split(_sentenceEnd);

  /// "Cirka", "about": says nothing of what stands between an amount and its
  /// food.
  static final _about = RunTogetherSigns.signOf(
    '^${RunTogetherSigns.about}\$',
  );

  /// "1.6.2 Gräddsås" is numbered and not measured.
  static final _chapter = RegExp(r'^\d+(?:\.\d+){2,}$');

  static const _spelledNumbers = {
    'en', 'ett', 'två', 'tre', 'fyra', 'fem', 'halv', 'halvt', 'halva', //
    'a', 'an', 'one', 'two', 'three', 'four', 'five', 'half', 'par', 'några',
    'flera', 'few', 'couple', 'some', 'several',
  };

  /// "En stor näve", "a small handful", "a couple of tbsp".
  static const _howBig = {
    'stor', 'stort', 'stora', 'liten', 'litet', 'små', 'god', 'goda', //
    'rejäl', 'rejält', 'rejäla', 'rågad', 'rågade', 'knapp', 'dryg', 'drygt',
    'generös', 'generösa', 'large', 'small', 'big', 'good', 'generous',
    'heaped', 'heaping', 'scant', 'of',
  };

  static const _byHand = {
    'näve', 'näven', 'nävar', 'handfull', 'nypa', 'nypor', 'klick', //
    'klickar', 'skvätt', 'skvättar', 'gnutta', 'handful', 'handfuls', 'pinch',
    'pinches', 'knob', 'dash', 'splash', 'dollop', 'dollops', 'sprinkle',
    'drizzle',
  };
  static const _spelledUnits = {
    'matsked', 'matskedar', 'tesked', 'teskedar', 'kryddmått', //
    'deciliter', 'liter', 'kilo', 'gram', 'burk', 'burkar', 'paket', 'påse',
    'påsar', 'cans', 'package', 'packages', //
  };

  /// Units that say how many eat or how big a piece is.
  static const _noAmountOfFood = {
    'port', 'portioner', 'pers', 'personer', 'cm', 'mm', //
  };

  /// So many bare counts and no amount with a unit is a menu that says how many
  /// posts each word has: "18 Fisk 24 Glass 9 ost".
  static const _menuCounts = 8;

  /// "40 gram styck och lägg dem på plåten": food only right after an amount.
  static const _alsoVerbs = {'lägg', 'grädda', 'krydda'};

  static final _opensLarge = RegExp(r'^\p{Lu}', unicode: true);

  /// An amount with no number before it too: "strö över näven nötter".
  static const _alone = {'näve', 'näven', 'nävar', 'handfull', 'handful'};

  /// Words that may stand between two foods of one amount, or between an
  /// amount and the food before it.
  static const _maxGap = 3;

  /// Whether [line] opens on an amount with a unit, in figures or in words.
  static bool opensOnAmount(String line) {
    final tokens = _token.allMatches(line).toList();
    final first = _amountsIn([
      for (final t in tokens) t.group(0)!.toLowerCase(),
    ]).firstOrNull;
    return first != null &&
        first.hasUnit &&
        first.start == 0 &&
        first.end < tokens.length;
  }

  /// All that [line] gives an amount with a unit for, up to the next small
  /// word or mark: "2 dl lemon sole" in "Fold in 2 dl lemon sole and bake".
  /// [isKnown] is whether the lists know a food in it.
  static List<({String text, bool isKnown})> phrasesIn(String line) {
    final found = <({String text, bool isKnown})>[];
    for (final text in line.split(_sentenceEnd)) {
      final tokens = _token.allMatches(text).toList();
      final words = [for (final t in tokens) t.group(0)!.toLowerCase()];
      final amounts = _joined(_amountsIn(words), tokens, text);
      for (final (n, amount) in amounts.indexed) {
        if (!amount.hasUnit || _pieces.contains(words[amount.end - 1])) {
          continue;
        }
        final until = n + 1 < amounts.length
            ? amounts[n + 1].start
            : words.length;
        var end = amount.end;
        if (end < until && _ofWords.contains(words[end])) end++;
        final from = end;
        while (end < until &&
            !_endsPhrase.contains(words[end]) &&
            (end == from ||
                !text
                    .substring(tokens[end - 1].end, tokens[end].start)
                    .contains(_stop))) {
          end++;
        }
        if (words.sublist(from, end).any(_mayName)) {
          found.add((
            text: _wholeBrackets(
              text.substring(tokens[amount.start].start, tokens[end - 1].end),
            ),
            isKnown: _foodsIn(words, from, end).isNotEmpty,
          ));
        }
      }
    }
    return found;
  }

  static bool _mayName(String word) =>
      word.length > 2 &&
      !DescribingWords.all.contains(word) &&
      !DescribingWords.english.contains(word) &&
      !_drained.contains(word);

  /// "Ca 290 g avrunnen" is what the tin before it weighs.
  static const _drained = {'avrunnen', 'avrunna', 'avrunnet', 'drained'};

  /// Whether [measured] counts pieces: "12 st bullar". A method counts what it
  /// shapes as often as what it adds.
  static bool isCount(String measured) {
    final words = [
      for (final t in _token.allMatches(measured)) t.group(0)!.toLowerCase(),
    ];
    final amount = _amountsIn(words).firstOrNull;
    return amount != null &&
        (!amount.hasUnit || _pieces.contains(words[amount.end - 1]));
  }

  static const _pieces = {'st', 'styck', 'stycken', 'bitar'};

  static const _ofWords = {'of', 'av'};
  static final _stop = RegExp(r'[,;:)]');

  /// Words after which something else than the food is said.
  static const _endsPhrase = {
    'och', 'eller', 'med', 'i', 'på', 'till', 'tills', 'från', 'för', 'som', //
    'per', 'åt', 'över', 'åtgår', 'styck', 'stycken', 'var', 'vardera', 'and',
    'or', 'with', 'in', 'into', 'on', 'onto', 'over', 'to', 'until', 'for',
    'from', 'that', 'each', 'at', 'apart', 'the', 'av', 'of', 'smeten',
    'degen', 'batter', 'dough', 'mixture', 'tillsammans', 'together', 'worth',
    'ca', 'cirka', 'about',
  };

  /// Each food with its amount, in the line's own words. With [unitsOnly] a
  /// bare count ("8 bullar") is left out, for a line where a count is not one
  /// of foods.
  static List<String> of(String line, {bool unitsOnly = false}) => [
    for (final sentence in line.split(_sentenceEnd))
      ..._inSentence(sentence, unitsOnly: unitsOnly),
  ];

  static List<String> _inSentence(String text, {required bool unitsOnly}) {
    final tokens = _token.allMatches(text).toList();
    final words = [for (final t in tokens) t.group(0)!.toLowerCase()];
    final amounts = _joined(_amountsIn(words), tokens, text);
    final isMenu =
        amounts.length > _menuCounts && !amounts.any((a) => a.hasUnit);
    final found = <String>[];
    // The first word no amount has claimed yet.
    var free = 0;
    for (final (n, amount) in amounts.indexed) {
      final until = n + 1 < amounts.length
          ? amounts[n + 1].start
          : words.length;
      final foods = _foodsIn(words, amount.end, until);
      final after = foods.firstOrNull;
      if (!amount.hasUnit) {
        if (after != null &&
            !unitsOnly &&
            !isMenu &&
            // "51 Porter" is an address, or a menu's word with its count.
            !_opensLarge.hasMatch(tokens[amount.end].group(0)!) &&
            after.at - amount.end <= _maxGap) {
          final counted = text.substring(
            tokens[amount.start].start,
            tokens[after.end - 1].end,
          );
          if (PageTextRows.countsFood(counted)) {
            found.add(counted);
            free = after.end;
          }
        }
        continue;
      }
      final said = text.substring(
        tokens[amount.start].start,
        tokens[amount.end - 1].end,
      );
      if (after == null || after.at - amount.end > _maxGap) {
        final before = _foodsIn(words, free, amount.start).lastOrNull;
        if (before != null &&
            words
                    .sublist(before.end, amount.start)
                    .where((word) => !_about.hasMatch('$word '))
                    .length <
                _maxGap) {
          // "Jordnötter (1 dl)": the amount goes first, as the app reads a row.
          found.add(
            '$said ${text.substring(
              tokens[before.at].start,
              tokens[before.end - 1].end,
            )}',
          );
        }
      }
      if (after == null) continue;
      var end = after.end;
      for (final next in foods.skip(1)) {
        if (next.at - end > _maxGap) break;
        end = next.end;
      }
      found.add(
        _wholeBrackets(
          text.substring(tokens[amount.start].start, tokens[end - 1].end),
        ),
      );
      free = end;
    }
    return found;
  }

  /// "1 burk (400 g) jordnötter" and "2 burkar à 400 g jordnötter" give one
  /// amount in two ways, and a row starts at the first of them.
  static List<({int start, int end, bool hasUnit})> _joined(
    List<({int start, int end, bool hasUnit})> amounts,
    List<RegExpMatch> tokens,
    String text,
  ) {
    final joined = <({int start, int end, bool hasUnit})>[];
    for (final amount in amounts) {
      final before = joined.lastOrNull;
      if (before != null &&
          before.hasUnit &&
          _sameAmount.hasMatch(
            text.substring(
              tokens[before.end - 1].end,
              tokens[amount.start].start,
            ),
          )) {
        joined.last = (start: before.start, end: amount.end, hasUnit: true);
      } else {
        joined.add(amount);
      }
    }
    return joined;
  }

  static final _sameAmount = RegExp(
    r'^\.?\s*(?:[(\[/]|[àá]\s)\s*(?:(?:ca|cirka|ungefär|à|á|about|approx|'
    r'approximately|around|or|eller|motsvarar)\.?\s*|~\s*)?$',
    caseSensitive: false,
  );

  /// [row] without a bracket whose other half was cut off.
  static String _wholeBrackets(String row) {
    final opened = '('.allMatches(row).length;
    final closed = ')'.allMatches(row).length;
    if (opened == closed) return row;
    return (opened > closed
            ? row.replaceFirst('(', '', row.lastIndexOf('('))
            : row.replaceFirst(')', ''))
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
  }

  static List<({int at, int end})> _foodsIn(
    List<String> words,
    int from,
    int until,
  ) => [
    for (final (:at, :food) in PostFoodWords.foodsAt(
      words.sublist(from, until),
    ))
      if (at == 0 || !_alsoVerbs.contains(food))
        (at: from + at, end: from + at + food.split(' ').length),
  ];

  static List<({int start, int end, bool hasUnit})> _amountsIn(
    List<String> words,
  ) {
    final found = <({int start, int end, bool hasUnit})>[];
    for (var i = 0; i < words.length; i++) {
      var end = i;
      while (end < words.length &&
          !_letter.hasMatch(words[end]) &&
          !_chapter.hasMatch(words[end])) {
        end++;
      }
      final isDigits = end > i;
      while (!isDigits &&
          end < words.length &&
          _spelledNumbers.contains(words[end])) {
        end++;
      }
      if (end == i && !_alone.contains(words[i])) continue;
      if (!isDigits) {
        var past = end;
        while (past < words.length && _howBig.contains(words[past])) {
          past++;
        }
        if (past < words.length && _isSpelledUnit(words[past])) end = past;
      }
      final unit = end < words.length ? words[end] : '';
      final hasUnit = isDigits
          ? UnitDefinitions.isKnownUnit(unit) && !_noAmountOfFood.contains(unit)
          : _isSpelledUnit(unit);
      if (isDigits || hasUnit) {
        found.add((start: i, end: hasUnit ? end + 1 : end, hasUnit: hasUnit));
      }
      if (end > i) i = hasUnit ? end : end - 1;
    }
    return found;
  }

  static bool _isSpelledUnit(String word) =>
      SwedishPluralization.isMeasurementUnit(word) ||
      _spelledUnits.contains(word) ||
      _byHand.contains(word);
}
