/// The text of one fixed day: what may be typed, and how it is cleaned.
/// Pure: no I/O.
library;

abstract final class FixedDayText {
  static const int maxLength = 80;

  /// Letters, digits, space, comma, full stop, hyphen and slash. Excludes
  /// control, bidi and combining characters, `:` and `@`.
  static final RegExp allowedPattern = RegExp(
    r'^[A-Za-zÅÄÖåäöÉéÜü0-9 ,.\-/]+$',
  );

  /// A dotted word ("www.x.se") would be read as an address.
  static final RegExp _dottedWord = RegExp(r'[A-Za-z0-9]\.[A-Za-z]');

  static final RegExp _spaces = RegExp(r' {2,}');

  // Dart has no NFC, so the decomposed forms of the five accented letters
  // are folded by hand.
  static const Map<String, String> _composed = {
    'å': 'å',
    'Å': 'Å',
    'ä': 'ä',
    'Ä': 'Ä',
    'ö': 'ö',
    'Ö': 'Ö',
    'é': 'é',
    'É': 'É',
    'ü': 'ü',
    'Ü': 'Ü',
  };

  static String normalize(String raw) {
    var out = raw;
    _composed.forEach((from, to) => out = out.replaceAll(from, to));
    return out.trim().replaceAll(_spaces, ' ');
  }

  static bool isValid(String text) =>
      text.isNotEmpty &&
      text.length <= maxLength &&
      allowedPattern.hasMatch(text) &&
      !_dottedWord.hasMatch(text);
}
