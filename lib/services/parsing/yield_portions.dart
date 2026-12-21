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
