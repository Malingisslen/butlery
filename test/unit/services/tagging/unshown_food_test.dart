import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/unshown_food.dart';
import 'package:butlery/utils/text/one_slip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  IngredientData food(String name, [Set<String> properties = const {}]) =>
      IngredientData(
        id: name,
        swedish: name,
        english: '',
        group: 'other',
        properties: properties,
      );

  final rice = food('ris');
  final butter = food('smör', {'dairy', 'lactose', 'animal-product'});
  final registry = [
    rice,
    butter,
    food('gurka'),
    food('mjöl', {'contains-gluten'}),
    food('mjölk', {'dairy', 'lactose', 'animal-product'}),
    food('räkor', {'crustacean', 'animal-product'}),
    food('jordnötssmör', {'peanut'}),
    food('jordnöt', {'peanut'}),
    food('vin', {'sulfites'}),
    food('pors', {'egg'}),
    food('filo', {'contains-gluten'}),
    food('blod', {'animal-product', 'pork'}),
    food('hö', {'animal-product'}),
    food('hönö', {'contains-gluten'}),
    food('crème av söta räkor', {'crustacean', 'milk'}),
    food('äggnudlar', {'contains-gluten', 'egg'}),
  ];

  Future<String?> unshown(String line, List<IngredientData> hits) =>
      UnshownFood.on(
        line: line,
        hits: hits,
        named: (name) async {
          expect(name, isNotEmpty);
          return [
            for (final f in registry)
              if (f.swedish == name) f,
          ];
        },
        near: (name) async => [
          for (final f in registry)
            if (f.properties.isNotEmpty && isOneSlip(name, f.swedish)) f,
        ],
      );

  test('a misspelled food the match does not hold is found', () async {
    expect(await unshown('2 msk jordnltssmör', [butter]), 'jordnltssmör');
    expect(await unshown('2 dl ris, rökor', [rice]), 'rökor');
    expect(await unshown('ris med räkro', [rice]), 'räkro');
    expect(await unshown('ris (räkkor)', [rice]), 'räkkor');
  });

  test('also written apart, or as the first part of the food read', () async {
    expect(await unshown('ägg nudlr med ris', [rice]), 'ägg nudlr');
    expect(await unshown('jordntris', [rice]), 'jordntris');
  });

  test('a name of up to four words is read as one', () async {
    expect(
      await unshown('ris, crème av söta räkor', [rice]),
      'crème av söta räkor',
    );
    expect(await unshown('ris, ä ggn udl r', [rice]), 'ä ggn udl r');
  });

  test('a first part is what stands before the food, with or without the '
      'linking s', () async {
    expect(await unshown('jordntsris', [rice]), 'jordntsris');
    expect(await unshown('jordntkex, ris', [rice]), isNull);
    // A kind of the food, not a slip of "hönö".
    expect(await unshown('hönsris', [rice]), isNull);
  });

  test('a known food nothing was read from is found', () async {
    expect(await unshown('ris, räkor', [rice]), 'räkor');
  });

  test('a registry name is that food, however near another', () async {
    expect(await unshown('smör eller mjölk', [butter]), isNull);
    expect(await unshown('smör eller mjökl', [butter]), 'mjökl');
  });

  test('a slip of what the match already holds says nothing new', () async {
    expect(await unshown('smör eller mjölkk', [butter]), isNull);
  });

  test('words that say no food are not guessed at', () async {
    for (final line in [
      '4 port ris',
      '1 kilo ris',
      'ris, 2 blad',
      'ris till räkro',
      'ris utan räkro',
      'ris, räkrofri',
      '2 dl ris, kokt',
    ]) {
      expect(await unshown(line, [rice]), isNull, reason: line);
    }
  });

  test('a word nobody knows is a food where it stands alone as one', () async {
    for (final line in ['ris, zhoug', 'ris (zhoug)', 'ris, zhoug och gurka']) {
      expect(await unshown(line, [rice]), 'zhoug', reason: line);
    }
    for (final line in [
      'ris, zhoug lagrad fint',
      'ris, gärna zhoug',
      'ris, blancherad',
      '1,5 dl ris',
    ]) {
      expect(await unshown(line, [rice]), isNull, reason: line);
    }
  });

  test('the name of the food read is not another food', () async {
    final own = food('ost vegansk');
    final cheese = food('ost', {'dairy'});
    Future<String?> read(List<IngredientData> hits) => UnshownFood.on(
      line: '100 g ost vegansk',
      hits: hits,
      named: (name) async => [if (name.startsWith('ost')) cheese],
      near: (_) async => const [],
    );
    expect(await read([own]), isNull);
    expect(await read([rice]), 'ost vegansk');
  });

  test('a short word counts, but not a short piece of a row', () async {
    expect(await unshown('ris, vjn', [rice]), 'vjn');
    expect(await unshown('ris vn', [rice]), 'vn');
    expect(await unshown('ris v n', [rice]), isNull);
    expect(await unshown('1 dl ris du kan ha', [rice]), isNull);
  });

  test('two letters nobody knows are no food', () async {
    expect(await unshown('ris, zq', [rice]), isNull);
    expect(await unshown('ris, zqx', [rice]), 'zqx');
  });

  test(
    'abbreviation periods inside parentheticals keep unknown foods',
    () async {
      expect(await unshown('ris (med ev. zhoug)', [rice]), 'zhoug');
      expect(await unshown('1.5 dl ris', [rice]), isNull);
    },
  );
}
