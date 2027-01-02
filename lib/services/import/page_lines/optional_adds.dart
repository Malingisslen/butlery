import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/page_lines/step_shapes.dart';
import 'package:butlery/services/import/page_lines/step_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// Food a step says one may leave out: "toppa med parmesan om du vill" (Malin
/// 2027-01-02). "Gärna" and "om du vill" are as often about how or how much
/// ("nötter, gärna rostade"), so the word has to be about adding the food.
abstract final class OptionalAdds {
  static List<Section> sectionsIn(String text) => [
    for (final (:start, :end) in StepWords.sentencesOf(text))
      for (final s in _inSentence(text.substring(start, end)))
        (start: start + s.start, end: start + s.end),
  ];

  static Iterable<Section> _inSentence(String s) sync* {
    for (final m in _gladly.allMatches(s)) {
      final what = m.namedGroup('what').orEmpty();
      final item = s.replaceFirst(_trail, '');
      if (!StepShapes.isHarmless(what) ||
          item.length < m.end ||
          _more.hasMatch('$what ${item.substring(m.end)}')) {
        continue;
      }
      yield* _foods(StepShapes.wholeList(item, m.end, isStrict: true));
    }
    for (final m in _ifYouLikeFirst.allMatches(s)) {
      final rest = s.substring(m.end);
      final stop = _goesOn.firstMatch(rest);
      final item = s.substring(0, m.end + (stop?.start ?? rest.length));
      final (:items, :end) = StepWords.listIn(item, m.end, isStrict: true);
      if (end == item.length &&
          (stop == null || StepShapes.isKnownStep(rest.substring(stop.end)))) {
        yield* _foods(items);
      }
    }
    for (final m in _ifYouLikeLast.allMatches(s)) {
      if (StepShapes.isKnownStep(s.substring(m.end).replaceFirst(_sign, ''))) {
        yield* _before(s.substring(0, m.start));
      }
    }
  }

  /// The last food of the step [said] ends on, when the step adds foods.
  static Iterable<Section> _before(String said) sync* {
    var step = 0;
    for (final m in _goesOn.allMatches(said)) {
      if (StepShapes.opensStep(said.substring(m.end))) step = m.end;
    }
    final adds = _adds.matchAsPrefix(said, step);
    if (adds == null || _or.hasMatch(said.substring(adds.end))) return;
    var from = adds.end;
    for (final m in _goesOn.allMatches(said, adds.end)) {
      from = m.end;
    }
    final (:items, :end) = StepWords.listIn(said, from, isStrict: true);
    final last = items.lastOrNull;
    if (end == said.length && last != null && last.endsOnFood) {
      yield* _foods([last]);
    }
  }

  static List<Section> _foods(List<StepItem> items) => [
    for (final item in items)
      if (!item.isKnown) (start: item.start, end: item.end),
  ];

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _goesOn = _re(
    r'[,()/&+–]|(?<!\p{L})(?:och|samt|eller|plus|men|sedan|sen|därefter|and|or|but|then|med|with)(?!\p{L})',
  );
  static final _or = _re(r'/|(?<!\p{L})(?:eller|or)(?!\p{L})');
  static final _sign = _re(r'^[\s,)]+');

  /// "Toppa gärna med extra ost": the dish has some already.
  static final _more = _re(
    r'(?<!\p{L})(?:extra|mer|mera|mycket|rikligt|more|plenty|lots)(?!\p{L})',
  );

  /// "Före servering", "på toppen": where and when, and the food still optional.
  static final _trail = _re(
    r'\s+(?:(?:precis\s+|strax\s+|just\s+)?(?:före|innan|vid|before)\s+(?:servering(?:en)?|serving)|'
    r'på\s+toppen|ovanpå|över|on\s+top)\s*$',
  );

  static const _putsWith =
      r'toppa|garnera|dekorera|smaksätt|krydda|avsluta|pudra|top|garnish|finish|sprinkle';
  static const _putsIn =
      r'rör|vänd|blanda|häll|lägg|klicka|strö|ringla|smula|riv|hyvla|skeda|'
      r'stir|fold|sprinkle|drizzle|scatter|crumble|spoon';
  static const _where =
      r'(?:över|ovanpå|på|ner|ned|i|till|over|in|on)(?:\s+(?:i|på))?';
  static const _puts =
      '(?:(?:$_putsWith)(?:\\s+(?!med|with)\\p{L}+){0,3}?\\s+(?:med|with)|'
      '(?:$_putsIn)\\s+$_where|strö|ringla|smula|tillsätt|addera|add|sprinkle|drizzle|scatter)';

  /// "Toppa gärna med", "strö gärna över", "servera gärna med".
  static final _gladly = _re(
    r'(?<!\p{L})(?:'
    '(?:$_putsWith|servera)(?:\\s+(?!gärna|lika\\s)\\p{L}+){0,2}?\\s+gärna(?<what>(?:\\s+(?!med(?!\\p{L}))\\p{L}+){0,2}?)\\s+med|'
    '(?:$_putsIn)\\s+gärna\\s+$_where|'
    '(?:$_putsIn)\\s+$_where\\s+gärna|'
    r'(?:strö|ringla|smula|tillsätt|addera)\s+gärna)(?=\s)',
  );

  static const _ifYouLike =
      r'(?:om\s+(?:du|ni|man)\s+(?:vill|önskar)|om\s+så\s+önskas|'
      r'if\s+you\s+(?:like|want|wish)|if\s+desired)';

  static final _ifYouLikeFirst = _re(
    '^\\s*(?:(?:valfritt|optional(?:ly)?|$_ifYouLike)\\s*[:,]\\s*|'
    '$_ifYouLike\\s+(?:så\\s+)?kan\\s+du\\s+(?:även\\s+|också\\s+)?|'
    'optionally\\s+)$_puts(?=\\s)',
  );

  static final _ifYouLikeLast = _re(
    '\\s*[,(]?\\s*(?<!\\p{L})(?:$_ifYouLike|valfritt|optional)'
    r'(?=\s*(?:$|[,)]|(?:och|and)(?!\p{L})))',
  );
  static final _adds = _re(
    '\\s*(?:(?:och|sedan|sen|then|and)\\s+)?$_puts(?=\\s)',
  );
}
