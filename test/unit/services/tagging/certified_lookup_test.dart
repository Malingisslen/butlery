import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/certified_lookup.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const kex = IngredientData(
    id: 'kex',
    swedish: 'kex',
    english: 'cracker',
    group: 'grain/bread',
    properties: {'gluten'},
  );
  const foods = {'kex', 'choklad'};

  IngredientLineRead row(String raw, List<String> names) => (
    raw: raw,
    names: [for (final n in names) (parsed: raw, normalized: n)],
    choice: null,
  );

  final found = IngredientLookupResult(
    matched: const [kex],
    unmatched: const ['zorka'],
    coverage: 0.5,
    lines: const [
      IngredientLine(names: ['kex'], ingredients: [kex], known: true),
      IngredientLine(names: ['zorka'], ingredients: [], known: false),
    ],
  );

  test('without rows the lookup is handed back as it is', () {
    expect(certifiedLookup(found, const [], foods), same(found));
  });

  test('a row read in full is known and counts as matched', () {
    final result = certifiedLookup(found, [
      row('kex', ['kex']),
    ], foods);
    expect(result.lines.single.known, isTrue);
    expect(result.lines.single.partialName, isNull);
    expect(result.unmatched, isEmpty);
    expect(result.coverage, 1.0);
  });

  test('a row read in part keeps what it contains and is not known', () {
    final result = certifiedLookup(found, [
      row('kexchoklad', ['kex']),
    ], foods);
    expect(result.lines.single.known, isFalse);
    expect(result.lines.single.ingredients, [kex]);
    expect(result.lines.single.partialName, 'kexchoklad');
    expect(result.unmatched, ['kexchoklad']);
    expect(result.coverage, 0.0);
  });

  test('one unread name makes the whole row unknown', () {
    final result = certifiedLookup(found, [
      row('kex', ['kex', 'zorka']),
    ], foods);
    expect(result.lines.single.known, isFalse);
    expect(result.lines.single.parts.map((p) => p.known), [true, false]);
    expect(result.unmatched, ['zorka']);
    expect(result.coverage, 0.5);
  });

  test(
    'a name the lookup never answered, and a row with none, are unknown',
    () {
      final result = certifiedLookup(found, [
        row('blomkarse', ['blomkarse']),
        row('', const []),
      ], foods);
      expect(result.lines.map((l) => l.known), [false, false]);
      expect(result.unmatched, ['blomkarse']);
      expect(result.coverage, 0.0);
    },
  );

  test('rows without any name give no coverage', () {
    final result = certifiedLookup(found, [row('', const [])], foods);
    expect(result.coverage, 0.0);
  });

  test('two rows looked up under one name are judged each by its own', () {
    final result = certifiedLookup(found, [
      row('kex', ['kex']),
      row('kexchoklad', ['kex']),
    ], foods);
    expect(result.lines.map((l) => l.known), [true, false]);
    expect(result.unmatched, ['kexchoklad']);
    expect(result.coverage, 0.5);
  });

  test('a row free of what the match is made of keeps nothing of it', () {
    const bread = IngredientData(
      id: 'kex',
      swedish: 'kex',
      english: 'cracker',
      group: 'grain/bread',
      properties: {'contains-gluten'},
    );
    final lookup = IngredientLookupResult(
      matched: const [bread],
      unmatched: const [],
      coverage: 1,
      lines: const [
        IngredientLine(names: ['kex'], ingredients: [bread], known: true),
      ],
    );
    final alone = certifiedLookup(lookup, [
      row('glutenfria kex', ['kex']),
    ], foods);
    expect(alone.lines.single.known, isFalse);
    expect(alone.matched, isEmpty);
    expect(alone.unmatched, ['kex']);
    final beside = certifiedLookup(lookup, [
      row('glutenfria kex', ['kex']),
      row('kex', ['kex']),
    ], foods);
    expect(beside.matched, [bread]);
  });

  test('a claim takes only its own part of the match, row by row', () {
    const pastry = IngredientData(
      id: 'kex',
      swedish: 'kex',
      english: 'cracker',
      group: 'grain/bread',
      properties: {'contains-gluten', 'dairy', 'egg'},
    );
    const ham = IngredientData(
      id: 'kex',
      swedish: 'kex',
      english: '',
      group: 'protein/meat',
      properties: {'dairy', 'meat', 'pork'},
    );
    IngredientLookupResult looked(IngredientData hit, List<String> rows) =>
        certifiedLookup(
          IngredientLookupResult(
            matched: [hit],
            unmatched: const [],
            coverage: 1,
            lines: [
              IngredientLine(
                names: const ['kex'],
                ingredients: [hit],
                known: true,
              ),
            ],
          ),
          [
            for (final raw in rows) row(raw, ['kex']),
          ],
          foods,
        );

    final one = looked(pastry, ['mjölkfria kex']);
    expect(one.lines.single.known, isFalse);
    expect(one.lines.single.ingredients.single.properties, {
      'contains-gluten',
      'egg',
    });
    expect(one.matched.single.properties, {'contains-gluten', 'egg'});
    expect(one.unmatched, ['kex']);

    // Each row takes a part of its own; together they keep all of it.
    final two = looked(pastry, ['mjölkfria kex', 'äggfria kex']);
    expect(two.matched.single.properties, pastry.properties);
    expect(looked(ham, ['mjölkfria kex']).matched.single.properties, {
      'meat',
      'pork',
    });
  });

  test('a name that is another food with an allergen proves nothing', () {
    const other = IngredientData(
      id: 'x',
      swedish: 'annat',
      english: '',
      group: 'other',
      properties: {'egg'},
    );
    const hit = IngredientData(
      id: 'mix',
      swedish: 'mixen',
      english: '',
      group: 'grain/flour',
      properties: {},
      searchTerms: ['kaka'],
    );
    IngredientLine read(Map<String, List<IngredientData>> owners) =>
        certifiedLookup(
          IngredientLookupResult(
            matched: const [hit],
            unmatched: const [],
            coverage: 1,
            lines: const [
              IngredientLine(names: ['kaka'], ingredients: [hit], known: true),
            ],
          ),
          [
            row('kaka', ['kaka']),
          ],
          foods,
          owners: owners,
        ).lines.single;
    expect(read(const {}).known, isTrue);
    final rivalled = read(const {
      'kaka': [hit, other],
    });
    expect(rivalled.known, isFalse);
    expect(rivalled.partialName, 'kaka');
  });

  test('a row run together keeps what it contains and is not known', () {
    const raw = '4 dl kex 2 dl zorka';
    final result = certifiedLookup(found, [
      row(raw, ['kex']),
    ], foods);
    expect(result.lines.single.known, isFalse);
    expect(result.lines.single.partialName, raw);
    expect(result.lines.single.ingredients, [kex]);
    expect(result.unmatched, contains(raw));
  });

  group('a name read in part beside another of the same row', () {
    IngredientData entry(String name) => IngredientData(
      id: name,
      swedish: name,
      english: '',
      group: 'other/condiment',
      properties: const {},
    );
    final curry = entry('curry');

    IngredientLookupResult read(IngredientData whole) {
      return certifiedLookup(
        IngredientLookupResult(
          matched: [curry, whole],
          unmatched: const [],
          coverage: 1,
          lines: [
            IngredientLine(
              names: const ['curry'],
              ingredients: [curry],
              known: true,
            ),
            IngredientLine(
              names: const ['röd currypasta'],
              ingredients: [whole],
              known: true,
            ),
          ],
        ),
        [
          row('röd currypasta', ['curry', 'röd currypasta']),
        ],
        const {'curry', 'röd currypasta'},
      );
    }

    test('is no gap when the other is the registry entry of the whole', () {
      final result = read(entry('röd currypasta'));
      expect(result.lines.single.known, isTrue);
      expect(result.lines.single.ingredients, hasLength(2));
    });

    test('is a gap when the other is read by its last word', () {
      expect(read(entry('pasta')).lines.single.known, isFalse);
    });
  });

  test('the drying of another food on the row is not the fruit\'s', () {
    const orange = IngredientData(
      id: 'orange',
      swedish: 'apelsin',
      english: 'orange',
      group: 'fruit/citrus',
      properties: {'plant-based'},
    );
    const thyme = IngredientData(
      id: 'thyme',
      swedish: 'timjan',
      english: 'thyme',
      group: 'spice/herb-dried',
      properties: {'plant-based'},
    );
    final found = IngredientLookupResult(
      matched: const [orange, thyme],
      unmatched: const [],
      coverage: 1,
      lines: const [
        IngredientLine(names: ['apelsin'], ingredients: [orange], known: true),
        IngredientLine(names: ['timjan'], ingredients: [thyme], known: true),
      ],
    );
    List<IngredientData> read(String raw, String fruit, String herb) =>
        certifiedLookup(
          found,
          [
            (
              raw: raw,
              names: [
                (parsed: fruit, normalized: 'apelsin'),
                (parsed: herb, normalized: 'timjan'),
              ],
              choice: null,
            ),
          ],
          const {'apelsin', 'timjan'},
        ).lines.single.ingredients;

    bool dried(List<IngredientData> foods) =>
        foods.any((f) => f.hasProperty(DriedFruit.property));
    expect(
      dried(read('apelsin och torkad timjan', 'apelsin', 'torkad timjan')),
      isFalse,
    );
    expect(
      dried(read('torkad apelsin och timjan', 'torkad apelsin', 'timjan')),
      isTrue,
    );
  });

  test('known compound part on the same row explains a combined part', () {
    const broth = IngredientData(
      id: 'chicken-broth',
      swedish: 'kycklingbuljong',
      english: 'chicken broth',
      group: 'other/condiment',
      properties: {'meat', 'poultry'},
    );
    const meat = IngredientData(
      id: 'meat-generic',
      swedish: 'kött',
      english: 'meat',
      group: 'protein/meat',
      properties: {'meat'},
    );
    final found = IngredientLookupResult(
      matched: const [broth, meat],
      unmatched: const [],
      coverage: 1,
      lines: const [
        IngredientLine(
          names: ['grytkött i kycklingbuljong'],
          ingredients: [broth],
          known: true,
        ),
        IngredientLine(
          names: ['kycklingbuljong'],
          ingredients: [broth],
          known: true,
        ),
        IngredientLine(names: ['grytkött'], ingredients: [meat], known: true),
        IngredientLine(
          names: ['zhoug grytkött i kycklingbuljong'],
          ingredients: [broth],
          known: true,
        ),
      ],
    );
    // `grytkött` is not verbatim in `foods`, only its head `kött` is.
    const registry = {'kycklingbuljong', 'kött'};
    IngredientLineRead partsRow(String raw, List<String> names) => (
      raw: raw,
      names: [for (final n in names) (parsed: n, normalized: n)],
      choice: null,
    );

    final knownRow = certifiedLookup(found, [
      partsRow('500 g grytkött i kycklingbuljong', [
        'grytkött i kycklingbuljong',
        'kycklingbuljong',
        'grytkött',
      ]),
    ], registry);
    expect(knownRow.lines.single.known, isTrue);

    final unknownRow = certifiedLookup(found, [
      partsRow('zhoug grytkött i kycklingbuljong', [
        'zhoug grytkött i kycklingbuljong',
        'kycklingbuljong',
        'grytkött',
      ]),
    ], registry);
    expect(unknownRow.lines.single.known, isFalse);

    // Re-judging a combined part must pass the *other* parts to DriedFruit.mark,
    // so drying on another part ("torkad timjan") is not blamed on "frukt".
    const fruit = IngredientData(
      id: 'fruit',
      swedish: 'frukt',
      english: 'fruit',
      group: 'fruit/fresh',
      properties: {'plant-based'},
    );
    const thyme = IngredientData(
      id: 'thyme',
      swedish: 'timjan',
      english: 'thyme',
      group: 'spice/herb-dried',
      properties: {'plant-based'},
    );
    final driedFound = IngredientLookupResult(
      matched: const [fruit, meat, thyme],
      unmatched: const [],
      coverage: 1,
      lines: const [
        IngredientLine(
          names: ['grytkött i frukt'],
          ingredients: [fruit],
          known: true,
        ),
        IngredientLine(names: ['frukt'], ingredients: [fruit], known: true),
        IngredientLine(names: ['grytkött'], ingredients: [meat], known: true),
        IngredientLine(
          names: ['torkad timjan'],
          ingredients: [thyme],
          known: true,
        ),
      ],
    );
    final driedOthers = certifiedLookup(
      driedFound,
      [
        (
          raw: '500 g grytkött i frukt och torkad timjan',
          names: const [
            (parsed: 'grytkött i frukt', normalized: 'grytkött i frukt'),
            (parsed: 'frukt', normalized: 'frukt'),
            (parsed: 'grytkött', normalized: 'grytkött'),
            (parsed: 'torkad timjan', normalized: 'torkad timjan'),
          ],
          choice: null,
        ),
      ],
      const {'frukt', 'kött', 'timjan'},
    );
    expect(
      driedOthers.lines.single.ingredients.any(
        (f) => f.hasProperty(DriedFruit.property),
      ),
      isFalse,
    );
  });
}
