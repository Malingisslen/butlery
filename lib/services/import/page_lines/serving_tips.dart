import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/page_lines/step_shapes.dart';
import 'package:butlery/services/import/page_lines/step_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// What a recipe is eaten with and does not hold: "servera med bröd", "passar
/// till fisk" (Malin 2027-01-01). Food the step puts on the dish or serves it
/// in is no tip, and whatever this is unsure of is none either.
abstract final class ServingTips {
  /// The foods of the tips in [text]. [next] is the text after it, since
  /// "Strö över." can be about the tip before it, and [title] the recipe's.
  static List<Section> sectionsIn(
    String text, {
    String next = '',
    String title = '',
  }) {
    final sentences = StepWords.sentencesOf(text);
    final said = [
      for (final s in sentences) text.substring(s.start, s.end),
      for (final s in StepWords.sentencesOf(next))
        next.substring(s.start, s.end),
    ];
    return [
      for (final (i, (:start, end: _)) in sentences.indexed)
        if (_inSentence(said[i], title).toList() case final foods
            when foods.isNotEmpty && !StepShapes.putOnAfter(said.skip(i + 1)))
          for (final s in foods) (start: start + s.start, end: start + s.end),
    ];
  }

  static Iterable<Section> _inSentence(String s, String title) sync* {
    for (final m in _opens.allMatches(s)) {
      if (StepShapes.isHarmless(m.namedGroup('gap').orEmpty(), title: title) &&
          StepShapes.isKnownLead(s.substring(0, m.start))) {
        yield* _foods(StepShapes.wholeList(s, m.end));
      }
    }
    for (final m in _closes.allMatches(s)) {
      final from = _serves.firstMatch(s)?.end ?? 0;
      if (from > m.start || m.namedGroup('tail') != null && from == 0) continue;
      final head = s.substring(0, m.start);
      final (:items, :end) = StepWords.listIn(head, from);
      final rest = s.substring(m.end);
      if (end == head.length &&
          (StepShapes.isHarmless(rest, title: title) ||
              _comma.matchAsPrefix(rest) != null &&
                  StepShapes.isKnownStep(rest.replaceFirst(_comma, '')))) {
        yield* _foods(items);
      }
    }
  }

  static Iterable<Section> _foods(List<StepItem> items) => [
    for (final item in items)
      if (!item.isKnown && !item.isMeasured) (start: item.start, end: item.end),
  ];

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _comma = _re(r'\s*(?:,|(?:och|and)(?!\p{L}))\s*');

  static const _well =
      r'(?:bra|fint|perfekt|utmärkt|även|också|lika|väldigt|mycket|särskilt|'
      r'jättebra|gott|bäst|really|very|perfectly|well|great|nicely|'
      r'beautifully|wonderfully)';
  static const _with =
      r'(?:(?:tillsammans|ihop)\s+med|med|till|(?:together\s+|along\s+)?with|'
      r'alongside)';

  /// "Blir godare med grädde" is about what to put in.
  static const _asItIs =
      r'(?<!(?<!\p{L})(?:bli|blir|blev|smakar|becomes?|tastes?|gets?|makes?)\s+(?:\p{L}+\s+){0,3})';

  static final _serves = _re(
    r'^\s*(?:servera[s]?|serve)(?:\s+(?:gärna|också|även|then))?(?=\s)',
  );

  static final _opens = _re(
    r'(?<!\p{L})(?:'
    r'(?:servera(?:s|d|t|r|de)?|server(?:as|at|ad)|served?|serves|serving|'
    r'ät(?:er|s|a|as)?|njut|avnjut(?:a|e?s)?|enjoy(?:ed)?|eat(?:en)?)'
    r'(?<gap>(?:\s+med\s+fördel)?(?:\s+(?:till|for|to)\s+\d+(?:\s*[–-]\s*\d+)?\s+(?:personer|pers|portioner|people))?'
    '(?:\\s+(?!$_with(?!\\p{L}))\\p{L}+){0,6}?)\\s+$_with|'
    '(?:passar|goes|go|pairs?)(?:\\s+$_well){0,3}\\s+$_with|'
    r'works\s+(?:really\s+|very\s+)?(?:well|great|beautifully)\s+with|'
    r'accompan(?:y|ied)(?:\s+(?:it|this))?\s+(?:with|by)|'
    r'\p{L}*gott\s+till|goda\s+till|perfekta?\s+till|bra\s+till|'
    '$_asItIs(?:gott|goda?|jättegott|perfekta?|lovely|delicious|great|good|nice|perfect)\\s+(?:med|with|alongside)|'
    r'som\s+(?:\p{L}+\s+)?tillbehör\s+till|'
    r'as\s+an?\s+(?:\p{L}+\s+)?(?:side|accompaniment)(?:\s+dish)?\s+(?:to|for|with)|'
    r'(?<=^\s*)till\s+(?:\p{L}+\s+){1,2}serveras(?:\s+(?:gärna|även|också))?|'
    r'(?:tillbehör|serveringsförslag|serveringstips|serving\s+(?:suggestions?|tips?))\s*(?::|är(?!\p{L}))|'
    r'(?:great|good|nice|perfect)\s+sides?\s+(?:is|are))(?=\s)',
  );

  static final _closes = _re(
    '\\s+(?:(?:är|smakar|blir)\\s+(?:$_well\\s+)?(?:gott|goda?|bra)\\s+(?:till|bredvid)|'
    '(?:är|is)\\s+(?:ett|a)\\s+\\p{L}+\\s+(?:tillbehör|side)|'
    'passar\\s+(?:$_well\\s+){0,3}(?:att\\s+servera\\s+)?(?:till|därtill|bredvid)|'
    '(?:is|are)\\s+(?:$_well\\s+){0,2}good\\s+with\\s+(?:it|this|them)|'
    '(?:is|are)\\s+(?:$_well\\s+){1,2}to\\s+serve\\s+with\\s+(?:it|this|them)|'
    'goes?\\s+(?:$_well\\s+){0,2}with\\s+(?:it|this|them)|'
    r'(?<tail>till|därtill|alongside)(?=\s*(?:$|[,)]))|'
    r'(?:bredvid|vid\s+sidan(?:\s+(?:av|om))?|on\s+the\s+side)(?=\s*(?:$|[,)]|(?:gör|är|makes|is|are)(?!\p{L}))))(?!\p{L})',
  );
}
