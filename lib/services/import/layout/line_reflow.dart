/// Rejoins the lines a camera frame or an OCR reader broke in the middle of
/// a sentence, so "Smält ner" / "smöret i en kastrull" reads as one step and
/// "kar-" / "damumma" as one word (BUT-2455).
///
/// Pure function, no Flutter imports, same category as `page_reflow.dart`
/// (see `lib/services/CLAUDE.md`). Text rules only: it runs where no
/// geometry reaches the parser.
library;

import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/yield_layout.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// Joins each wrapped line to its continuation. Idempotent: a second pass
/// over the result changes nothing.
String reflowWrappedLines(String text) {
  // Files checked out with CRLF (git autocrlf on Windows) and pasted text
  // both carry '\r', which would otherwise stay glued to each line's end.
  final lines = _repairedLetters(
    text,
  ).replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final out = <String>[];
  var i = 0;
  while (i < lines.length) {
    var current = lines[i];
    final inStep = stepMarker.hasMatch(current.trim());
    var j = i + 1;
    while (j < lines.length &&
        _continues(
          current,
          lines[j],
          inStep: inStep,
          after: j + 1 < lines.length ? lines[j + 1] : '',
          afterNext: j + 2 < lines.length ? lines[j + 2] : '',
        )) {
      current = _join(current, lines[j]);
      j++;
    }
    out.add(current);
    i = j;
  }
  return out.join('\n');
}

/// "degeni 10 minuter" and "sâsen" are what a reader makes of "degen i 10
/// minuter" and "såsen". No Swedish word has "â", but "pâté" does.
String _repairedLetters(String text) => text
    .replaceAllMapped(_gluedPreposition, (m) => '${m[1]} i${m[2]}')
    .replaceAllMapped(
      _wordWithCircumflex,
      (m) => _french.hasMatch(m[0]!)
          ? m[0]!
          : m[0]!.replaceAll('â', 'å').replaceAll('Â', 'Å'),
    );

final _gluedPreposition = RegExp(
  r'(\p{L}{2,}(?:en|et|na))i(\s)(?=(?:\d|(?:en|ett|den|det)[ \t]))',
  unicode: true,
);
final _wordWithCircumflex = RegExp(r'\p{L}*[âÂ]\p{L}*', unicode: true);
final _french = RegExp('é|è|^(?:p|g|ch|r)â|^mâch', caseSensitive: false);

/// Joins only the words an OCR reader split across two lines ("kar-" /
/// "damumma"), leaving every other line break as it was. For text that keeps
/// its lines, such as pasted text, where [reflowWrappedLines] is not run.
String joinHyphenatedWords(String text) {
  final lines = text.split('\n');
  final out = <String>[];
  for (final line in lines) {
    if (out.isNotEmpty &&
        _hyphenated.hasMatch(out.last.trimRight()) &&
        _startsLowercase(line.trim())) {
      out[out.length - 1] = _join(out.last, line);
    } else {
      out.add(line);
    }
  }
  return out.join('\n');
}

/// Joins a step the writer broke in the middle of a sentence ("Smält smöret.
/// Blanda ner" / "sockret och rör om."). For web pages, which mostly keep
/// their lines: only a line that opens on a cooking verb takes more.
String joinBrokenSteps(String text) {
  final out = <String>[];
  for (final line in text.split('\n')) {
    final above = out.isEmpty ? '' : out.last.trimRight();
    final next = line.trim();
    if (_startsLowercase(next) &&
        !_terminal.hasMatch(above) &&
        !_opensALine(next) &&
        above.length < _longestStep &&
        above.split(_whitespace).length >= 3 &&
        IngredientRowJudge.opensOnVerb(above.split(_sentenceEnd).last)) {
      out[out.length - 1] = _join(above, next);
    } else {
      out.add(line);
    }
  }
  return out.join('\n');
}

/// A page of loose lowercase lines is no step, and joining it all is slow.
const _longestStep = 600;

/// Whether [next] is the rest of [line] rather than a line of its own.
bool _continues(
  String line,
  String next, {
  required bool inStep,
  required String after,
  required String afterNext,
}) {
  final a = line.trimRight();
  final b = next.trim();
  // A numbered step runs until the next marker, so a new sentence inside it
  // is not a new row. What ends it is anything that is a row of its own;
  // a line in capitals is a credit or heading, not more of the method.
  if (inStep) {
    if (_titleAfterFinishedSentence(a, b, after.trim(), afterNext.trim())) {
      return false;
    }
    return b.isNotEmpty &&
        _hasLowercase.hasMatch(b) &&
        !stepMarker.hasMatch(b) &&
        !_bullet.hasMatch(b) &&
        !_opensALine(b) &&
        !HeadingWordLists.isPostAge(b);
  }
  if (_startsUppercase(b) && _runsOnIntoCapital(a, b)) return true;
  if (_runsOnIntoTime(a, b)) return true;
  // Also what keeps a blank line, a bullet, a numbered step and a row that
  // opens with a digit on their own: none of them starts with a lowercase
  // letter.
  if (!_startsLowercase(b)) return false;
  if (_opensALine(b)) return false;

  if (_hyphenated.hasMatch(a)) return true;
  if (a.endsWith(',')) return true;
  if (_isUnfinishedRow(a, b)) return true;

  // A numbered step is never one, however many "smör och olja" it carries,
  // and neither is a line that reads as a step: "Gratinera på 225 grader"
  // holds a "225 g".
  if (!stepMarker.hasMatch(a.trim()) &&
      !_isBulletSentence(a) &&
      !_holdsFinishedSentence(a) &&
      RecipeSectionDetector.looksLikeIngredient(a) &&
      RecipeSectionDetector.instructionScore(a) < 2) {
    return false;
  }
  if (_isListHeading(a)) return false;
  if (_terminal.hasMatch(a)) return false;

  if (_danglingWord.hasMatch(a)) return true;

  // Prose: three words or more, or a line that opens with a step number or
  // a capital. A short capitalised line ("Deg") takes a continuation only
  // when the continuation is itself prose, so a bare ingredient under a
  // one-word heading stays on its own row.
  final words = a.trim().split(_whitespace).length;
  if (words >= 3) return true;
  if (_stepNumber.hasMatch(a) || _startsUppercase(a.trim())) {
    return b.split(_whitespace).length >= 3;
  }
  return false;
}

/// "4 stora tortillas av vete eller" / "majs", "vegetabilisk olja" / "till
/// fritering", "4 dl buljong (tärning" / "och vatten)": the rest of the
/// ingredient above, also after a row that opens with an amount.
bool _isUnfinishedRow(String a, String b) =>
    !a.trimRight().endsWith('.') &&
    _readableStart.hasMatch(a) &&
    (_openRow.hasMatch(a) ||
        _purposeOnly.hasMatch(b) ||
        _alternative.hasMatch(b) ||
        a.lastIndexOf('(') > a.lastIndexOf(')') && b.contains(')'));

/// A short capitalised line with no sentence end, after a line that ended a
/// sentence and before a line that starts a new one, is the next recipe's
/// title: a step has no title in the middle of it. A lowercase line after it
/// would mean the capital only opened a wrapped sentence.
bool _titleAfterFinishedSentence(
  String a,
  String b,
  String after,
  String afterNext,
) {
  if (!_terminal.hasMatch(a) || _terminal.hasMatch(b)) return false;
  if (!_startsUppercase(b) || after.isEmpty) return false;
  if (b.split(_whitespace).length > 3) return false;
  // A lowercase line under a short capitalised one is normally the rest of a
  // wrapped sentence, unless a yield line follows it: then both are one title
  // set on two lines ("Fredriks" / "böcklingsmörgås" / "4 stycken").
  if (_startsLowercase(after)) {
    return after.split(_whitespace).length <= 3 &&
        YieldLayout.isYieldLine(afterNext);
  }
  return true;
}

/// An OCR reader can capitalise the first word of a wrapped line ("…hacka
/// de" / "Soltorkade tomaterna väl."). A line that stops on a word no
/// sentence ends on still runs on, unless either side is a row of its own.
bool _runsOnIntoCapital(String a, String b) {
  if (!_danglingWord.hasMatch(a) || _terminal.hasMatch(a)) return false;
  if (_isListHeading(a) || _opensALine(b)) return false;
  if (HeadingWordLists.isPostAge(b)) return false;
  if (!stepMarker.hasMatch(a.trim()) &&
      !_holdsFinishedSentence(a) &&
      RecipeSectionDetector.looksLikeIngredient(a) &&
      RecipeSectionDetector.instructionScore(a) < 2) {
    return false;
  }
  final words = b.split(_whitespace).length;
  return words >= 3 ||
      words == 2 && b.endsWith('.') && a.trim().split(_whitespace).length >= 5;
}

/// "Knåda degen i" / "10 minuter och låt den jäsa.": a time or a temperature
/// that finishes the sentence above. A time on a line of its own ("30 min")
/// can be the page's, so the sentence has to end with it.
bool _runsOnIntoTime(String a, String b) =>
    _timeFirst.hasMatch(b) &&
    b.endsWith('.') &&
    !_terminal.hasMatch(a) &&
    !_isListHeading(a) &&
    a.trim().split(_whitespace).length >= 3 &&
    (RecipeSectionDetector.instructionScore(a) >= 1 ||
        IngredientRowJudge.opensOnVerb(a.split(_sentenceEnd).last));

final _timeFirst = RegExp(
  r'^\d+(?:\s*[-–]\s*\d+)?\s*(?:min(?:ut(?:er)?)?|tim(?:m(?:e|ar))?|sekunder|'
  r'grader|°C?)'
  '${SwedishWordBoundary.after}',
);

String _join(String line, String next) {
  final a = line.trimRight();
  final b = next.trim();
  if (_hyphenated.hasMatch(a)) {
    // "Potatis- och purjolökssoppa" keeps its hyphen; "kar-" / "damumma"
    // loses it.
    final keep = _coordinator.hasMatch(b);
    return keep ? '$a $b' : '${a.substring(0, a.length - 1)}$b';
  }
  // The reader's capital in "häll den" / "Över jästen.".
  final isTail =
      _startsUppercase(b) &&
      _danglingWord.hasMatch(a) &&
      b.split(_whitespace).length == 2;
  return '$a ${isTail ? b[0].toLowerCase() + b.substring(1) : b}';
}

/// A continuation never starts a heading (a "steg 2" row is one) or a
/// quantity row ("ca 2 dl") of its own. The quantity test here is the narrow
/// one: the detector the refusing side uses takes "37 grader" for "37 g", and
/// a step's second half is full of such numbers.
bool _opensALine(String b) {
  if (_quantityRow.hasMatch(b)) return true;
  if (_isListHeading(b)) return true;
  return false;
}

bool _isListHeading(String line) {
  final t = line.trim();
  if (t.endsWith(':')) return true;
  if (RecipeSectionDetector.isIngredientHeader(t)) return true;
  final lower = t.toLowerCase();
  if (HeadingWordLists.genericBlockMarkers.contains(lower)) return true;
  if (RecipeSectionDetector.isInstructionHeader(lower)) return true;
  return false;
}

/// A long bulleted line that stops on a word no sentence
/// ends on ("• testa topping som honungsrostade nötter eller"): a tip, not an
/// ingredient row that happens to name a food.
bool _isBulletSentence(String a) =>
    _bullet.hasMatch(a) &&
    _danglingWord.hasMatch(a) &&
    a.split(_whitespace).length >= 5;

/// "Smula jästen. Värm mjölken till 37 grader och häll den": two sentences
/// are no ingredient row, although "37 g" reads as an amount.
bool _holdsFinishedSentence(String a) =>
    _sentenceBreak.hasMatch(a) &&
    IngredientRowJudge.judge(a) != RowVerdict.ingredient;

final _sentenceEnd = RegExp(r'[.!?]\s+');
final _sentenceBreak = RegExp(r'[a-zåäö][.!?]\s+[A-ZÅÄÖÉ]');

bool _startsLowercase(String s) => _lowerFirst.hasMatch(s);
bool _startsUppercase(String s) => _upperFirst.hasMatch(s);

final _whitespace = RegExp(r'\s+');
final _lowerFirst = RegExp('^[a-zåäöé]');
final _upperFirst = RegExp('^[A-ZÅÄÖÉ]');
final _hyphenated = RegExp('[a-zA-ZåäöÅÄÖ]-\$');
final _terminal = RegExp(r'[.!?:;]\s*$');
final _stepNumber = RegExp(
  r'^(?:\d{1,2}[.):]|steg\s*\d|[0-9]️?⃣)',
  caseSensitive: false,
);
// A step marker needs the space after it, so "1.5 dl" stays a quantity.
final stepMarker = RegExp(
  r'^(?:\d{1,2}[.):]\s|steg\s*\d|[0-9]️?⃣)',
  caseSensitive: false,
);
final _hasLowercase = RegExp('[a-zåäöé]');
final _bullet = RegExp(r'^[-•*–]\s');
final _coordinator = RegExp(r'^(?:och|eller|samt)(?:\s|$)');
final _quantityRow = RegExp(
  r'^ca\.?\s+\d+(?:[,.]\d+)?\s*'
  r'(?:dl|cl|ml|l|kg|g|hg|msk|tsk|krm|st|bit|skiva|klyfta|burk|pkt|påse|port)'
  '${SwedishWordBoundary.after}',
);

// A row whose amount the reader garbled (", di torkade tranbär eller") only
// passes as an ingredient while it is short.
final _readableStart = RegExp(r'^\s*[-•*–(]?\s*[a-zåäöA-ZÅÄÖ\d½¼¾⅓⅔]');
final _openRow = RegExp(r'\s(?:eller|av|med|samt|från|utan)$');
final _purposeOnly = RegExp(
  r'^till\s+(?:stekning|servering|garnering|fritering|pensling|formen|'
  r'dekoration|utbakning)\.?$',
);
final _alternative = RegExp(r'^eller\s+[a-zåäö]');

/// Words a Swedish sentence does not end on: the line wrapped after them.
final _danglingWord = RegExp(
  r'(?:^|\s)(?:och|eller|samt|med|i|på|till|av|för|som|att|om|under|över|utan|från|vid|hos|mot|efter|innan|tills|så|en|ett|den|det|de)$',
);
