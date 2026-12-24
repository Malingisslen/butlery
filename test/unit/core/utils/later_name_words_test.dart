// BUT-2614: a friend is found by any word of their name, not only the first.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/utils/later_name_words.dart';

void main() {
  test('stores the beginnings of every word but the first', () {
    expect(LaterNameWords.prefixes('Bo Ek Dahl'), [
      'ek',
      'ek d',
      'ek da',
      'ek dah',
      'ek dahl',
      'da',
      'dah',
      'dahl',
    ]);
  });

  test('a name of one word stores nothing', () {
    expect(LaterNameWords.prefixes('Anna'), isEmpty);
    expect(LaterNameWords.prefixes(''), isEmpty);
    expect(LaterNameWords.prefixes('  '), isEmpty);
  });

  test('a hyphen starts a word, and å, ä and ö do not split one', () {
    expect(LaterNameWords.prefixes('Eva-Karin'), contains('karin'));
    expect(LaterNameWords.prefixes('Åsa Öberg'), contains('öberg'));
    expect(LaterNameWords.prefixes('Märta'), isEmpty);
    // The same letters written as a base letter and a combining mark.
    expect(LaterNameWords.prefixes('Ma\u0308rta'), isEmpty);
  });

  test('the list is bounded for a name of any length', () {
    final long = List.filled(200, 'abcdefghijklmnopqrstuvwxyz').join(' ');
    final varied = [
      for (var i = 0; i < 200; i++) 'ord${i}abcdefghij',
    ].join(' ');
    for (final name in [long, varied]) {
      final stored = LaterNameWords.prefixes(name);
      expect(stored.length, lessThanOrEqualTo(95));
      expect(stored.every((p) => p.length <= LaterNameWords.maxLength), isTrue);
    }
  });

  test('every beginning a stored name answers to is one it matches', () {
    for (final name in ['Anna Maria Svensson', 'Eva-Karin Åberg', 'Bo 🌟Ek']) {
      for (final prefix in LaterNameWords.prefixes(name)) {
        expect(LaterNameWords.searchPrefix(prefix), prefix);
        expect(LaterNameWords.matches(name, prefix), isTrue, reason: prefix);
      }
    }
  });

  test('a query longer than the stored beginnings is checked in full', () {
    const name = 'Anna Maria Magdalena Svensson';
    const query = 'maria magdalena svensson';
    final stored = LaterNameWords.prefixes(name);
    expect(stored, contains(LaterNameWords.searchPrefix(query)));
    expect(LaterNameWords.matches(name, query), isTrue);

    const other = 'maria magdalena svenberg';
    expect(stored, contains(LaterNameWords.searchPrefix(other)));
    expect(LaterNameWords.matches(name, other), isFalse);
  });

  test('a cut that lands on a space still asks for a stored beginning', () {
    const name = 'Bo Abcdefghi abcdefghi abc';
    const query = 'abcdefghi abcdefghi abc';
    expect(query[LaterNameWords.maxLength - 1], ' ', reason: 'premise');
    expect(
      LaterNameWords.prefixes(name),
      contains(LaterNameWords.searchPrefix(query)),
    );
  });

  test('the middle of a word does not match', () {
    expect(LaterNameWords.matches('Anna Svensson', 'ens'), isFalse);
    expect(LaterNameWords.matches('Anna Svensson', 'anna'), isFalse);
  });

  test('a single character asks for nothing', () {
    expect(LaterNameWords.searchPrefix('s'), isNull);
  });
}
