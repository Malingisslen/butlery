/// The portion count a recipe's yield text names, or null when it names none.
///
/// A count of pieces ("26 stycken", "10 – 12 st") is a yield, not portions:
/// reading it as portions makes a whole batch look like one serving.
int? portionsFromYield(Object? yield_, {int max = 1000}) {
  if (yield_ == null) return null;
  if (yield_ is num) {
    final n = yield_.toInt();
    return n > 0 && n <= max ? n : null;
  }
  final text = yield_.toString().trim();
  final match = _firstNumber.firstMatch(text);
  if (match == null) return null;
  if (_pieces.hasMatch(text)) return null;
  final n = int.tryParse(match.group(0)!);
  return n != null && n > 0 && n <= max ? n : null;
}

final RegExp _firstNumber = RegExp(r'\d+');

// The unit must end at a word boundary, so "stora" is not a count of "st".
final RegExp _pieces = RegExp(
  r'\d\s*(?:[–-]\s*\d+\s*)?(?:st|styck|stycken|bitar|pcs|pieces)(?![a-zåäö])',
  caseSensitive: false,
);

/// The servings a free text states ("4 portioner", "för 6 personer"), or null
/// when it states none. "4-5 portioner" reads as the range's lower bound.
int? portionsInText(String text) {
  final lower = text.toLowerCase();
  for (final pattern in _statedPortions) {
    final match = pattern.firstMatch(lower);
    if (match != null) return int.tryParse(match.group(1)!);
  }
  return null;
}

const _range = r'(\d+)(?:\s*[-–]\s*\d+)?';
// "2 persiljekvistar" is an ingredient, not two servings.
const _persons = r'pers(?:on(?:er)?|\.)?(?![a-zåäö])';
final _statedPortions = [
  RegExp('portioner?\\s*:\\s*$_range'),
  RegExp('servings?\\s*:\\s*$_range'),
  RegExp('$_range\\s*port(?:ion[a-zåäö]*)?(?![a-zåäö])'),
  // A unit after the number, so a shop offer ("betala för 2") is not a yield.
  RegExp('för\\s*$_range\\s*(?:$_persons|port)'),
  RegExp('$_range\\s*$_persons'),
];
