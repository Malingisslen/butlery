import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/services/tagging/words_beside.dart';

/// "Plus" on a recipe row. It joins two foods ("senap plus zhoug") or asks for
/// more of the first ("smör plus lite till formen"). Only in the first case is
/// it an "och", whose second part has to be read (BUT-2773).
abstract final class PlusFood {
  static final _plus = RegExp(r'\s+plus\s+', caseSensitive: false);
  static final _parenPlus = RegExp(
    r'\(\s*(?:(?:ev\.?|eventuellt|optional)\s+)?(?:plus\s+|\+\s*)((?:[^()]|\([^()]*\))+)\)',
    caseSensitive: false,
  );
  static final _alreadyOptional = RegExp(
    r'^(?:ev\.?\s+|eventuellt\s+|optional\s+|eller\s+|or\s+)',
    caseSensitive: false,
  );
  static final _end = RegExp('[,;(]');

  /// "Plus (ev.) zhoug": the food comes after it.
  static final _inPassing = RegExp(r'^\s*\([^()]*\)');
  static final _word = RegExp('[a-zåäöéèêüñ]+');

  /// From here on the words say what the food is for.
  static const _purpose = {'till', 'för', 'att', 'for', 'to', 'vid', 'efter'};

  /// How much more, beside what [WordsBeside] and [MatchCertainty] know.
  static const _amount = {
    'några', 'någon', 'ytterligare', 'mera', 'annan', 'nypa', //
    'nypor', 'klick', 'klickar', 'skvätt', 'skvättar', 'näve', 'nävar',
    'droppe', 'droppar', 'matsked', 'matskedar', 'tesked', 'teskedar',
    'deciliter', 'par', 'vad', 'behövs', 'little', 'few', 'bit', 'some',
    'additional', 'another', 'tbsp', 'tsp', 'handful', 'splash', 'drizzle',
    'if', 'blad', 'kvist',
  };

  /// Words that say nothing beside a food but are bought as one of their own.
  static const _ownFood = {'mix', 'kulor', 'spray'};

  /// [row] with each "plus" before a named food written "och", and each
  /// parenthetical `"(plus ...)"` before a named food written `"(ev. ...)"` so
  /// added foods inside parentheses are read fail-closed.
  static String asAnd(String row) => row
      .replaceAllMapped(_parenPlus, (m) {
        final rest = m[1]!.trim();
        if (!rest.split(_end).any(namesFood)) return m[0]!;
        return _alreadyOptional.hasMatch(rest) ? '($rest)' : '(ev. $rest)';
      })
      .replaceAllMapped(
        _plus,
        (m) => namesFood(m.input.substring(m.end)) ? ' och ' : m[0]!,
      );

  /// Whether [after] names a food rather than only an amount or purpose for
  /// the row's first food.
  static bool namesFood(String after) => _word
      .allMatches(
        after.replaceFirst(_inPassing, '').split(_end).first.toLowerCase(),
      )
      .map((m) => m[0]!)
      .takeWhile((word) => !_purpose.contains(word))
      .any(
        (word) =>
            _ownFood.contains(word) ||
            !_amount.contains(word) &&
                !MatchCertainty.describes(word) &&
                !WordsBeside.sayNothing(word, afterMed: false),
      );
}
