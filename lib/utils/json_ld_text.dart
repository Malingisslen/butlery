import 'dart:convert';

/// Decodes the text of a JSON-LD block.
///
/// Strict first. Some sites leave a raw line break inside a string, which JSON
/// forbids and which would cost the whole recipe, so a block that fails is
/// read once more with the control characters inside its strings escaped
/// (BUT-2697), and then with the quotes inside its HTML tags escaped too
/// (`"<a href="/x">"`). From the second reading on a comma before
/// a closing bracket is dropped, and brackets after the block's own end. Throws [FormatException] when that fails as well.
dynamic decodeJsonLd(String source) {
  try {
    return json.decode(source);
  } on FormatException {
    final closed = _withoutTrailingCommas(_withoutLooseEnd(source));
    try {
      return json.decode(_withControlsEscaped(closed));
    } on FormatException {
      final quoted = closed.replaceAllMapped(
        _htmlTag,
        (tag) => tag[0]!.replaceAll(_bareQuote, r'\"'),
      );
      return json.decode(_withControlsEscaped(quoted));
    }
  }
}

String _withoutLooseEnd(String source) {
  var depth = 0;
  for (final match in _stringOrBracket.allMatches(source)) {
    final mark = match[0]!;
    if (mark.startsWith('"')) continue;
    depth += mark == '{' || mark == '[' ? 1 : -1;
    if (depth > 0) continue;
    final rest = source.substring(match.end);
    return _looseEnd.hasMatch(rest) ? source.substring(0, match.end) : source;
  }
  return source;
}

String _withoutTrailingCommas(String source) => source.replaceAllMapped(
  _stringOrTrailingComma,
  (match) => match[0]!.startsWith('"') ? match[0]! : '',
);

String _withControlsEscaped(String source) => source.replaceAllMapped(
  _jsonString,
  (string) => string[0]!.replaceAllMapped(
    _controlCharacter,
    (c) => '\\u${c[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
  ),
);

final _htmlTag = RegExp(r'<[a-zA-Z][^<>]*>');
final _bareQuote = RegExp(r'(?<!\\)"');

final _jsonString = RegExp(r'"[^"\\]*(?:\\.[^"\\]*)*"', dotAll: true);
final _stringOrTrailingComma = RegExp(
  _jsonString.pattern + r'|,(?=\s*[}\]])',
  dotAll: true,
);
final _stringOrBracket = RegExp(
  _jsonString.pattern + r'|[{}\[\]]',
  dotAll: true,
);
final _looseEnd = RegExp(r'^[\s,;}\]]*$');
final _controlCharacter = RegExp(r'[\u0000-\u001F]');
