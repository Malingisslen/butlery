import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// The headings a recipe pasted on one line is cut at, and the marks and
/// amounts that say a list stands beside them.
abstract final class RunOnHeadings {
  static RegExp _re(String s, {bool cs = false}) =>
      RunTogetherSigns.signOf(s, cs: cs);

  static const emojiMark =
      r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}]';
  static const hardMark = '•●▪◦‣⁃∙■□▢►▶▸';

  static const listWord =
      '(?:ingredienser(?: och mängder)?|ingredients(?: list)?|'
      '(?:det )?du behöver|det här behövs|what you need|'
      'you(?:.ll| will)? need)';
  static final _listHead = _re(
    '(?<![\\p{L}#])$listWord\\s*(?:\\([^)]*\\)\\s*)?'
    '(?:(?:for|till|för) [^:\\d]{1,30}|för \\d+[^:]{1,20})?:',
  );
  static final _bareListHead = _re(
    r'(?<![\p{L}#])(?:Ingredienser|INGREDIENSER|Ingredients|INGREDIENTS|'
    r'Du behöver|DU BEHÖVER)(?:\s*\([^)]*\))?'
    '(?=\\s+(?:[\\d${RunTogetherSigns.frac}$hardMark*–-]|$emojiMark))',
    cs: true,
  );

  /// "Tillagning: 30 min" is the recipe's time.
  static const _notATime = r'(?!\s*:\s*(?:ca\.?\s*)?\d+[\d\s–-]*(?:min|tim|h))';
  static final methodHead = _re(
    r'(?<![\p{L}#])(?:gör\s+så\s?här|(?:så|så\s?här)\s+gör\s+(?:du|ni|jag)|'
    r'instruktion(?:er|en)?|tillredning|tillagning|tillvägagångssätt|metod|'
    r'instructions?|method|directions?|preparation|how to make(?: it)?)'
    '$_notATime\\s*:',
  );
  static final bareMethodHead = _re(
    r'(?<![\p{L}#])(?:[Gg]ör\s+[Ss]å\s?[Hh]är|GÖR SÅ\s?HÄR|'
    r'(?:Så\s?här|Så) gör (?:du|ni|jag)(?=\s)|'
    r'(?:Instruktioner|INSTRUKTIONER|Tillredning|TILLREDNING|Tillagning|'
    r'TILLAGNING|Instructions|INSTRUCTIONS|Method|METHOD|Directions|'
    r'DIRECTIONS)(?=\s+(?:\d{1,2}[.)]|\p{Lu}|'
    '$emojiMark'
    r')))(?!\p{L})\.?',
    cs: true,
  );

  /// "1. Vispa ihop": where the method starts when no heading says so.
  static final _firstStep = _re(
    r'(?<=[\s.)])1[.)]\s*(?=\p{Lu}\p{Ll}|\p{Lu}\s)|(?<![\p{L}#])(?:Steg|Step) 1(?!\d)',
    cs: true,
  );

  /// The headings on [line] that part a list from what stands around it.
  static List<({int start, int end, bool method})> of(String line) {
    final methods = _found(line, [methodHead, bareMethodHead]);
    final lists = [
      for (final m in _found(line, [_listHead, _bareListHead]))
        // "Blanda alla ingredienser: ..." without amounts is a sentence.
        if (mayBeList(line.substring(m.end)) ||
            opensUpper.hasMatch(m[0]!) && methods.any((s) => s.start > m.end))
          m,
    ];
    final heads = [
      for (final m in lists) (start: m.start, end: m.end, method: false),
      for (final m in methods) (start: m.start, end: m.end, method: true),
    ]..sort((a, b) => a.start - b.start);
    if (lists.isEmpty || methods.any((m) => m.start > lists.last.end)) {
      return heads;
    }
    // A list opening on "1. Mjölk" is numbered itself.
    final from = lists.last.end;
    for (final m in _firstStep.allMatches(line, from)) {
      if (!mayBeList(line.substring(from, m.start))) continue;
      heads.add((start: m.start, end: m.start, method: true));
      break;
    }
    return heads;
  }

  static List<RegExpMatch> _found(String line, List<RegExp> signs) {
    final found = <RegExpMatch>[];
    for (final sign in signs) {
      for (final m in sign.allMatches(line)) {
        if (found.every((f) => m.end <= f.start || m.start >= f.end)) {
          found.add(m);
        }
      }
    }
    return found;
  }

  static final opensUpper = _re(r'^\p{Lu}', cs: true);
  static final anyAmount = _re(
    '(?<![\\d.,/\\p{L}])(?:\\d|[${RunTogetherSigns.frac}])[^%°]{0,40}?\\p{L}{2}',
  );
  static final hardMarks = RegExp('[$hardMark]');

  static bool mayBeList(String text) =>
      anyAmount.hasMatch(text) || hardMarks.hasMatch(text);

  static final hardSeparator = _re(
    '\\s*[$hardMark]\uFE0F?\\s*',
  );
  static final emojiSeparator = _re(
    '\\s*(?:$emojiMark[\uFE0F\u200D\u{1F3FB}-\u{1F3FF}]*\\s*)+',
  );

  /// Signs that stand between rows, and inside them too ("2 - 3 dl", "smör /
  /// olja"), so each has to be what the list is written with.
  static final softSeparators = [
    ..._sureSoft,
    _re(r'(?:^|(?<!\d)\s+)[–-]\s*(?=\S)'),
    _re(r'\s*;\s+'),
    _re(r'\s+/\s+|(?<=[\p{L})])/(?=\d)'),
    comma,
  ];
  static final comma = _re(
    '\\s*,\\s+(?=(?:ca\\.?\\s+)?[\\d${RunTogetherSigns.frac}])',
  );

  /// Those of [softSeparators] that part things and nothing else.
  static final _sureSoft = [
    _re(r'(?:^|\s+)[*·]\s*'),
    _re(r'\s*\|\s*'),
  ];
  static bool onlyParts(RegExp sign) => _sureSoft.contains(sign);
}
