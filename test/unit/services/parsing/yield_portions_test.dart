import 'package:butlery/services/import/extractors/schema_org_recipe_extractor.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void reads(Object? value, {int? portions, String? makes}) {
    expect(
      readYield(value),
      (portions: portions, makes: makes),
      reason: '$value',
    );
  }

  group('readYield', () {
    test('servings are portions', () {
      reads('4 portioner', portions: 4);
      reads('4-6 portioner', portions: 4);
      reads('4 stora portioner', portions: 4);
      reads('4 matportioner', portions: 4);
      reads('Serves 4', portions: 4);
      reads('Serves 4 to 6', portions: 4);
      reads('Portioner: 4', portions: 4);
      reads('4 servings', portions: 4);
      reads('4 personer', portions: 4);
      reads('4 pers.', portions: 4);
      reads('4 port', portions: 4);
      reads('Räcker till 6', portions: 6);
      reads('8 bufféportioner', portions: 8);
      reads('2 vuxna och 2 barn', portions: 2);
    });

    test('a number with nothing counted after it is portions', () {
      reads('4', portions: 4);
      reads(6, portions: 6);
      reads(4.0, portions: 4);
      reads('4-6', portions: 4);
      reads('4 (8 bitar)', portions: 4);
      reads('4 som förrätt', portions: 4);
      reads('ca 4', portions: 4);
    });

    test('a count of something else is what the recipe makes', () {
      reads('20 bullar', makes: '20 bullar');
      reads('Ger ca 20 bullar.', makes: '20 bullar');
      reads('Cirka 26 stycken', makes: '26 stycken');
      reads('10 – 12 st', makes: '10 – 12 st');
      reads('24 bitar', makes: '24 bitar');
      reads('12 pcs', makes: '12 pcs');
      reads('5 dl', makes: '5 dl');
      reads('1,5 liter', makes: '1,5 liter');
      reads('½ liter', makes: '½ liter');
      reads('1 1/2 dl', makes: '1 1/2 dl');
      reads('1 kaka', makes: '1 kaka');
      reads('2 persiljebröd', makes: '2 persiljebröd');
      reads('Yield: Makes 24 cookies', makes: '24 cookies');
      reads('Portioner: 26 st', makes: '26 st');
      reads('1 form (ca 12 bitar)', makes: '1 form (ca 12 bitar)');
    });

    test('stated servings beside a count win', () {
      reads('8 bitar (4 portioner)', portions: 4);
      reads('1 form, 6 personer', portions: 6);
    });

    test('a list is read for its best answer, whatever the order', () {
      reads(['20', '20 bullar'], makes: '20 bullar');
      reads(['20 bullar', '20'], makes: '20 bullar');
      reads(['4', '4 portioner'], portions: 4);
      reads(['8 bitar', '4 portioner'], portions: 4);
      reads(['6'], portions: 6);
      reads([4], portions: 4);
      reads(<Object?>[]);
    });

    test('nothing countable, zero, too many, time and energy are neither', () {
      reads('a lot');
      reads(null);
      reads('');
      reads('0');
      reads('0 bullar');
      reads('5000');
      reads('30 minuter');
      reads('350 kcal');
    });

    test('a long text keeps its first part, or nothing', () {
      reads(
        '20 bullar, beroende på hur stora du gör dem och hur länge de jäser',
        makes: '20 bullar',
      );
      reads('20 bullar som blir ${'väldigt ' * 10}goda');
    });

    test('is what the schema extractor reads', () {
      expect(
        SchemaOrgRecipeExtractor.extractYield({
          'recipeYield': 'Cirka 26 stycken',
        }),
        (portions: null, makes: '26 stycken'),
      );
      final recipe = SchemaOrgRecipeExtractor.createRecipe({
        'name': 'Kanelbullar',
        'recipeYield': ['20', '20 bullar'],
      }, 'https://example.com');
      expect(recipe.core.yieldText, '20 bullar');
      expect(recipe.portions, isNull);
    });
  });

  group('makesInText', () {
    test('reads what the text says outright', () {
      expect(
        makesInText('Kanelbullar\nGer 20 bullar\n5 dl mjölk'),
        '20 bullar',
      );
      expect(
        makesInText('Baka i ugnen. Ger ca 20 små bullar!'),
        '20 små bullar',
      );
      expect(makesInText('Receptet ger 12 bitar.'), '12 bitar');
      expect(makesInText('Makes 24 cookies'), '24 cookies');
      expect(makesInText('Antal: 26 st'), '26 st');
      expect(makesInText('Portioner: 26 st'), '26 st');
      expect(makesInText('Ger 2 liter saft'), '2 liter saft');
      expect(makesInText('Ger 20 bullar så gott'), '20 bullar');
    });

    test('a bare count is read only above the ingredients', () {
      expect(
        makesInText('Kanelbullar\nca 20 st\nIngredienser\n5 dl mjölk'),
        '20 st',
      );
      expect(makesInText('Burgare\nIngredienser:\n4 hamburgerbröd'), isNull);
      expect(makesInText('Burgare\n4 hamburgerbröd'), isNull);
    });

    test('food above the ingredients is never a yield and never dropped', () {
      for (final row in [
        '200 g digestivekex',
        '2 msk ströbröd',
        '4 hamburgerbröd',
        '8 tortillabröd',
        '500 g köttbullar',
        '20 köttbullar',
        '2 burkar fiskbullar',
        '4 riskakor',
      ]) {
        final text = 'Rätten\n$row\nIngredienser\n5 dl mjölk';
        expect(makesInText(text), isNull, reason: row);
        expect(withoutMakesLines(text), text, reason: row);
      }
      // Beside another amount the count may be an ingredient too.
      const beside = 'Dessert\n12 kakor\n75 g smör\nIngredienser\n3 dl grädde';
      expect(makesInText(beside), isNull);
      expect(withoutMakesLines(beside), beside);
      // Read from another line, the count is left where it stands.
      const said = 'Fest\nGer 4 limpor\n8 kakor\nIngredienser\n5 dl mjölk';
      expect(makesInText(said), '4 limpor');
      expect(withoutMakesLines(said), contains('8 kakor'));
    });

    test('a count after the label may be of anything', () {
      for (final (line, makes) in [
        ('Portioner: 20 små bullar', '20 små bullar'),
        ('Portioner: 12 kanelsnäckor', '12 kanelsnäckor'),
      ]) {
        expect(portionsInText('$line\nMjöl'), isNull, reason: line);
        expect(makesInText('$line\nMjöl'), makes, reason: line);
      }
      for (final line in [
        'Portioner: 4',
        'Portioner: 4 Tid: 30 min',
        'Portioner: 4 Skriv ut',
        'Portioner: 4 stora',
        'Portioner: 4 huvudrätter',
        'Portioner: 4 totalt',
        'Portioner: 4 stora portioner',
        'Portioner: 4 som förrätt',
        'Portioner: 4 personer',
        'Portioner: 4 5 dl mjölk',
      ]) {
        expect(portionsInText(line), 4, reason: line);
      }
    });

    test('only what is said above the ingredients is taken away', () {
      expect(
        withoutMakesLines(
          'Ger 20 bullar\nBullar\nIngredienser\n5 dl mjölk\nGer 20 bullar',
        ),
        'Bullar\nIngredienser\n5 dl mjölk\nGer 20 bullar',
      );
    });

    test('a time beside the count does not hide it', () {
      const text = 'Bullar\n45 min\n20 små bullar\nIngredienser\n5 dl mjölk';
      expect(makesInText(text), '20 små bullar');
      expect(
        withoutMakesLines(text),
        'Bullar\n45 min\nIngredienser\n5 dl mjölk',
      );
    });

    test('stated portions win', () {
      expect(makesInText('4 portioner. Ger 20 bullar'), isNull);
    });

    test('other sentences with a count are not a yield', () {
      expect(makesInText('Ger 20 g protein per portion'), isNull);
      expect(makesInText('Ger 350 kcal'), isNull);
      expect(makesInText('Det ger 3 minuter extra'), isNull);
      expect(makesInText('Tillsätt 20 bullar'), isNull);
      expect(makesInText('Låt stå, det som ger 2 dl vätska'), isNull);
    });
  });

  test('isYieldLine takes the whole line only', () {
    expect(isYieldLine('Ger 20 bullar'), isTrue);
    expect(isYieldLine(' Antal: 26 st. '), isTrue);
    expect(isYieldLine('Ger 20 bullar, pensla med ägg'), isFalse);
    expect(isYieldLine('20 bullar'), isFalse);
  });

  test('portionsBesideYield drops the count read as servings, no other', () {
    expect(portionsBesideYield(20, '20 bullar'), isNull);
    expect(portionsBesideYield(4, '20 bullar'), 4);
    expect(portionsBesideYield(1, '1,5 liter'), 1);
    expect(portionsBesideYield(4, null), 4);
    expect(portionsBesideYield(null, '20 bullar'), isNull);
  });

  test('portionsInText leaves counted pieces alone', () {
    expect(portionsInText('Portioner: 26 st'), isNull);
    expect(portionsInText('Portioner: 10-12 st'), isNull);
    expect(portionsInText('Portioner: 4'), 4);
    expect(portionsInText('Portioner: 4-6'), 4);
    expect(portionsInText('Portioner: 4 Tid: 30 min'), 4);
    expect(portionsInText('4 portioner'), 4);
  });
}
