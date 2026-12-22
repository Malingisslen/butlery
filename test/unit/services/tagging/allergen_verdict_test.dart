// The one allergen answer every screen shares. Each case differs from its
// neighbour in a single variable so a regression names the rule it broke.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

TagResult _tags(
  Map<String, TriState> allergen, {
  double coverage = 1.0,
  String version = kTagGeneratorVersion,
}) => TagResult(
  tags: const {},
  allergenStatus: allergen,
  dietaryStatus: const {},
  coverage: coverage,
  generatedAt: DateTime(2026),
  generatorVersion: version,
);

Recipe _recipe({
  TagResult? tags,
  TagOverrides? overrides,
  List<EmbeddedPart>? parts,
}) => RecipeFactory.build(id: 'r1', title: 'r1')
    .copyWith(
      tagResult: tags,
      tagOverrides: overrides,
      embeddedParts: parts,
    )
    .correctedBy();

const _missingPart = [
  EmbeddedPart(
    heading: 'Sås',
    sourceTitle: 'Sås',
    status: EmbeddedPartStatus.missing,
  ),
];
const _readyPart = [
  EmbeddedPart(
    heading: 'Sås',
    sourceTitle: 'Sås',
    status: EmbeddedPartStatus.ready,
  ),
];

TagResult _dietTags(Map<String, TriState> diet) => TagResult(
  tags: const {},
  allergenStatus: const {},
  dietaryStatus: diet,
  coverage: 1.0,
  generatedAt: DateTime(2026),
  generatorVersion: kTagGeneratorVersion,
);

void main() {
  setUp(() => readRecipesAs(kViewerId));

  group('AllergenVerdict.forAllergen', () {
    test('an untagged recipe is unsettled, not free', () {
      final verdict = AllergenVerdict.forAllergen(_recipe(), 'gluten');

      expect(verdict.effective, TriState.unknown);
      expect(verdict.overridden, isFalse);
    });

    test('a fresh FREE stays free', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.free})),
        'gluten',
      );

      expect(verdict.effective, TriState.free);
    });

    test('FREE from old tagging is not trusted', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.free}, version: '1.0.0')),
        'gluten',
      );

      expect(verdict.effective, TriState.unknown);
      expect(verdict.auto, TriState.free);
    });

    test('FREE below full coverage is not trusted', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.free}, coverage: 0.9)),
        'gluten',
      );

      expect(verdict.effective, TriState.unknown);
    });

    test('CONTAINS from old tagging stays CONTAINS', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.contains}, version: '1.0.0')),
        'gluten',
      );

      expect(verdict.effective, TriState.contains);
    });

    test('an override wins over both the tagger and the staleness rule', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.free}, version: '1.0.0'),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
        ),
        'gluten',
      );

      expect(verdict.effective, TriState.contains);
      expect(verdict.overridden, isTrue);
    });
  });

  group('AllergenVerdict.trusted', () {
    test('ignores an override but keeps the staleness downgrade', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.free}, coverage: 0.5),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
        ),
        'gluten',
      );

      expect(verdict.effective, TriState.contains);
      expect(verdict.trusted, TriState.unknown);
    });

    test('a CONTAINS is trusted as found', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.contains}, coverage: 0.5),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
        ),
        'gluten',
      );

      expect(verdict.trusted, TriState.contains);
    });
  });

  group('AllergenVerdict.overrideHidesContains', () {
    test('true when the user marked ok what the tagger found', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.contains}),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
        ),
        'gluten',
      );

      expect(verdict.effective, TriState.free);
      expect(verdict.overrideHidesContains, isTrue);
    });

    test('false when the override only adds a warning', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.free}),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
        ),
        'gluten',
      );

      expect(verdict.overrideHidesContains, isFalse);
    });

    test('false without an override', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.contains})),
        'gluten',
      );

      expect(verdict.overrideHidesContains, isFalse);
    });
  });

  group('AllergenVerdict with a missing baked-in part', () {
    test('a fresh auto FREE reads UNKNOWN, effective and trusted', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.free}), parts: _missingPart),
        'gluten',
      );

      expect(verdict.effective, TriState.unknown);
      expect(verdict.trusted, TriState.unknown);
      expect(verdict.auto, TriState.free);
    });

    test('the same recipe with only a ready part still reads FREE', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(tags: _tags({'gluten': TriState.free}), parts: _readyPart),
        'gluten',
      );

      expect(verdict.effective, TriState.free);
      expect(verdict.trusted, TriState.free);
    });

    test('a manual FREE override does not win', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.unknown}),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
          parts: _missingPart,
        ),
        'gluten',
      );

      expect(verdict.effective, TriState.unknown);
      expect(verdict.overridden, isTrue);
    });

    test('a manual CONTAINS override stands', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.free}),
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
          parts: _missingPart,
        ),
        'gluten',
      );

      expect(verdict.effective, TriState.contains);
    });

    test('an auto CONTAINS stands, effective and trusted', () {
      final verdict = AllergenVerdict.forAllergen(
        _recipe(
          tags: _tags({'gluten': TriState.contains}),
          parts: _missingPart,
        ),
        'gluten',
      );

      expect(verdict.effective, TriState.contains);
      expect(verdict.trusted, TriState.contains);
    });

    test('an untagged recipe stays UNKNOWN', () {
      expect(
        AllergenVerdict.forAllergen(
          _recipe(parts: _missingPart),
          'gluten',
        ).effective,
        TriState.unknown,
      );
    });
  });

  group('AllergenVerdict.forDietary with a missing baked-in part', () {
    test('an auto FREE diet reads UNKNOWN; a ready part leaves it FREE', () {
      final tags = _dietTags({'vegetarisk': TriState.free});

      expect(
        AllergenVerdict.forDietary(
          _recipe(tags: tags, parts: _missingPart),
          'vegetarisk',
        ).effective,
        TriState.unknown,
      );
      expect(
        AllergenVerdict.forDietary(
          _recipe(tags: tags, parts: _readyPart),
          'vegetarisk',
        ).effective,
        TriState.free,
      );
    });

    test('a manual FREE diet override does not win', () {
      final verdict = AllergenVerdict.forDietary(
        _recipe(
          tags: _dietTags({'vegetarisk': TriState.contains}),
          overrides: const TagOverrides(
            dietaryOverrides: {'vegetarisk': TriState.free},
          ),
          parts: _missingPart,
        ),
        'vegetarisk',
      );

      expect(verdict.effective, TriState.unknown);
    });

    test('CONTAINS stands, from the tagger and from a person', () {
      expect(
        AllergenVerdict.forDietary(
          _recipe(
            tags: _dietTags({'vegetarisk': TriState.contains}),
            parts: _missingPart,
          ),
          'vegetarisk',
        ).effective,
        TriState.contains,
      );
      expect(
        AllergenVerdict.forDietary(
          _recipe(
            tags: _dietTags({'vegetarisk': TriState.free}),
            overrides: const TagOverrides(
              dietaryOverrides: {'vegetarisk': TriState.contains},
            ),
            parts: _missingPart,
          ),
          'vegetarisk',
        ).effective,
        TriState.contains,
      );
    });
  });
}
