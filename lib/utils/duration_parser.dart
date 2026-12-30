/// Swedish and English duration parser for cooking-mode step timers (BUT-406).
///
/// Reads a recipe instruction line and, if it mentions a time, returns that
/// duration. Designed to tolerate the messy shapes real recipes use:
///
/// - `10 min`, `10 minuter`, `10 minut`
/// - `10-15 min` → uses the upper bound (15)
/// - `ca 20 minuter` (and other prefixes like `ungefär`, `cirka`, `i`, `låt koka i`)
/// - `1 timme`, `2 timmar`, `1 h`, `1.5 h`
/// - `30 sek`, `30 sekunder`, `30 s`
/// - BUT-604: word-number phrases — `en halvtimme`, `en halv timme`,
///   `en kvart`, `tre kvart(ar)`, `en timme`
///
/// Case-insensitive. Returns `null` when no match is found or when the parsed
/// duration falls outside `0 < x ≤ 12h` — the cooking-mode timer widget caps
/// at 2h but the parser itself rejects pathological inputs like `24 timmar`
/// to avoid surprising UX if upstream bounds change.
library;

import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// Upper bound for a legal parsed duration. Anything longer is returned as
/// `null` on the assumption that it's a recipe total, not a single step.
const Duration _maxDuration = Duration(hours: 12);

/// Reuse recipe fractions and ranges, but take the high end for timers.
/// Both boundaries include Swedish letters: "2 hål" is never two hours.
final RegExp _durationPattern = RegExp(
  '${SwedishWordBoundary.before}'
  '(${QuantityParser.amountPattern}'
  '(?:${QuantityParser.rangeSeparator}${QuantityParser.amountPattern})?)'
  r'\s*(timmar|timme|timar|tim|tmr|hours?|hrs?|h|'
  r'minuter|minut|minutes?|mins?|sekunder|sekund|sek|seconds?|secs?|s)'
  '${SwedishWordBoundary.after}',
  caseSensitive: false,
);

final _join = RegExp(r'\s+(?:(?:och|and)\s+)?', caseSensitive: false);
final _incompleteFraction = RegExp(r'/\s*$');

/// BUT-604: word-number duration phrases that carry no digits. Ordered so
/// the longer "en halv timme" wins over a bare "timme" suffix elsewhere.
/// Quarter-forms: "en kvart" = 15 min, "tre kvart"/"tre kvartar" = 45 min.
final RegExp _wordDurationPattern = RegExp(
  r'\b(en\s+halvtimme|en\s+halv\s+timme|tre\s+kvartar|tre\s+kvart|en\s+kvart|en\s+timme)\b',
  caseSensitive: false,
);

Duration? _wordPhraseToDuration(String phrase) {
  final normalized = phrase.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return switch (normalized) {
    'en halvtimme' || 'en halv timme' => const Duration(minutes: 30),
    'en kvart' => const Duration(minutes: 15),
    'tre kvart' || 'tre kvartar' => const Duration(minutes: 45),
    'en timme' => const Duration(hours: 1),
    _ => null,
  };
}

/// A parsed duration plus the character span of the phrase that produced it
/// (BUT-604) — lets UI render the phrase itself as a tappable timer chip.
class DurationMatch {
  final Duration duration;

  /// Start offset (inclusive) of the matched phrase in the source line.
  final int start;

  /// End offset (exclusive) of the matched phrase in the source line.
  final int end;

  const DurationMatch({
    required this.duration,
    required this.start,
    required this.end,
  });
}

/// Parses the first duration mention in a Swedish or English cooking instruction.
///
/// Returns `null` when:
/// - the line has no time token,
/// - the parsed value is `≤ 0`, or
/// - the parsed value exceeds [_maxDuration] (12 hours).
///
/// Examples:
/// ```dart
/// parseSwedishDuration('Låt koka i 10 min')           // 10 minutes
/// parseSwedishDuration('ca 20 minuter')               // 20 minutes
/// parseSwedishDuration('Grädda i 10-15 min')          // 15 minutes (upper)
/// parseSwedishDuration('Låt stå i 1 timme')           // 1 hour
/// parseSwedishDuration('Vila en halvtimme')           // 30 minutes (BUT-604)
/// parseSwedishDuration('Jäs en kvart')                // 15 minutes (BUT-604)
/// parseSwedishDuration('Koka i 24 timmar')            // null (out of range)
/// parseSwedishDuration('Rör ner smöret')              // null (no time)
/// ```
Duration? parseSwedishDuration(String line) =>
    parseSwedishDurationMatch(line)?.duration;

/// Span-aware variant of [parseSwedishDuration] (BUT-604): returns the first
/// duration mention together with the character range of the matched phrase,
/// so callers can render that phrase as an inline tappable chip. Same
/// null-contract as [parseSwedishDuration]. When both a numeric and a
/// word-phrase mention exist, the one appearing first in the line wins.
DurationMatch? parseSwedishDurationMatch(String line) {
  if (line.isEmpty) return null;

  final numeric = _durationPattern.firstMatch(line);
  final word = _wordDurationPattern.firstMatch(line);
  if (numeric == null && word == null) return null;

  final isWord =
      word != null && (numeric == null || word.start < numeric.start);
  final first = isWord ? word : numeric!;
  final start = first.start;
  var end = first.end;
  if (!isWord && _incompleteFraction.hasMatch(line.substring(0, start))) {
    return null;
  }

  var scale = isWord ? Duration.microsecondsPerHour : _unitScale(first[2]!);
  final initial = isWord
      ? _wordPhraseToDuration(first[1]!)
      : _numericDuration(first[1]!, scale);
  if (initial == null) return null;
  var duration = initial;

  // Only consecutive, descending units belong to the same timer. A second
  // instruction or an alternative starts its own phrase.
  while (scale > Duration.microsecondsPerSecond) {
    final join = _join.matchAsPrefix(line, end);
    if (join == null) break;
    // A fractional unit already includes the smaller unit. A bare next
    // value can belong to a different label on the same extracted line.
    // Only an explicit "och"/"and" extends such a duration.
    if (duration.inMicroseconds % scale != 0 && join[0]!.trim().isEmpty) {
      break;
    }
    final next = _durationPattern.matchAsPrefix(line, join.end);
    if (next == null) break;
    final nextScale = _unitScale(next[2]!);
    if (nextScale >= scale) break;
    final part = _numericDuration(next[1]!, nextScale);
    if (part == null) return null;
    duration += part;
    if (duration > _maxDuration) return null;
    end = next.end;
    scale = nextScale;
  }
  return DurationMatch(duration: duration, start: start, end: end);
}

Duration? _numericDuration(String amount, int scale) {
  final high = QuantityParser.readAmountRange(amount)?.high;
  if (high == null || high <= 0 || high > _maxDuration.inMicroseconds / scale) {
    return null;
  }
  final micros = (high * scale).round();
  return micros > 0 ? Duration(microseconds: micros) : null;
}

int _unitScale(String token) => switch (token[0].toLowerCase()) {
  't' || 'h' => Duration.microsecondsPerHour,
  'm' => Duration.microsecondsPerMinute,
  _ => Duration.microsecondsPerSecond,
};
