/// V-141: what "Lägg till vara" suggests while the name is typed.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/shopping/shopping_item_suggester.dart';

List<String> _names(List<ShoppingSuggestion> found) => [
  for (final s in found) s.name,
];

void main() {
  const suggester = ShoppingItemSuggester(
    pantryNames: ['Mjölk', 'Havregryn'],
    registryNames: {'mjölkchoklad', 'mjöl', 'mandelmjölk', 'gurka'},
  );

  test('the pantry comes before the registry, shortest prefix match first', () {
    expect(_names(suggester.suggest('mj')), ['Mjölk', 'Mjöl', 'Mjölkchoklad']);
  });

  test('a later word of a name matches too, after the prefix matches', () {
    const s = ShoppingItemSuggester(
      registryNames: ['olivolja', 'extra jungfruolja'],
    );
    expect(_names(s.suggest('jung')), ['Extra jungfruolja']);
    expect(_names(s.suggest('ol')), ['Olivolja']);
  });

  test(
    'the typed name itself is never offered, and one letter offers none',
    () {
      expect(_names(suggester.suggest('mjölk')), ['Mjölkchoklad']);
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
    expect(_names(s.suggest('lö')), [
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

  test('each own name says why it is offered, a registry name does not', () {
    // Wednesday 23 December 2026: the week began Monday the 21st.
    withClock(Clock.fixed(DateTime(2026, 12, 23, 12)), () {
      final s = ShoppingItemSuggester(
        pantryNames: const ['Mjöl', 'Mjölmix'],
        boughtItems: [
          (name: 'Mjölmix', at: DateTime(2026, 12, 22)),
          (name: 'Mjölk', at: DateTime(2026, 12, 14)),
          (name: 'Mjölk', at: DateTime(2026, 11, 2)),
          (name: 'Mjukost', at: DateTime(2026, 12, 13, 23, 59)),
          (name: 'Mjukglass', at: DateTime(2026, 12, 21)),
          (name: 'Mjukbröd', at: null),
          // The newer purchase listed last.
          (name: 'Mjukpapper', at: DateTime(2026, 11, 2)),
          (name: 'Mjukpapper', at: DateTime(2026, 12, 22)),
        ],
        registryNames: const ['mjölkchoklad'],
      );
      expect(
        {for (final f in s.suggest('mj', limit: 10)) f.name: f.reason},
        {
          'Mjöl': SuggestionReason.inPantry,
          'Mjölmix': SuggestionReason.inPantry,
          'Mjölk': SuggestionReason.boughtLastWeek,
          'Mjukost': SuggestionReason.boughtEarlier,
          'Mjukglass': SuggestionReason.boughtThisWeek,
          'Mjukbröd': SuggestionReason.boughtEarlier,
          'Mjukpapper': SuggestionReason.boughtThisWeek,
          'Mjölkchoklad': null,
        },
      );
    });
  });
}
