/// Shapes guided voice-dictation transcripts (title / ingredients / steps —
/// each section is a separate recording, so the split is KNOWN, never
/// guessed) into the lines the recipe form fields take.
///
/// Pure functions, zero IO.
library;

/// Boundaries that separate spoken ingredient enumerations:
/// "två deciliter mjölk, tre ägg och en gul lök" → three lines. Split on
/// commas and standalone connectives; quantities/units stay untouched —
/// normalizing "två deciliter" → "2 dl" is the CRF/NER parser's job.
/// The comma alternative refuses digit,digit adjacency: Whisper renders
/// "en och en halv deciliter" as "1,5 dl" (Swedish decimal comma), and
/// splitting inside the number corrupts amounts (review finding #2 —
/// "1,5 dl mjölk" must never become the lines "1" + "5 dl mjölk").
final RegExp _ingredientBoundaryRe = RegExp(
  r'\s*,(?!(?<=\d,)\d)\s*(?:och\s+|samt\s+)?|\s+(?:och|samt)\s+(?=\d|en\s|ett\s|två\s|tre\s|fyra\s|fem\s|sex\s|sju\s|åtta\s|nio\s|tio\s|några\s|lite\s|(?:en\s|ett\s)?(?:halv|kvarts))',
);

/// Sentence boundaries for spoken instructions. Whisper punctuates
/// reliably; each sentence becomes an instruction line so the review
/// screen shows editable steps instead of one text wall.
final RegExp _sentenceSplitRe = RegExp(r'(?<=[.!?])\s+');

/// Splits a spoken ingredient enumeration into one-ingredient-per-line
/// text. Conservative on purpose: only splits where a boundary is followed
/// by a quantity-like token, so "salt och peppar" stays one line while
/// "tre ägg och en gul lök" splits.
List<String> splitSpokenIngredients(String transcript) {
  final cleaned = transcript.trim();
  if (cleaned.isEmpty) return const [];

  // If the speaker (or Whisper) already produced line breaks, trust them.
  if (cleaned.contains('\n')) {
    return [
      for (final line in cleaned.split('\n'))
        if (line.trim().isNotEmpty) _stripTerminalPunctuation(line.trim()),
    ];
  }

  return [
    for (final part in cleaned.split(_ingredientBoundaryRe))
      if (part.trim().isNotEmpty) _stripTerminalPunctuation(part.trim()),
  ];
}

/// A dictated dish name: Whisper ends it with a full stop that a title
/// should not carry.
String cleanSpokenTitle(String transcript) =>
    _stripTerminalPunctuation(transcript.trim());

/// Splits spoken instructions into sentence-per-line steps.
List<String> splitSpokenSteps(String transcript) {
  final cleaned = transcript.trim();
  if (cleaned.isEmpty) return const [];
  return [
    for (final s in cleaned.split(_sentenceSplitRe))
      if (s.trim().isNotEmpty) s.trim(),
  ];
}

String _stripTerminalPunctuation(String s) =>
    s.replaceAll(RegExp(r'[.!?]+$'), '').trim();
