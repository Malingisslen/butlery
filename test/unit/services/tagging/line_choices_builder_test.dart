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
}
