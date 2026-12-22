/// The words for what is in a food, "innehåller" and "spår av" among them.
abstract final class PostFoodContains {
  static const contains =
      r'inn?eh[åa]ll?(?:er|a|ande|it)?|contain(?:s|ed|ing)?';
  static const trace =
      r'spår|traces?|förekomm(?:a|er)|kontakt\s+med|contact\s+with|'
      r'cross[\s-]?contaminat\p{L}*|korskontaminer\p{L}*|'
      r'(?:facility|factory|equipment|kitchen)\s+(?:that|which|where|handling|'
      r'processing|used|shared|with)|'
      r'(?:anläggning|fabrik|lokal|kök)\p{L}*\s+(?:som|där)';

  static final _verb = RegExp('^(?:$contains)\$');

  static bool isVerb(String word) => _verb.hasMatch(word);

  static final _amount = RegExp(
    '(?<!\\p{L})(?:'
    '(?<maybe>(?:kan|may|might|could|can)\\s+(?:\\p{L}+\\s+){0,2}?)?'
    '(?:$contains)|'
    '(?<trace>$trace))(?!\\p{L})',
    unicode: true,
    caseSensitive: false,
  );
  static final _english = RegExp(
    r'contain|trace|contact|contam|facility|factory|equipment|kitchen',
    caseSensitive: false,
  );

  /// The note for a food at [at] in [text]: nothing, or that there may be
  /// traces.
  static String noteAt(String text, int at) {
    final last = _amount
        .allMatches(text)
        .where((m) => m.start <= at)
        .lastOrNull;
    if (last == null ||
        (last.namedGroup('maybe') ?? last.namedGroup('trace')) == null) {
      return '';
    }
    return _english.hasMatch(last.group(0)!) ? ' (traces)' : ' (spår)';
  }
}
