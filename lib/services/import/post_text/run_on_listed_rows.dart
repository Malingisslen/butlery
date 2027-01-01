import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/plain_refusal.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_on_headings.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/import/post_text/unknown_words.dart';
import 'package:butlery/services/tagging/merged_row.dart';

/// What stood in the list of the lines `RunOnRecipeText` broke.
///
/// The parser weighs every line again and may take a row for a title, a
/// heading or talk. A food is then gone without a trace and its allergen reads
/// as free, so the parser is told what the list held.
class RunOnListedRows {
  RunOnListedRows({this.keepsRefused = false});

  /// Whether a food that a sentence over the list refuses is a row all the
  /// same: for a caller that cannot keep the sentence in the recipe.
  final bool keepsRefused;

  final rows = <String>[];

  /// The sentences right over a list that refuse a food, "Den här kakan är utan
  /// jordnötter." They give no row, so the recipe has to keep them: a food it
  /// names nowhere reads as free.
  final refused = <String>[];

  /// The title and the talk over the list, where they share its line and no
  /// heading in the text says where the list begins.
  List<String> get over => _isHeaded ? const [] : _over;
  final _over = <String>[];
  var _isHeaded = false;
  var _inMethod = false;

  /// [broken] is what [written] became. [isFirst] says that it opens the text,
  /// [isMarked] that the writer parted its rows with bullets or tabs.
  void add(
    String written,
    List<String> broken, {
    required bool isFirst,
    required bool isMarked,
  }) {
    final heads = RunOnHeadings.of(written);
    final headed = heads.any((h) => !h.method);
    _isHeaded |= headed || wholeHead.hasMatch(written.trim());
    // The splitter puts a method heading over whatever follows the last row.
    var guesses =
        broken.where((l) => opensOnMethodHead(l.trim())).length -
        heads.where((h) => h.method && h.end > h.start).length;
    final list = broken.indexWhere((l) => wholeHead.hasMatch(l.trim()));
    final nearest = broken
        .take(list < 0 ? 0 : list)
        .toList()
        .lastIndexWhere((l) => l.trim().isNotEmpty);
    if (isFirst && broken.length == 1) {
      if (_gluedOver.firstMatch(written)?.group(1) case final glued?) {
        _over.add(glued);
      }
    }
    String besides(int at) => [
      for (var i = 0; i < broken.length; i++)
        if (i != at) broken[i],
    ].join(' ');
    var guessed = false;
    for (var i = 0; i < broken.length; i++) {
      final piece = broken[i].trim();
      if (wholeHead.hasMatch(piece)) {
        _inMethod = guessed = false;
      } else if (opensOnMethodHead(piece)) {
        guessed = guesses-- > 0;
        _inMethod = !guessed;
      } else if (broken.length == 1) {
        _addUnbroken(piece, isFirst: isFirst);
      } else if (_inMethod || piece.isEmpty) {
        continue;
      } else if (i < list) {
        if (isFirst) _over.add(piece);
        // Over a heading the writer put there stands the title.
        if (headed || !isMarked && i != nearest) continue;
        final said = keepsRefused
            ? (rest: piece, refused: const <String>[])
            : PlainRefusal.outOf(piece, beside: besides(i));
        refused.addAll(said.refused);
        if (said.rest.isEmpty) continue;
        final row = isMarked ? said.rest : _overRow(said.rest);
        if (row != null) rows.add(row);
      } else if (piece.endsWith(':') && !RunOnHeadings.mayBeList(piece)) {
        if (_foodBeforeColon(piece) case final food?) rows.add(food);
      } else if (guessed) {
        final talk = piece
            .split(sentenceEnd)
            .takeWhile((s) => !_isStep(s))
            .join(' ');
        if (talk.isNotEmpty) rows.add(talk);
        _inMethod = talk != piece;
      } else if (_opensOnVerb(piece)) {
        _inMethod = _stepNumber.hasMatch(piece);
      } else if (i == 0 &&
          !keepsRefused &&
          PlainRefusal.matches(piece) &&
          PlainRefusal.outOf(piece, beside: besides(i)).refused.isNotEmpty) {
        refused.add(piece);
      } else {
        rows.add(piece);
      }
    }
  }

  /// What [read] lacks of [uncut], the rows the text gives as it was written:
  /// a row whose food is nowhere, and by name alone a food that stands only in
  /// a piece of a row with several foods in it, since the tagger reads such a
  /// piece for one of them. Which amount is whose is not known there.
  static List<String> lostFrom(Iterable<String> uncut, Iterable<String> read) {
    final anywhere = <String>{};
    final alone = <String>{};
    void note(String row) {
      final foods = PostFoodWords.foodsIn(row);
      anywhere.addAll(foods);
      final isOne = _amountsIn(row) < 2;
      // The tagger reads a row with several amounts piece by piece.
      for (final piece in isOne ? [row] : MergedRow.pieces(row)) {
        final tagged = PostFoodWords.foodsIn(piece.split(_whatFor).first);
        if (isOne || tagged.length == 1) alone.addAll(tagged);
      }
    }

    read.forEach(note);
    final lost = <String>[];
    for (final row in uncut) {
      final foods = _foodsOf(row);
      if (!anywhere.containsAll(foods)) {
        lost.add(row);
        note(row);
      } else if (_amountsIn(row) < 2) {
        lost.addAll(foods.difference(alone));
        alone.addAll(foods);
      }
    }
    // "2 ägg till servering lite mandel": nothing after "till" is tagged.
    final behind = {
      for (final row in [...read, ...lost])
        ...PostFoodWords.foodsIn(row.split(_whatFor).skip(1).join(' ')),
    };
    return [...lost, ...behind.difference(alone)];
  }

  /// "Jordnötter.2 dl mjölk", with no space after the full stop.
  static final _gluedOver = RunTogetherSigns.signOf(
    '^([^\\d${RunTogetherSigns.frac}]*\\p{L}{2}[.!?:])'
    '(?=${RunTogetherSigns.num}\\s*${RunTogetherSigns.unit}(?!\\p{L}))',
  );

  /// Without "till såsen", which the parser drops, and the heading "Sås:",
  /// which would bring the whole list back as one row.
  static Set<String> _foodsOf(String row) => PostFoodWords.foodsIn(
    row.replaceAll(_whatFor, '').replaceAll(_sauceHead, ''),
  ).toSet();

  static final _sauceHead = RunTogetherSigns.signOf(r'(?<!\p{L})sås:');
  static final _whatFor = RunTogetherSigns.signOf(r'(?<=\s)till \p{L}+');

  /// Whether [row] names a food that is in none of the [read] rows. "ägg" is
  /// not in "äggplanta".
  static bool namesMoreThan(String row, Iterable<String> read) =>
      foodsMissing(row, read).isNotEmpty;

  /// Those foods.
  static Set<String> foodsMissing(String row, Iterable<String> read) =>
      _foodsOf(
        row,
      ).difference({for (final r in read) ...PostFoodWords.foodsIn(r)});

  /// "Mandel:" over "50 g" is a row that was cut, "Sås:" is a heading.
  static String? _foodBeforeColon(String line) {
    if (!line.endsWith(':')) return null;
    final label = line
        .replaceFirst(_colon, '')
        .replaceFirst(_leadingHead, '')
        .replaceFirst(_leadingSign, '');
    // "Topping cashewnötter:" too.
    return !RecipeSectionDetector.isSectionHeader(label) &&
            (BareFoodRow.matches(label) ||
                BareFoodRow.matches(label.split(' ').last))
        ? label
        : null;
  }

  /// A line with several amounts that no sign could part.
  void _addUnbroken(String line, {required bool isFirst}) {
    if (RecipeSectionDetector.isIngredientHeader(line.toLowerCase())) {
      _inMethod = false;
    } else if (line.split(' ').length <= _wordsInARow &&
        RecipeSectionDetector.isInstructionHeader(line.toLowerCase())) {
      _inMethod = true;
    } else if (!_inMethod &&
        !_opensOnVerb(line) &&
        !_stepNumber.hasMatch(line) &&
        _amountsIn(line) > 1) {
      rows.add(_withoutTitle(line, isFirst: isFirst));
      if (isFirst) _over.add(line.substring(0, _digit.firstMatch(line)!.start));
    }
  }

  /// "Fisksoppa ingredienser 2 dl grädde …" from the list on. The parser breaks
  /// that line at the heading too, and the title's "fisk" would bring the whole
  /// line back as a row beside its own list. Not where a word may be a food
  /// nobody knows, which the tagger can pass by in a long row. What stands over the list on the
  /// first line is also in [over].
  static String _withoutTitle(String line, {required bool isFirst}) {
    final head = _innerHead.firstMatch(line);
    if (head == null) return line;
    final title = line.substring(0, head.start);
    return _amountsIn(title) == 0 &&
            (isFirst || !PostFoodWords.namesFood(title)) &&
            !UnknownWords.areIn(line.substring(head.end))
        ? line.substring(head.end)
        : line;
  }

  static final _innerHead = RunTogetherSigns.signOf(
    '(?<![\\p{L}#])${RunOnHeadings.listWord}\\s*(?:\\([^)]*\\)\\s*)?:?\\s+',
  );

  /// Not "200 grader" and "40 min", which a step gives.
  static int _amountsIn(String line) => _digit
      .allMatches(line)
      .where((m) => RunTogetherSigns.amount.hasMatch(line.substring(m.start)))
      .length;

  static final _digit = RunTogetherSigns.signOf(
    '(?<=^|\\s)(?=[\\d${RunTogetherSigns.frac}])',
  );

  /// The row right over the first amount: all of a short line, and of talk
  /// only the food it ends on.
  static String? _overRow(String over) {
    final last = over.split(sentenceEnd).last.replaceFirst(_colon, '');
    if (!_endMark.hasMatch(last) && last.split(' ').length <= _wordsInARow) {
      return last;
    }
    for (final word in RunTogetherSigns.wordStart.allMatches(last)) {
      final end = last.substring(word.start);
      if (BareFoodRow.matches(end)) return end;
    }
    return null;
  }

  static final _leadingHead = RunTogetherSigns.signOf(
    '^${RunOnHeadings.listWord}\\s+',
  );
  static final _leadingSign = RunTogetherSigns.signOf(r'^[^\p{L}\d]+');

  static const _wordsInARow = 6;
  static final _endMark = RegExp(r'[.!?]$');
  static final _colon = RegExp(r'\s*:$');
  static final _stepNumber = RegExp(
    r'^(?:\d{1,2}[.)]|(?:steg|step) \d{1,2}[:.]?)\s+',
    caseSensitive: false,
  );

  /// "Mandel 50 g - fetaost" cut before "50 g", where the amount is the
  /// almond's. With no sign between them either food may own it.
  static bool movesAnAmount(List<String> rows) {
    for (var i = 1; i < rows.length; i++) {
      final amount = RunTogetherSigns.amount.firstMatch(rows[i]);
      if (amount == null) continue;
      final above = rows[i - 1];
      if (_foodBeforeColon(above) != null ||
          !_isOfFood.hasMatch(rows[i].substring(amount.end)) ||
          amount[1] != null &&
              isUnmeasured(above) &&
              !_seasoning.hasMatch(above)) {
        return true;
      }
    }
    return false;
  }

  static final _isOfFood = RunTogetherSigns.signOf(
    r'^\s*(?!förpackning(?:ar)?[.,;]?\s*$)[\p{L}(]',
  );
  static final _seasoning = RunTogetherSigns.signOf(r'salt|peppar|pepper');
  static bool isUnmeasured(String row) =>
      BareFoodRow.matches(row) &&
      !row.contains(RegExp('[\\d${RunTogetherSigns.frac}]')) &&
      !RunTogetherSigns.lead.hasMatch(row);

  static bool _isStep(String sentence) =>
      _opensOnVerb(sentence) || sentence.split(' ').length > _wordsInTalk;

  static const _wordsInTalk = 12;

  static bool _opensOnVerb(String text) {
    final said = text.replaceFirst(_stepNumber, '');
    return IngredientRowJudge.opensOnVerb(said) ||
        RunTogetherSigns.stepVerb.matchAsPrefix(' $said', 1) != null;
  }

  static final sentenceEnd = RunTogetherSigns.signOf(
    r'(?<=[^\d\s][.!?])\s+(?=\p{Lu})',
    cs: true,
  );

  static final wholeHead = RunTogetherSigns.signOf(
    '^${RunOnHeadings.listWord}\\s*(?:\\([^)]*\\)\\s*)?:?\$',
  );

  static bool opensOnMethodHead(String line) =>
      RunOnHeadings.methodHead.matchAsPrefix(line) != null ||
      RunOnHeadings.bareMethodHead.matchAsPrefix(line) != null;
}
