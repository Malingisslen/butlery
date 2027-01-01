// BUT-2483: what `LineChoicesBuilder` keeps, and that the stored result the
// production path assembles carries it. The lookups here are built by hand,
// so each test controls exactly which line is a choice and what is known.

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/tagging/config/package_check_ingredients.dart';
import 'package:butlery/services/tagging/line_choices_builder.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_base.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/tagging_test_helper.dart';

final _smor = TaggingTestHelper.ingredient('smör', 'dairy', {
  'dairy',
  'contains-lactose',
  'animal-product',
});
final _plant = [
  for (final name in ['olja', 'rapsolja', 'olivolja', 'solrosolja'])
    TaggingTestHelper.ingredient(name, 'oil', {
      'plant-based',
      'vegan-friendly',
    }),
];
final _olja = _plant.first;
const _margarin = IngredientData(
  id: 'margarine',
  swedish: 'margarin',
  english: 'margarine',
  group: 'fat',
  properties: {'plant-based', 'processed', 'vegan-friendly'},
);

IngredientLine _part(IngredientData row) =>
    IngredientLine(names: [row.swedish], ingredients: [row], known: true);

IngredientLine _unknown(String name) =>
    IngredientLine(names: [name], ingredients: const [], known: false);

/// A line as `lookupFromRaw` builds it, with its one-name parts.
IngredientLine _line(List<IngredientLine> parts, {bool choice = false}) =>
    IngredientLine(
      names: [for (final p in parts) p.names.single],
      ingredients: [for (final p in parts) ...p.ingredients],
      known: parts.every((p) => p.known),
      parts: parts,
      choice: choice
          ? [
              for (final p in parts)
                (
                  label: p.names.single,
                  names: [p.names.single],
                  written: [p.names.single],
                ),
            ]
          : null,
    );

IngredientLine _choice(List<IngredientData> rows) =>
    _line([for (final r in rows) _part(r)], choice: true);

IngredientLookupResult _lookup(List<IngredientLine> lines) {
  final names = [for (final l in lines) ...l.names];
  final unmatched = [
    for (final l in lines)
      for (final p in l.parts)
        if (!p.known) ...p.names,
  ];
  return IngredientLookupResult(
    matched: [for (final l in lines) ...l.ingredients],
    unmatched: unmatched,
    coverage: names.isEmpty
        ? 1
        : (names.length - unmatched.length) / names.length,
    lines: lines,
  );
}

List<String> _raw(int n) => [for (var i = 0; i < n; i++) 'rad $i'];

LineChoices? _build(
  List<IngredientLine> lines, {
  List<String>? rawLines,
  FirebaseTagConfig? config,
  PackageCheckPolicy policy = kPackageCheckPolicy,
}) => LineChoicesBuilder.build(
  lookup: _lookup(lines),
  rawLines: rawLines ?? _raw(lines.length),
  config: config,
  policy: policy,
);

void main() {
  group('what is kept', () {
    test('at most 10 choice lines; the 11th is judged as an ordinary line', () {
      final ten = _build([
        for (var i = 0; i < 10; i++) _choice([_smor, _olja]),
      ])!;
      expect(ten.lines.map((l) => l.index), List.generate(10, (i) => i));
      expect(ten.freeAllergens, contains('mjölk'));

      final eleven = _build([
        for (var i = 0; i < 11; i++) _choice([_smor, _olja]),
      ])!;
      expect(eleven.lines.map((l) => l.index), List.generate(10, (i) => i));
      // The 11th line, butter or oil, now counts with the rest as written.
      expect(eleven.freeAllergens, isNot(contains('mjölk')));
    });

    test('a line with 5 alternatives is judged as an ordinary line', () {
      final choices = _build([
        _choice([_smor, _olja]),
        _choice([_smor, ..._plant]),
      ])!;
      expect(choices.lines.map((l) => l.index), [0]);
      expect(choices.freeAllergens, isNot(contains('mjölk')));
    });

    test('no choice when the lookup has not one line per recipe line', () {
      final lines = [
        _choice([_smor, _olja]),
      ];
      expect(_build(lines, rawLines: _raw(1)), isNotNull);
      expect(_build(lines, rawLines: _raw(2)), isNull);
    });

    test('a diet kept FREE below full coverage is not counted free when '
        'another line is unknown', () {
      final config = FirebaseTagConfig.fromDocuments(
        allergensData: const {},
        dietaryData: {
          'schemaVersion': 1,
          'version': 1,
          'updatedBy': 'test',
          'displayOrder': ['provkost'],
          'entries': [
            {
              'key': 'provkost',
              'excludedProperties': ['dairy'],
              'requiresFullCoverage': false,
            },
          ],
        },
        cuisinesData: const {},
        propertiesData: const {},
        displayData: const {},
      );
      final known = _build([
        _choice([_smor, _olja]),
        _line([_part(_olja)]),
      ], config: config)!;
      expect(known.freeDiets, {'provkost'});

      final unknown = _build([
        _choice([_smor, _olja]),
        _line([_unknown('zorbagryn')]),
      ], config: config)!;
      expect(unknown.freeDiets, isEmpty);
    });
  });

  group('the package policy', () {
    LineAlternative margarine(PackageCheckPolicy policy) => _build([
      _choice([_smor, _margarin]),
    ], policy: policy)!.lines.single.alternatives.last;

    test('free: as the registry says, no warning', () {
      final a = margarine(PackageCheckPolicy.free);
      expect(a.allergens, isNot(contains('mjölk')));
      expect(a.checkPackage, isFalse);
    });

    test('freeCheckPackage: as the registry says, with the warning', () {
      final a = margarine(PackageCheckPolicy.freeCheckPackage);
      expect(a.allergens, isNot(contains('mjölk')));
      expect(a.checkPackage, isTrue);
    });

    test('unknown: may carry milk, so it is never picked for milk', () {
      final a = margarine(PackageCheckPolicy.unknown);
      expect(a.allergens, contains('mjölk'));
      expect(a.checkPackage, isFalse);
    });
  });

  test('withGrams keeps the parts and the choice', () {
    final line = _choice([_smor, _olja]);
    final weighed = line.withGrams(50);
    expect(weighed.grams, 50);
    expect(weighed.parts, same(line.parts));
    expect(weighed.choice, same(line.choice));
  });

  test('the result the pipeline runner assembles carries the choices', () {
    final lookup = _lookup([
      _choice([_smor, _olja]),
    ]);
    final choices = LineChoicesBuilder.build(
      lookup: lookup,
      rawLines: _raw(1),
      config: null,
    )!;
    final result = TagGenerator(firebaseConfig: null).assembleResult(
      ingredients: lookup,
      recipe: Recipe.personal(
        title: 'Prov',
        description: '',
        ingredients: _raw(1),
        instructions: const [],
        mealType: 'middag',
      ),
      phase1Result: Phase1Result(
        tags: const {},
        allergenStatus: const {},
        dietaryStatus: const {},
        lookup: lookup,
        lineChoices: choices,
      ),
      isPartial: true,
      configVersion: null,
    );
    expect(result.lineChoices, choices);
  });

  group('English and written-name verification (BUT-2795)', () {
    const soySauce = IngredientData(
      id: 'soy-sauce',
      swedish: 'soja',
      english: 'soy sauce',
      aliasesEn: ['shoyu'],
      group: 'condiment',
      properties: {'contains-gluten', 'contains-soy'},
    );
    const tamari = IngredientData(
      id: 'tamari',
      swedish: 'tamari',
      english: 'tamari',
      aliasesEn: ['tamari soy sauce'],
      group: 'condiment',
      properties: {'contains-soy', 'vegan-friendly'},
    );
    const blueberry = IngredientData(
      id: 'blueberry',
      swedish: 'blåbär',
      english: 'blueberry',
      group: 'fruit',
      properties: {'vegan-friendly'},
    );
    const tomato = IngredientData(
      id: 'tomato',
      swedish: 'tomat',
      english: 'tomato',
      group: 'vegetable',
      properties: {'vegan-friendly'},
    );
    const almond = IngredientData(
      id: 'almond',
      swedish: 'mandel',
      english: 'almond',
      group: 'nut',
      properties: {'contains-tree-nuts'},
    );
    const cress = IngredientData(
      id: 'cress',
      swedish: 'krasse',
      english: 'cress',
      group: 'herb',
      properties: {'vegan-friendly'},
    );
    const pyRow = IngredientData(
      id: 'py',
      swedish: 'py',
      english: 'py',
      group: 'other',
      properties: {'vegan-friendly'},
    );
    const toRow = IngredientData(
      id: 'to',
      swedish: 'to',
      english: 'to',
      group: 'other',
      properties: {'vegan-friendly'},
    );
    const gaRow = IngredientData(
      id: 'ga',
      swedish: 'ga',
      english: 'ga',
      group: 'other',
      properties: {'vegan-friendly'},
    );
    const cresRow = IngredientData(
      id: 'cres',
      swedish: 'cres',
      english: 'cres',
      group: 'other',
      properties: {'vegan-friendly'},
    );

    IngredientLine customChoice(
      List<(String written, IngredientData row)> alts,
    ) {
      final parts = [
        for (final (written, row) in alts)
          IngredientLine(names: [written], ingredients: [row], known: true),
      ];
      return IngredientLine(
        names: [for (final (w, _) in alts) w],
        ingredients: [for (final (_, r) in alts) r],
        known: true,
        parts: parts,
        choice: [
          for (final (w, _) in alts) (label: w, names: [w], written: [w]),
        ],
      );
    }

    bool secondKnown(List<(String written, IngredientData row)> alts) =>
        _build([customChoice(alts)])!.lines.single.alternatives[1].known;

    bool firstKnown(List<(String written, IngredientData row)> alts) =>
        _build([customChoice(alts)])!.lines.single.alternatives[0].known;

    test('rejects an alternative whose written text does not name its row', () {
      expect(secondKnown([('smör', _smor), ('hemlig sås', _olja)]), isFalse);
      expect(firstKnown([('smör', _smor), ('hemlig sås', _olja)]), isTrue);
    });

    test(
      'matches English names, aliasesEn, and redundant gluten-free on GF foods',
      () {
        expect(
          secondKnown([('soy sauce', soySauce), ('tamari', tamari)]),
          isTrue,
        );
        expect(
          firstKnown([('soy sauce', soySauce), ('tamari', tamari)]),
          isTrue,
        );
        expect(
          firstKnown([('shoyu', soySauce), ('tamari soy sauce', tamari)]),
          isTrue,
        );
        expect(
          secondKnown([('shoyu', soySauce), ('tamari soy sauce', tamari)]),
          isTrue,
        );
        expect(
          secondKnown([
            ('soy sauce', soySauce),
            ('gluten-free tamari', tamari),
          ]),
          isTrue,
        );
        // A shared gluten-free claim must not turn a different food into tamari.
        expect(
          secondKnown([('soy sauce', soySauce), ('gluten-free miso', tamari)]),
          isFalse,
        );
        // Never strip "gluten-free" when the matched row carries gluten.
        expect(
          firstKnown([('gluten-free soy sauce', soySauce), ('tamari', tamari)]),
          isFalse,
        );
      },
    );

    test(
      'English plural stemming handles -ies, -oes, -s and guards short/ss words',
      () {
        // Positive plural matches.
        expect(
          secondKnown([('smör', _smor), ('blueberries', blueberry)]),
          isTrue,
        );
        expect(secondKnown([('smör', _smor), ('tomatoes', tomato)]), isTrue);
        expect(secondKnown([('smör', _smor), ('almonds', almond)]), isTrue);
        expect(secondKnown([('smör', _smor), ('cress', cress)]), isTrue);

        // Length and -ss guards: 4-char "-ies"/"-oes", 3-char "-s", and "-ss"
        // must not stem down to unrelated roots.
        expect(secondKnown([('smör', _smor), ('pies', pyRow)]), isFalse);
        expect(secondKnown([('smör', _smor), ('toes', toRow)]), isFalse);
        expect(secondKnown([('smör', _smor), ('gas', gaRow)]), isFalse);
        expect(secondKnown([('smör', _smor), ('cress', cresRow)]), isFalse);
      },
    );
  });
}
