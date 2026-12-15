import 'package:butlery/services/llm/pii_scrubber.dart';

/// The longest page text a recipe keeps as `RecipeCore.sourceText`.
const int kMaxSourceTextChars = 20000;

// Only bounds the regex work below; far enough past the final cut that a
// match the pre-cut breaks is dropped by that cut anyway.
const int _scrubWindowChars = 40000;

// [scrubPii] takes time that grows with the square of an unbroken run's
// length. A run this long is a link or an encoded blob, not
// recipe text, so it goes before the scrub.
final RegExp _overlongRun = RegExp(r'\S{300,}');

/// [raw] page text as a recipe may keep it: personal details a third party's
/// page carries taken out with [scrubPii], then cut to [kMaxSourceTextChars]
/// UTF-16 units. Null for null or blank text.
///
/// The scrub runs before the final cut, so a detail that straddles the cut is
/// replaced whole rather than left in half.
String? captureSourceText(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final window = _cut(raw.trim(), _scrubWindowChars).replaceAll(
    _overlongRun,
    '',
  );
  final scrubbed = scrubPii(window).trim();
  if (scrubbed.isEmpty) return null;
  return _cut(scrubbed, kMaxSourceTextChars);
}

String _cut(String text, int max) {
  if (text.length <= max) return text;
  final head = text.substring(0, max);
  // A cut between the two halves of a surrogate pair leaves half a character.
  final last = head.codeUnitAt(head.length - 1);
  return last >= 0xD800 && last <= 0xDBFF
      ? head.substring(0, head.length - 1)
      : head;
}
