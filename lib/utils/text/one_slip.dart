/// Whether one slip of the keys turns [a] into [b]: a letter added, dropped,
/// changed, or swapped with the one beside it. The same word is no slip.
bool isOneSlip(String a, String b) {
  if (a.length > b.length) return isOneSlip(b, a);
  if (b.length - a.length > 1) return false;
  // Compared from both ends rather than cut up: a registry lookup asks this
  // of every name of about the same length.
  var start = 0;
  while (start < a.length && a.codeUnitAt(start) == b.codeUnitAt(start)) {
    start++;
  }
  var end = 0;
  while (end < a.length - start &&
      a.codeUnitAt(a.length - 1 - end) == b.codeUnitAt(b.length - 1 - end)) {
    end++;
  }
  final left = a.length - start - end;
  if (a.length < b.length) return left == 0;
  return left == 1 ||
      left == 2 && a[start] == b[start + 1] && a[start + 1] == b[start];
}
