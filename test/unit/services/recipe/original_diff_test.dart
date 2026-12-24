import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/original_diff.dart';
import 'package:flutter_test/flutter_test.dart';

Recipe _recipe({
  String title = 'Köttbullar',
  String description = 'God.',
  List<String> ingredients = const [],
  List<RecipeIngredient>? structured,
  List<String> steps = const [],
  List<String>? stepSections,
  int? portions = 4,
  int? minutes = 30,
  List<EmbeddedPart>? parts,
}) {
  final base = Recipe.personal(
    title: title,
    description: description,
    ingredients: structured == null
        ? ingredients
        : [for (final e in structured) e.raw],
    instructions: steps,
    mealType: 'Middag',
    createdBy: 'me',
    portions: portions,
    timeMinutes: minutes,
    imageUrls: const ['egen.jpg'],
    personalTagIds: const ['tag'],
    rating: 5,
    structuredIngredients: structured,
  );
  return base.copyWith(
    instructionSections: stepSections,
    embeddedParts: parts,
  );
}

RecipeIngredient _in(String? section, String raw) =>
    RecipeIngredient(name: raw, raw: raw, section: section);

List<String> _texts(OriginalDiff diff, DifferenceKind kind) => [
  for (final d in diff.differences)
    if (d.kind == kind) d.original,
];

Set<OriginalDifference> _missing(OriginalDiff diff) => {
  for (final d in diff.differences)
    if (d.kind == DifferenceKind.missing) d,
};

void main() {
  group('what counts as a difference', () {
    test('two equal recipes have none', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['2 dl mjölk'], steps: ['Rör.']),
        _recipe(ingredients: ['2 dl mjölk'], steps: ['Rör.']),
      );
      expect(diff.isEmpty, isTrue);
    });

    test('case, halves, dashes, word order and a full stop are no '
        'difference', () {
      final diff = OriginalDiff.between(
        _recipe(
          title: 'köttbullar',
          ingredients: ['½ dl Grädde', '2–3 ägg', 'mjölk, 2 dl'],
          steps: ['Rör om'],
        ),
        _recipe(
          ingredients: ['0,5 dl grädde', '2-3 ägg', '2 dl mjölk'],
          steps: ['Rör om.'],
        ),
      );
      expect(diff.differences.map((d) => d.original), isEmpty);
    });

    test('another amount of the same food is different, a food that is not '
        'there is missing', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['800 g köttfärs', '1 ägg']),
        _recipe(ingredients: ['500 g köttfärs', '1 ägg', '1 krm peppar']),
      );
      expect(_texts(diff, DifferenceKind.different), ['500 g köttfärs']);
      expect(diff.differences.first.mine, '800 g köttfärs');
      expect(_texts(diff, DifferenceKind.missing), ['1 krm peppar']);
    });

    test('a food swapped where it stood is different, never missing, so the '
        'swap is not undone unasked', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['1 ägg', '2 dl havredryck', '1 tsk salt']),
        _recipe(ingredients: ['1 ägg', '2 dl grädde', '1 tsk salt']),
      );
      expect(_missing(diff), isEmpty);
      expect(diff.differences.single.mine, '2 dl havredryck');
    });

    test('a food of the user\'s own is not paired with one of another '
        'measure in its place', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['1 ägg', '1 burk kokosmjölk', '1 tsk salt']),
        _recipe(
          ingredients: ['1 ägg', '2 dl grädde', '1 msk smör', '1 tsk salt'],
        ),
      );
      expect(_texts(diff, DifferenceKind.missing), [
        '2 dl grädde',
        '1 msk smör',
      ]);
    });

    test('two rows of the same food are paired one to one', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['1 dl socker', '2 dl mjöl']),
        _recipe(ingredients: ['1 dl socker', '2 dl mjöl', '1 dl socker']),
      );
      expect(diff.differences.single.kind, DifferenceKind.missing);
      expect(diff.differences.single.originalIndex, 2);
    });

    test('a shared describing word does not make two foods the same', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['1 dl riven ost', '1 dl mjölk']),
        _recipe(ingredients: ['1 dl mjölk', '2 ägg', '1 msk riven citron']),
      );
      expect(_texts(diff, DifferenceKind.missing), [
        '2 ägg',
        '1 msk riven citron',
      ]);
    });

    test('rows only the owner has are not listed', () {
      final diff = OriginalDiff.between(
        _recipe(ingredients: ['1 ägg', '1 nypa kärlek'], steps: ['A', 'Egen']),
        _recipe(ingredients: ['1 ägg'], steps: ['A']),
      );
      expect(diff.isEmpty, isTrue);
    });

    test('a step the owner has inside a longer one is not missing', () {
      final diff = OriginalDiff.between(
        _recipe(steps: ['Hacka löken. Stek den mjuk i smör. Servera.']),
        _recipe(steps: ['Hacka löken.', 'Stek den mjuk i smör.', 'Servera.']),
      );
      expect(diff.isEmpty, isTrue);
    });

    test('a reworded step is different', () {
      final diff = OriginalDiff.between(
        _recipe(steps: ['Stek bullarna i smör i 12 minuter.']),
        _recipe(steps: ['Stek bullarna i smör i 10 minuter.']),
      );
      expect(diff.differences.single.kind, DifferenceKind.different);
    });

    test('portions and time are missing without a number and different with '
        'another, and an original without them says nothing', () {
      expect(
        OriginalDiff.between(
          _recipe(portions: null, minutes: 45),
          _recipe(),
        ).differences.map((d) => (d.kind, d.field, d.original, d.mine)),
        [
          (DifferenceKind.missing, DifferenceField.portions, '4', null),
          (DifferenceKind.different, DifferenceField.time, '30', '45'),
        ],
      );
      expect(
        OriginalDiff.between(
          _recipe(),
          _recipe(portions: null, minutes: null),
        ).isEmpty,
        isTrue,
      );
    });

    test('a description of the owner\'s own is left alone', () {
      expect(
        OriginalDiff.between(
          _recipe(description: 'Mormors.'),
          _recipe(description: 'Sajtens text.'),
        ).isEmpty,
        isTrue,
      );
      expect(
        OriginalDiff.between(
          _recipe(description: ''),
          _recipe(description: 'Sajtens text.'),
        ).differences.single.field,
        DifferenceField.description,
      );
    });
  });

  group('the recipe with its differences in place', () {
    test('keeps every row of the owner\'s own and puts what is missing where '
        'the original has it', () {
      final diff = OriginalDiff.between(
        _recipe(
          structured: [
            _in('Bullar', '800 g färs'),
            _in('Bullar', '1 nypa kärlek'),
          ],
          steps: ['Rör.', 'Servera.'],
        ),
        _recipe(
          structured: [_in('Bullar', '500 g färs'), _in('Bullar', '1 ägg')],
          steps: ['Rör.', 'Stek i smör.', 'Servera.'],
        ),
      );
      final rows = diff.ingredientRows;
      expect(
        [for (final r in rows) (r.section, r.text, r.difference?.original)],
        containsAll([
          ('Bullar', '800 g färs', '500 g färs'),
          ('Bullar', '1 nypa kärlek', null),
          ('Bullar', '1 ägg', '1 ägg'),
        ]),
      );
      expect(rows, hasLength(3));
      expect(
        [
          for (final r in diff.stepRows)
            (r.mineIndex, r.text, r.difference?.kind),
        ],
        [
          (0, 'Rör.', null),
          (null, 'Stek i smör.', DifferenceKind.missing),
          (1, 'Servera.', null),
        ],
      );
    });

    test('lists every difference exactly once', () {
      final diff = OriginalDiff.between(
        _recipe(
          portions: null,
          ingredients: ['800 g färs', '1 dl socker'],
          steps: ['Rör.'],
        ),
        _recipe(
          title: 'Annat',
          ingredients: ['500 g färs', '2 ägg', '1 dl socker', '1 dl socker'],
          steps: ['Rör.', 'Stek i smör.'],
        ),
      );
      expect([
        ...diff.fieldDifferences,
        for (final r in diff.ingredientRows) ?r.difference,
        for (final r in diff.stepRows) ?r.difference,
      ], unorderedEquals(diff.differences));
    });
  });

  group('apply', () {
    test('nothing chosen gives the same content', () {
      final mine = _recipe(ingredients: ['800 g färs'], steps: ['Stek.']);
      final diff = OriginalDiff.between(
        mine,
        _recipe(title: 'X', ingredients: ['500 g färs', '1 ägg']),
      );
      expect(RecipeContent.of(mine).matches(diff.apply({})), isTrue);
    });

    test('taking what is missing leaves every row of the owner\'s own', () {
      final mine = _recipe(
        ingredients: ['800 g köttfärs', '2 dl havredryck', '1 nypa kärlek'],
        steps: ['Blanda allt noga.', 'Vila en stund.'],
      );
      final diff = OriginalDiff.between(
        mine,
        _recipe(
          ingredients: ['500 g köttfärs', '1 ägg', '1 lök', '1 tsk salt'],
          steps: ['Blanda allt.', 'Stek i smör.', 'Servera genast.'],
        ),
      );
      final result = diff.apply(_missing(diff));
      expect(result.ingredients, containsAllInOrder(mine.ingredients));
      expect(result.instructions, containsAllInOrder(mine.instructions));
      expect(result.title, mine.title);
    });

    test('a missing row lands after the row it follows in the original, in '
        'the owner\'s own section', () {
      final diff = OriginalDiff.between(
        _recipe(
          structured: [
            _in('Bullar', '500 g färs'),
            _in('Min sås', '1 msk soja'),
            _in('Min sås', '2 dl grädde'),
          ],
        ),
        _recipe(
          structured: [
            _in('Bullar', '500 g färs'),
            _in('Bullar', '1 ägg'),
            _in('Sås', '2 dl grädde'),
            _in('Sås', '1 tsk socker'),
          ],
        ),
      );
      final result = diff.apply(_missing(diff));
      expect(
        [for (final e in result.structuredIngredients) (e.section, e.raw)],
        [
          ('Bullar', '500 g färs'),
          ('Bullar', '1 ägg'),
          ('Min sås', '1 msk soja'),
          ('Min sås', '2 dl grädde'),
          ('Min sås', '1 tsk socker'),
        ],
      );
    });

    test('a whole new section goes last with its heading', () {
      final diff = OriginalDiff.between(
        _recipe(structured: [_in(null, '500 g färs')]),
        _recipe(
          structured: [
            _in(null, '500 g färs'),
            _in('Sås', '2 dl grädde'),
            _in('Sås', '1 msk soja'),
          ],
        ),
      );
      final result = diff.apply(_missing(diff));
      expect(
        [for (final e in result.structuredIngredients) (e.section, e.raw)],
        [(null, '500 g färs'), ('Sås', '2 dl grädde'), ('Sås', '1 msk soja')],
      );
    });

    test('a row taken over replaces the owner\'s in its place and section', () {
      final diff = OriginalDiff.between(
        _recipe(
          structured: [_in('Bullar', '800 g färs'), _in('Bullar', '1 ägg')],
        ),
        _recipe(structured: [_in(null, '500 g färs'), _in(null, '1 ägg')]),
      );
      final result = diff.apply(diff.differences.toSet());
      expect(result.ingredients, ['500 g färs', '1 ägg']);
      expect(result.structuredIngredients.first.section, 'Bullar');
    });

    test('step headings follow the steps', () {
      final diff = OriginalDiff.between(
        _recipe(steps: ['Rör.', 'Koka.'], stepSections: ['Deg', 'Sås']),
        _recipe(
          steps: ['Rör.', 'Jäs i en timme.', 'Koka.'],
          stepSections: ['Deg', 'Deg', 'Sås'],
        ),
      );
      final result = diff.apply(_missing(diff));
      expect(result.instructions, ['Rör.', 'Jäs i en timme.', 'Koka.']);
      expect(result.core.alignedInstructionSections, ['Deg', 'Deg', 'Sås']);
    });

    test('rows of a baked-in recipe are neither compared nor written '
        'beside', () {
      final mine = _recipe(
        structured: [_in(null, '400 g pasta'), _in('Tomatsås', '1 tsk salt')],
        parts: const [
          EmbeddedPart(
            heading: 'Tomatsås',
            sourceTitle: 'Tomatsås',
            status: EmbeddedPartStatus.ready,
          ),
        ],
      );
      final diff = OriginalDiff.between(
        mine,
        _recipe(
          structured: [_in(null, '400 g pasta'), _in('Tomatsås', '2 tsk salt')],
        ),
      );
      final result = diff.apply(diff.differences.toSet());
      expect(
        [for (final e in result.structuredIngredients) (e.section, e.raw)],
        [
          (null, '400 g pasta'),
          ('Tomatsås', '1 tsk salt'),
          (null, '2 tsk salt'),
        ],
      );
    });

    test('pictures, tags and rating stay', () {
      final mine = _recipe(ingredients: ['1 ägg']);
      final diff = OriginalDiff.between(
        mine,
        _recipe(title: 'Annat', ingredients: ['2 ägg', '1 lök']),
      );
      final result = diff.apply(diff.differences.toSet());
      expect(result.title, 'Annat');
      expect(result.id, mine.id);
      expect(result.imageUrls, mine.imageUrls);
      expect(result.personalTagIds, mine.personalTagIds);
      expect(result.rating, mine.rating);
    });
  });

  group('Ångra', () {
    test('gives exactly the same content back and keeps what was saved '
        'since', () {
      final mine = _recipe(
        structured: [_in('Bullar', '800 g färs')],
        steps: ['Rör.'],
        stepSections: ['Deg'],
        portions: null,
      );
      final diff = OriginalDiff.between(
        mine,
        _recipe(
          title: 'Annat',
          ingredients: ['500 g färs', '1 ägg'],
          steps: ['Rör.', 'Stek i smör.'],
        ),
      );
      final updated = diff.apply(diff.differences.toSet());
      expect(RecipeContent.of(mine).matches(updated), isFalse);

      final undone = RecipeContent.of(
        mine,
      ).restoreOn(updated.copyWith(rating: 2.0));
      expect(RecipeContent.of(mine).matches(undone), isTrue);
      expect(undone.core.portions, isNull);
      expect(undone.structuredIngredients.single.section, 'Bullar');
      expect(undone.core.instructionSections, ['Deg']);
      expect(undone.rating, 2.0);
    });

    test('the yield is put back when taken portions are undone', () {
      final mine = _recipe(portions: null).copyWith(yieldText: '20 bullar');
      final updated = mine.copyWith(portions: 10);
      final content = RecipeContent.of(mine);
      expect(content.matches(mine.copyWith(yieldText: '1 kaka')), isFalse);
      final undone = content.restoreOn(updated);
      expect(undone.core.portions, isNull);
      expect(undone.yieldText, '20 bullar');
    });

    test('a moved heading counts as changed, a new registry id does not', () {
      final content = RecipeContent.of(
        _recipe(structured: [_in('Deg', '1 ägg')]),
      );
      expect(
        content.matches(_recipe(structured: [_in('Sås', '1 ägg')])),
        isFalse,
      );
      expect(
        content.matches(
          _recipe(structured: [_in('Deg', '1 ägg').withIngredientId('agg')]),
        ),
        isTrue,
      );
    });

    group('sees an edit of one single thing:', () {
      Recipe base() => _recipe(
        structured: [_in('Deg', '1 ägg')],
        steps: ['Rör.'],
        stepSections: ['Deg'],
      );
      final edits = <String, Recipe Function(Recipe)>{
        'the title': (r) => r.copyWith(title: 'Annat'),
        'the description': (r) => r.copyWith(description: 'Bäst.'),
        'the portions': (r) => r.copyWith(portions: 6),
        'the time': (r) => r.copyWith(timeMinutes: 45),
        'an ingredient': (r) => _recipe(
          structured: [_in('Deg', '2 ägg')],
          steps: ['Rör.'],
          stepSections: ['Deg'],
        ),
        'an ingredient heading': (r) => _recipe(
          structured: [_in('Sås', '1 ägg')],
          steps: ['Rör.'],
          stepSections: ['Deg'],
        ),
        'a step': (r) => r.copyWith(instructions: ['Vispa.']),
        'a step heading': (r) => r.copyWith(instructionSections: ['Sås']),
      };
      for (final MapEntry(key: what, value: edit) in edits.entries) {
        test(what, () {
          final before = RecipeContent.of(base());
          expect(before.matches(base()), isTrue);
          final edited = edit(base());
          expect(before.matches(edited), isFalse);

          // Put back, read off the fields themselves.
          final back = before.restoreOn(edited);
          expect(back.title, 'Köttbullar');
          expect(back.description, 'God.');
          expect(back.core.portions, 4);
          expect(back.core.timeMinutes, 30);
          expect(back.ingredients, ['1 ägg']);
          expect(back.structuredIngredients.single.section, 'Deg');
          expect(back.instructions, ['Rör.']);
          expect(back.core.instructionSections, ['Deg']);
        });
      }
    });
  });
}
