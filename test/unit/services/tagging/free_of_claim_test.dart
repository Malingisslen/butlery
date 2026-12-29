import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/free_of_claim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  IngredientData food(String name, Set<String> properties) => IngredientData(
    id: name,
    swedish: name,
    english: '',
    group: 'other',
    properties: properties,
  );
  final milk = food('mjölk', {'dairy'});
  final egg = food('ägg', {'egg'});
  final sausage = food('korv', {'meat'});
  final cheese = food('ost', {'dairy'});
  final pasta = food('pasta', {'contains-gluten'});
  final eel = food('ål', {'fish'});
  final sauce = food('sås', {'soy'});

  for (final (line, name, hit, drops) in [
    ('2 dl vegansk mjölk', 'mjölk', milk, true),
    ('växtbaserad mjölk', 'mjölk', milk, true),
    ('växtmjölk', 'mjölk', milk, true),
    ('plant-based milk', 'milk', milk, true),
    ('dairy-free milk', 'milk', milk, true),
    ('non-dairy milk', 'milk', milk, true),
    for (final claim in [
      'vegan',
      'plant',
      'plantbased',
      'plantbaserad',
      'plantbaserat',
      'vegetabilisk',
      'vegetabiliskt',
      'nondairy',
      'dairyfree',
      'dairy free',
      'milk-free',
      'milkless',
      'mejerifri',
      'mejerifria',
      'mjölkproteinfri',
    ])
      ('$claim mjölk', 'mjölk', milk, true),
    ('plantmjölk', 'mjölk', milk, true),
    ('veg milk', 'milk', milk, true),
    ('veggie korv', 'korv', sausage, true),
    ('köttfri korv', 'korv', sausage, true),
    ('meat-free korv', 'korv', sausage, true),
    ('eggfree ägg', 'ägg', egg, true),
    ('eggless ägg', 'ägg', egg, true),
    ('gf pasta', 'pasta', pasta, true),
    ('glutenfree pasta', 'pasta', pasta, true),
    ('soy-free sås', 'sås', sauce, true),
    ('egg free-range ägg', 'ägg', egg, false),
    ('vegansk ost - mjölk', 'mjölk', milk, false),
    ('mjölkfri ost', 'ost', cheese, true),
    ('vegetarisk korv', 'korv', sausage, true),
    ('äggfria ägg', 'ägg', egg, true),
    ('glutenfri pasta', 'pasta', pasta, true),
    ('sojafri sås', 'sås', sauce, true),
    // Lactose-free milk still holds milk protein.
    ('laktosfri mjölk', 'mjölk', milk, false),
    // A claim about something else than what the match is made of.
    ('vegetarisk ost', 'ost', cheese, false),
    ('glutenfri korv', 'korv', sausage, false),
    ('vegansk pasta', 'pasta', pasta, false),
    // A claim covers the food after it, in its own phrase.
    ('mjölk, vegansk', 'mjölk', milk, false),
    ('mjölk vegansk', 'mjölk', milk, false),
    ('vegansk ost och mjölk', 'mjölk', milk, false),
    ('mjölk eller vegansk mjölk', 'mjölk', milk, false),
    ('vegansk ost alt. mjölk', 'mjölk', milk, false),
    ('vegansk ost alternativt mjölk', 'mjölk', milk, false),
    ('vegansk ost el. mjölk', 'mjölk', milk, false),
    ('vegansk ost t.ex. mjölk', 'mjölk', milk, false),
    ('vegansk ost till exempel mjölk', 'mjölk', milk, false),
    ('vegansk ost plus mjölk', 'mjölk', milk, false),
    ('vegansk ost ev. mjölk', 'mjölk', milk, false),
    ('vegansk ost i mjölk', 'mjölk', milk, false),
    ('vegansk ost & mjölk', 'mjölk', milk, false),
    ('vegansk ost – mjölk', 'mjölk', milk, false),
    ('vegansk ost annars mjölk', 'mjölk', milk, false),
    ('vegansk ost helst mjölk', 'mjölk', milk, false),
    ('vegansk mjölk eller mjölk', 'mjölk', milk, false),
    // Two letters are too few to find in a line.
    ('vegansk ål', 'ål', eel, false),
    // The line does not name the match, so the claim is not about it.
    ('vegansk zorka', 'mjölk', milk, false),
    // Each ingredient of a run-together row is judged by itself.
    ('2 dl vegansk grädde 3 dl mjölk', 'mjölk', milk, false),
    ('3 dl mjölk 2 dl vegansk mjölk', 'mjölk', milk, false),
    ('3 dl olja 2 dl vegansk mjölk', 'mjölk', milk, true),
    ('vegokorv', 'korv', sausage, true),
    ('vegomjölk', 'mjölk', milk, true),
  ]) {
    test('"$line" ${drops ? 'drops' : 'keeps'} $name', () {
      expect(
        FreeOfClaim.ruledOut(line, name, hit),
        drops ? hit.properties : isEmpty,
      );
    });
  }

  group('a claim takes only what it rules out', () {
    for (final (line, properties, gone) in [
      (
        'mjölkfri rätt',
        {'dairy', 'contains-lactose', 'contains-gluten'},
        {'dairy', 'contains-lactose'},
      ),
      ('mjölkfri rätt', {'dairy', 'animal-product'}, null),
      ('mjölkfri rätt', {'dairy', 'animal-product', 'meat'}, {'dairy'}),
      ('äggfri rätt', {'egg', 'animal-product', 'dairy'}, {'egg'}),
      (
        'vegansk rätt',
        {'egg', 'animal-product', 'pork', 'mustard'},
        {'egg', 'animal-product', 'pork'},
      ),
      (
        'vegetarisk rätt',
        {'meat', 'animal-product', 'egg'},
        {'meat'},
      ),
    ]) {
      test('"$line" of $properties', () {
        final hit = food('rätt', properties);
        expect(
          FreeOfClaim.ruledOut(line, 'rätt', hit),
          gone ?? properties,
        );
      });
    }

    test('two claims on one food take what both rule out', () {
      final hit = food('rätt', {'dairy', 'egg'});
      expect(
        FreeOfClaim.ruledOut('vegansk rätt eller mjölkfri rätt', 'rätt', hit),
        {'dairy'},
      );
    });
  });

  group('a food without what the match holds leaves the line open', () {
    for (final (line, hit, open) in [
      ('mjölk eller vegansk mjölk', milk, true),
      ('mjölk, vegansk', milk, true),
      ('vegansk ål', eel, true),
      ('sås utan mjölk', milk, true),
      ('mjölk fri från mjölk', milk, true),
      ('sauce free of milk', milk, true),
      ('sauce without egg', egg, true),
      ('milk of choice', milk, true),
      ('milk of your choice', milk, true),
      ('any kind of milk', milk, true),
      ('your favorite milk', milk, true),
      ('valfri mjölk', milk, true),
      ('mjölk, valfri sort', milk, true),
      ('milk of your preference', milk, true),
      ('milk to your liking', milk, false),
      ('milk you like', milk, true),
      ('milk you prefer', milk, true),
      ('preferred milk', milk, true),
      ('milk, any type', milk, true),
      ('milk (dairy or plant)', milk, true),
      ('milk alternative', milk, true),
      ('milk or alternatives', milk, true),
      ('mjölk eller mjölkersättning', milk, true),
      ('mjölk eller växtalternativ', milk, true),
      ('egg replacer', egg, true),
      ('any milk', milk, true),
      ('milk or other milk', milk, true),
      ('milk or another milk', milk, true),
      ('almond milk or whatever milk you have', milk, true),
      ('korv of choice', sausage, false),
      ('egg substitute', egg, true),
      ('mjölk (valfritt)', milk, false),
      ('valfri mjölkfri pasta', pasta, false),
      ('mjölk', milk, false),
      ('laktosfri mjölk', milk, false),
      ('vegetarisk ost', cheese, false),
      ('vegansk pasta', pasta, false),
    ]) {
      test('"$line": $open', () {
        expect(FreeOfClaim.leavesOpen(line, hit), open);
      });
    }
  });

  test("the claim in the registry's own name rules nothing out", () {
    const own = IngredientData(
      id: 'k',
      swedish: 'vegetarisk korv',
      english: 'vegetarian sausage',
      group: 'other',
      properties: {'egg', 'dairy', 'animal-product', 'meat'},
      aliasesSv: ['växtkorv'],
      aliasesEn: ['vegan sausage'],
    );
    for (final line in [
      '3 växtkorvar',
      '2 vegan sausages',
      'vegetarisk korv',
    ]) {
      expect(FreeOfClaim.ruledOut(line, 'korv', own), isEmpty, reason: line);
      expect(FreeOfClaim.ruledOut(line, 'sausage', own), isEmpty, reason: line);
      expect(FreeOfClaim.leavesOpen(line, own), isFalse, reason: line);
    }
    expect(FreeOfClaim.ruledOut('vegansk korv', 'korv', own), own.properties);
    const canned = IngredientData(
      id: 'm',
      swedish: 'vegansk makrill på burk',
      english: '',
      group: 'other',
      properties: {'fish'},
    );
    const line = '1 vegansk makrill på burk';
    expect(FreeOfClaim.ruledOut(line, 'makrill', canned), isEmpty);
    expect(FreeOfClaim.leavesOpen(line, canned), isFalse);
  });

  group('plant-based brands', () {
    const yoghurt = IngredientData(
      id: 'yoghurt',
      swedish: 'yoghurt',
      english: 'yogurt',
      group: 'protein/dairy',
      properties: {'dairy', 'contains-lactose', 'animal-product'},
    );
    const lightMargarine = IngredientData(
      id: 'light-margarine',
      swedish: 'lättmargarin',
      english: 'light margarine',
      group: 'fat/solid',
      properties: {'dairy'},
      aliasesSv: ['margarin'],
    );
    const rum = IngredientData(
      id: 'rom',
      swedish: 'rom',
      english: 'rum',
      group: 'other/beverage',
      properties: {'contains-alcohol'},
    );

    test(
      'drop animal properties across leading, trailing, aside, and multi-part forms',
      () {
        expect(FreeOfClaim.ruledOut('2 dl alpro mjölk', 'alpro mjölk', milk), {
          'dairy',
        });
        expect(FreeOfClaim.ruledOut('2 dl mjölk alpro', 'mjölk', milk), {
          'dairy',
        });
        expect(FreeOfClaim.ruledOut('2 dl mjölk (alpro)', 'mjölk', milk), {
          'dairy',
        });
        expect(FreeOfClaim.ruledOut('2 dl mjölk (från alpro)', 'mjölk', milk), {
          'dairy',
        });
        expect(
          FreeOfClaim.ruledOut(
            '2 dl alpro yoghurt med mandel',
            'alpro yoghurt med mandel',
            yoghurt,
          ),
          yoghurt.properties,
        );
        expect(
          FreeOfClaim.ruledOut(
            '2 dl violife ost med mandel',
            'violife ost med mandel',
            cheese,
          ),
          {'dairy'},
        );
      },
    );

    test(
      'keep dairy on negated brands, alternatives, and non-brand light margarine',
      () {
        expect(
          FreeOfClaim.ruledOut('2 dl mjölk utan alpro', 'mjölk', milk),
          isEmpty,
        );
        expect(
          FreeOfClaim.ruledOut('2 dl mjölk eller alpro mjölk', 'mjölk', milk),
          isEmpty,
        );
        expect(
          FreeOfClaim.ruledOut(
            '50 g växtmargarin 40%',
            'lättmargarin',
            lightMargarine,
          ),
          isEmpty,
        );
        expect(
          FreeOfClaim.ruledOut('2 dl alpro dryck', 'mjölk', milk),
          isEmpty,
        );
      },
    );

    test('isPlantBrandDrink only drops false rom matches without rom/rum', () {
      expect(FreeOfClaim.isPlantBrandDrink('2 dl alpro dryck', rum), isTrue);
      expect(FreeOfClaim.isPlantBrandDrink('2 dl alpro dryck', milk), isFalse);
      expect(FreeOfClaim.isPlantBrandDrink('2 dl dryck', rum), isFalse);
      expect(
        FreeOfClaim.isPlantBrandDrink('2 dl alpro mjölk och 2 cl rom', rum),
        isFalse,
      );
      expect(
        FreeOfClaim.isPlantBrandDrink('2 dl alpro coconut milk and rum', rum),
        isFalse,
      );
    });
  });
}
