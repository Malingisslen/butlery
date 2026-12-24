import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/utils/text/swedish_genitive.dart';

void main() {
  test('adds an s, never an apostrophe', () {
    expect(swedishGenitive('Anna'), 'Annas');
  });

  test('a name ending in s, x or z stays as it is', () {
    for (final name in ['Lars', 'Max', 'Fritz', 'LARS']) {
      expect(swedishGenitive(name), name);
    }
  });
}
