import 'package:butlery/utils/text/one_slip.dart';

/// Whether [word] is [name] with one slip of the keys that thumbs or Swedish
/// spelling make, and not another form of the word: "fredga" is "fredag",
/// "äpplen" is no slip of "äpple".
bool isLikelySlip(String word, String name) =>
    isOneSlip(word, name) && _isLikely(word, name);

/// Whether the two hold the same letters in another order.
bool isSwappedSlip(String word, String name) {
  if (word.length != name.length) return false;
  final letters = word.split('')..sort();
  return letters.join() == (name.split('')..sort()).join();
}

bool _isLikely(String word, String name) {
  var at = 0;
  while (at < word.length && at < name.length && word[at] == name[at]) {
    at++;
  }
  if (word.length > name.length) return _isExtra(word, at);
  if (word.length < name.length) {
    // "grönsallad" is as right as "grön sallad".
    return at < word.length && !' -'.contains(name[at]);
  }
  final rest = at + 1;
  if (word.substring(rest) != name.substring(rest)) return true; // Swapped.
  if (rest == word.length && _endings.contains(word[at])) {
    return name[at] == 'é';
  }
  return _isBeside(word[at], name[at]) || _soundsAs(word[at], name[at]);
}

/// A letter that slipped in is the one before it again, or a key beside a
/// neighbour in the word.
bool _isExtra(String word, int at) {
  final letter = word[at];
  if (at == word.length - 1) {
    return letter == word[at - 1] ||
        !_endings.contains(letter) && _isBeside(letter, word[at - 1]);
  }
  return at > 0 &&
          (letter == word[at - 1] || _isBeside(letter, word[at - 1])) ||
      _isBeside(letter, word[at + 1]);
}

/// The letters Swedish words are inflected with: "äpplen" is no slip.
const _endings = 'aenrst';

const _rows = ['qwertyuiopå', 'asdfghjklöä', 'zxcvbnm'];

bool _isBeside(String a, String b) {
  final (rowA, colA) = _place(a);
  final (rowB, colB) = _place(b);
  if (rowA < 0 || rowB < 0) return false;
  // Each row sits half a key to the right of the one above.
  final across = (colA + rowA * 0.5 - colB - rowB * 0.5).abs();
  return (rowA - rowB).abs() <= 1 && across <= 1;
}

(int, int) _place(String letter) {
  for (var row = 0; row < _rows.length; row++) {
    final column = _rows[row].indexOf(letter);
    if (column >= 0) return (row, column);
  }
  return (-1, -1);
}

bool _soundsAs(String a, String b) =>
    _sounds.any((letters) => letters.contains(a) && letters.contains(b));

const _sounds = [
  'ck', 'cs', 'sz', 'ij', 'iy', 'yu', 'gj', 'vw', 'oå', 'eä', 'aåä', 'oö', //
  'eé',
];
