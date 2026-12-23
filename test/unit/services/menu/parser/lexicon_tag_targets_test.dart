// A wish word that points at a tag name the tagger never writes matches no
// recipe (BUT-2528).
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/tagging/config/reserved_tags.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_method.dart';
import 'package:flutter_test/flutter_test.dart';

/// The categories whose values are tag names.
const _tagCategories = [
  LexiconCategory.cuisineStems,
  LexiconCategory.formatStems,
  LexiconCategory.verbObjectMap,
  LexiconCategory.themeStems,
];

void main() {
  final lexicon = CodeLexiconProvider.lexicon;

  test('every tag a wish word points at is a tag the tagger has', () {
    final unknown = <String>[
      for (final category in _tagCategories)
        for (final entry in lexicon.of(category).entries)
          if (!ReservedTags.isReserved(entry.value))
            '${category.name}: ${entry.key} -> ${entry.value}',
    ];

    expect(unknown, isEmpty);
  });

  const dishes = {
    'pannkakor': 'Fluffiga pannkakor',
    'poke': 'Poké med lax',
    'bowl': 'Vegetarisk bowl',
    'risotto': 'Krämig risotto',
    'lasagne': 'Klassisk lasagne',
    'pytt': 'Pytt i panna',
    'biff': 'Biff med lök',
    'pannkaka': 'Ugnspannkaka',
  };

  test('a tomato and vegetable patties are not a "biff"', () {
    for (final title in ['Sallad med bifftomat', 'Morotsbiffar']) {
      expect(
        Phase1MethodCalculator.calculateDishTypeTags(title),
        isNot(contains('biff')),
        reason: title,
      );
    }
    expect(
      Phase1MethodCalculator.calculateDishTypeTags('Pannbiff med lök'),
      contains('biff'),
    );
  });

  for (final dish in dishes.entries) {
    test('the wish "${dish.key}" finds "${dish.value}"', () {
      final wanted = lexicon.of(LexiconCategory.formatStems)[dish.key];

      expect(
        Phase1MethodCalculator.calculateDishTypeTags(dish.value),
        contains(wanted),
      );
    });
  }
}
