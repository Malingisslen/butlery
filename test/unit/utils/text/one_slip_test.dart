import 'package:butlery/utils/text/one_slip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one letter changed, dropped, added or swapped is one slip', () {
    for (final typed in ['rakor', 'rkor', 'räkkor', 'räkro', 'äkor', 'räko']) {
      expect(isOneSlip(typed, 'räkor'), isTrue, reason: typed);
      expect(isOneSlip('räkor', typed), isTrue, reason: typed);
    }
  });

  test('the word itself and two slips are not', () {
    for (final typed in ['räkor', 'rakro', 'korär', 'räk', 'räkorna', '']) {
      expect(isOneSlip(typed, 'räkor'), isFalse, reason: typed);
      expect(isOneSlip('räkor', typed), isFalse, reason: typed);
    }
  });
}
