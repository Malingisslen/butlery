/// BUT-2609: a list of ingredients is a whole answer only when nothing in the
/// post could be a step. The texts are invented.
library;

import 'package:butlery/services/import/post_text/step_traces.dart';
import 'package:flutter_test/flutter_test.dart';

const _list = 'Lax med ris\n600 g lax\n3 dl ris\n1 citron';

void main() {
  for (final (name, text) in [
    ('a list alone', _list),
    (
      'a time inside the parentheses of a row',
      '600 g färs\n9 lasagneplattor (koktid 20 minuter)',
    ),
    (
      'a phrase about the method in the long talk over the list',
      'I filmen får ni se hur du gör, steg för steg, i vårt lilla kök\n$_list',
    ),
  ]) {
    test('$name holds no step', () {
      expect(StepTraces.mayBeIn(text), isFalse);
    });
  }

  for (final (name, text) in [
    ('a step sentence after the list', '$_list\nStek laxen i smör.'),
    ('a numbered step', '$_list\n1. Laxen i ugnen'),
    ('a time after the list', '$_list\nUgnen i 20 min'),
    (
      'a long line of talk after the list',
      '$_list\nMin mormor brukade alltid göra den här till jul',
    ),
    ('a short line that opens on a cooking verb', '$_list\nGarnera fint'),
    ('a text without amounts', 'Lax med ris\nlax\nris\ncitron'),
  ]) {
    test('$name may hold a step', () {
      expect(StepTraces.mayBeIn(text), isTrue);
    });
  }
}
