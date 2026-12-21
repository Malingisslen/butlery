/// V-141: what "Lägg till vara" suggests while the name is typed.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/shopping/shopping_item_suggester.dart';

void main() {
  const suggester = ShoppingItemSuggester(
    pantryNames: ['Mjölk', 'Havregryn'],
    registryNames: {'mjölkchoklad', 'mjöl', 'mandelmjölk', 'gurka'},
  );

  test('the pantry comes before the registry, shortest prefix match first', () {
    expect(suggester.suggest('mj'), ['Mjölk', 'Mjöl', 'Mjölkchoklad']);
  });

  test('a later word of a name matches too, after the prefix matches', () {
    const s = ShoppingItemSuggester(
      registryNames: ['olivolja', 'extra jungfruolja'],
    );
    expect(s.suggest('jung'), ['Extra jungfruolja']);
    expect(s.suggest('ol'), ['Olivolja']);
  });

  test(
    'the typed name itself is never offered, and one letter offers none',
    () {
      expect(suggester.suggest('mjölk'), ['Mjölkchoklad']);
      expect(suggester.suggest('m'), isEmpty);
      expect(suggester.suggest('  '), isEmpty);
    },
  );

  test('within a source a prefix match beats a later-word match, and a name in '
      'both sources is offered once', () {
    const s = ShoppingItemSuggester(
      pantryNames: ['Gul lök', 'Lökpulver'],
      registryNames: ['gul lök', 'lök', 'lökring', 'rödlök', 'röd lök'],
    );
    expect(s.suggest('lö'), [
      'Lökpulver',
      'Gul lök',
      'Lök',
      'Lökring',
      'Röd lök',
    ]);
  });

  test('the list is capped', () {
    final many = ShoppingItemSuggester(
      registryNames: [for (var i = 0; i < 20; i++) 'tomat$i'],
    );
    expect(many.suggest('tom'), hasLength(5));
  });
}
