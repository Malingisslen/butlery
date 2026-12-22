/// A word in lower case, or one sign, and where it ends in the line.
typedef PostFoodToken = ({String word, int end});

/// Splits a line of a post into words, and tells which of them say that a food
/// is not there: "glutenfri", "nut free", "utan", "doesn't".
abstract final class PostFoodTokens {
  /// [row] without the foods it says are not there: "glutenfri pasta" is
  /// "pasta", "pasta utan ägg" too.
  static String withoutFreeOf(String row) {
    final tokens = of(row);
    final free = freeOf(tokens);
    final kept = StringBuffer();
    var denied = false;
    var end = 0;
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (_clauseEnd.contains(t.word)) denied = false;
      if (isNo(tokens, i) || isNot(t.word)) denied = true;
      if (!denied && !free.contains(i)) {
        kept.write(row.substring(end, t.end));
      } else {
        kept.write(' ');
      }
      end = t.end;
    }
    return kept.toString().trim();
  }

  static final _token = RegExp(
    // Not what only changes the sign before it, as in most typed emoji.
    r"\p{L}+(?:['’\-]\p{L}+)*-?|"
    r'[^\s\p{L}\p{M}\p{Cf}\u{1F3FB}-\u{1F3FF}]',
    unicode: true,
  );

  static List<PostFoodToken> of(String text) => [
    for (final m in _token.allMatches(text))
      (
        word: switch (m.group(0)!) {
          '❓' || '❔' || '？' || '⁉' || '⁇' || '‽' => '?',
          '：' => ':',
          final word => word.toLowerCase().replaceAll('’', "'"),
        },
        end: m.end,
      ),
  ];

  static const _clauseEnd = {',', ';', '(', ')', '/', '.', '!', '?'};

  static final _freeWord = RegExp(
    r'^\p{L}[\p{L}\-]*?-?(?:fri(?:a|tt)?|free)$',
    unicode: true,
  );
  static final freeEnding = RegExp(r'-?(?:fri(?:a|tt)?|free)$');
  static const _and = {'och', 'eller', 'samt', 'and', 'or', '&', '/', ','};

  /// The tokens that name a food only to say that it is not there:
  /// "glutenfri", "nut free", and "mjölk-" in "mjölk- och glutenfri".
  static Set<int> freeOf(List<PostFoodToken> tokens) {
    final free = <int>{};
    for (var i = 0; i < tokens.length; i++) {
      final word = tokens[i].word;
      if (word == 'free') {
        final next = i + 1 < tokens.length ? tokens[i + 1].word : '';
        if (i == 0 || const {'from', 'of', 'range'}.contains(next)) continue;
        if (_clauseEnd.contains(tokens[i - 1].word)) continue;
        free.addAll([i - 1, i]);
      } else if (_freeWord.hasMatch(word) &&
          !const {'fri', 'fria', 'fritt'}.contains(word)) {
        free.add(i);
      } else {
        continue;
      }
      var j = free.contains(i - 1) ? i - 2 : i - 1;
      while (j >= 1 &&
          _and.contains(tokens[j].word) &&
          tokens[j - 1].word.endsWith('-')) {
        free.addAll([j - 1, j]);
        j -= 2;
      }
    }
    return free;
  }

  static const _no = {
    'inga', 'ingen', 'inget', 'utan', 'varken', 'no', 'zero', 'none', //
    'without', 'neither', 'nor', 'nothing', 'ingenting',
  };

  /// "No" as an exclamation, or in a name for how something is made.
  static const _notAfterNo = {
    'bake', 'knead', 'cook', 'churn', 'problem', 'contains', //
  };

  static bool isNo(List<PostFoodToken> tokens, int i) {
    final word = tokens[i].word;
    final next = i + 1 < tokens.length ? tokens[i + 1].word : '';
    return switch (word) {
      'fri' || 'fria' || 'fritt' => next == 'från',
      'free' => next == 'from' || next == 'of',
      'no' => !_clauseEnd.contains(next) && !_notAfterNo.contains(next),
      'utan' => next != 'att' && next != 'problem',
      _ => _no.contains(word),
    };
  }

  static final _shortNot = RegExp(
    r"^(?:\p{L}+n't|(?:do|does|did|is|are|was|were|wo|ca|should|would|could|has|have|ai)nt|cannot)$",
    unicode: true,
  );

  static bool isNot(String word) =>
      const {'inte', 'ej', 'icke', 'aldrig', 'not', 'never'}.contains(word) ||
      _shortNot.hasMatch(word);
}
