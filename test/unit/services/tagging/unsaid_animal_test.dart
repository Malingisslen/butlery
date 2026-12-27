import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  IngredientData food(
    String name, {
    String? id,
    String group = 'other',
    Set<String> properties = const {},
  }) => IngredientData(
    id: id ?? name,
    swedish: name,
    english: '',
    group: group,
    properties: properties,
  );

  final lamb = food('lamm', properties: {'meat'});
  final beef = food('nötkött', properties: {'meat', 'beef'});

  bool marked(String written, IngredientData hit) =>
      UnsaidAnimal.mark(written, hit).hasProperty(UnsaidAnimal.property);

  bool maltMarked(String row, IngredientData hit) =>
      UnsaidAnimal.mark(row, hit).hasProperty(UnsaidAnimal.maltProperty);

  test('malt powder is marked unless it is the baker\'s', () {
    final malt = food('korn', id: 'barley', properties: {'gluten'});
    for (final row in [
      '2 msk maltpulver',
      '1 tsk maltpulver (ej diastatiskt)',
      // Only one of the two is the baker's.
      '1 tsk diastatiskt maltpulver eller 2 msk maltpulver',
    ]) {
      expect(maltMarked(row, malt), isTrue, reason: row);
    }
    expect(maltMarked('1 tsk diastatiskt maltpulver', malt), isFalse);
    expect(maltMarked('2 msk malt', malt), isFalse);
  });

  test('another food on a row with malt powder is not marked as malt', () {
    final flour = food('vetemjöl', id: 'wheat-flour', properties: {'gluten'});
    expect(maltMarked('5 dl vetemjöl och maltpulver', flour), isFalse);
  });

  test('a cut with no animal before it is marked', () {
    for (final row in [
      'rökt bog',
      'stek',
      'grytbitar',
      '4 kotletter',
      'bog av gris',
      'filé med kyckling',
    ]) {
      expect(marked(row, beef), isTrue, reason: row);
    }
  });

  test('a cut after its animal is not', () {
    for (final row in [
      'ox stek',
      'kyckling filé',
      'lammbog',
      'fläsk kotlett',
    ]) {
      expect(marked(row, beef), isFalse, reason: row);
    }
  });

  test('meat of no known kind is marked unless the row names an animal', () {
    expect(marked('skav', food('skav', properties: {'meat'})), isTrue);
    expect(marked('renskav', food('skav', properties: {'meat'})), isFalse);
    expect(marked('lammgryta', lamb), isFalse);
    // The animal stands on the other side of the link.
    expect(
      marked('skav i kycklingbuljong', food('skav', properties: {'meat'})),
      isTrue,
    );
    // Two letters of the registry's name ("ko") do not make "kokos" the meat.
    expect(
      marked('renskav med kokos', food('skav av ko', properties: {'meat'})),
      isFalse,
    );
    // Of a known kind, what is written says enough.
    expect(marked('entrecote', beef), isFalse);
  });

  test('a burger is marked unless the row says beef and no pig', () {
    final patty = food(
      'hamburgare nöt',
      id: 'beef-burger-patty',
      properties: {'meat', 'beef'},
    );
    for (final row in [
      'hamburgare',
      'hamburgarkött',
      'hamburgerbiffar',
      'hamburgare av fläsk',
      'hamburgare av vildsvin',
      'hamburgare av nöt- och fläskfärs',
      'hamburgare av nöt och blandfärs',
      'hamburgare av nöt och gris',
      'hamburgare av nöt med skinka',
      'hamburgare av nöt med bacon',
      'burger of beef and pork',
      'hamburgare av högrev, nacke',
      'angus hamburgare av färs',
      'hamburgare med nötter',
      'hamburgare med nötfritt bröd',
    ]) {
      expect(marked(row, patty), isTrue, reason: row);
    }
    for (final row in [
      'hamburgare av nötkött',
      'hamburgare (nöt)',
      'hamburgare av nötfärs',
      'hamburgare av högrev',
    ]) {
      expect(marked(row, patty), isFalse, reason: row);
    }
  });

  test('what is no meat is never marked', () {
    expect(marked('bog', food('potatis')), isFalse);
  });

  test('the names of the marked rows are given', () {
    expect(
      UnsaidAnimal.rowsIn([
        beef,
        UnsaidAnimal.mark('bog', lamb),
      ]),
      ['lamm'],
    );
  });

  Set<String> open(IngredientData hit, String line, {String? written}) =>
      UnsaidAnimal.openFor(
        UnsaidAnimal.mark(written ?? line, hit, line: line),
      );

  test('"rom" may be roe unless the row says rum', () {
    final rum = food('rom', properties: {'contains-alcohol'});
    for (final row in ['rom', '100 g rom', 'rom och brynt brun smör']) {
      expect(open(rum, row), {'fish', 'animal-product'}, reason: row);
    }
    for (final row in ['4 cl rom', 'mörk rom', 'rom, ljus', '2 oz rum']) {
      expect(open(rum, row), isEmpty, reason: row);
    }
    expect(open(food('konjak'), 'rom'), isEmpty);
    expect(UnsaidAnimal.openFor(UnsaidAnimal.mark('rom', rum)), isNotEmpty);
  });

  test('bone broth and patties are of a meat the row does not say', () {
    const meat = {'pork', 'beef', 'meat', 'poultry', 'animal-product'};
    final bouillon = food('buljong');
    expect(open(bouillon, 'bone broth'), meat);
    expect(
      open(food('buljongpulver', id: 'bouillon-powder'), 'benbuljong'),
      meat,
    );
    expect(open(bouillon, 'buljong'), isEmpty);
    expect(open(food('vatten'), 'bone broth'), isEmpty);
    expect(
      open(
        food('köttbuljong', properties: {'meat', 'beef'}),
        'beef bone broth',
      ),
      isEmpty,
    );

    final fishCakes = food('fiskfrikadeller', properties: {'fish'});
    expect(open(fishCakes, '4 burger patties'), meat);
    expect(open(fishCakes, '4 patties with fish sauce'), meat);
    expect(open(fishCakes, '4 fish patties'), isEmpty);
    expect(open(fishCakes, '4 fiskfrikadeller'), isEmpty);
    expect(open(food('potatis'), '4 patties'), isEmpty);
  });

  test('fresh pasta leaves egg open, dried does not', () {
    final fusilli = food('fusilli', properties: {'contains-gluten'});
    for (final row in [
      'färsk fusilli',
      'färsk ekologisk fusilli',
      'fusilli, färsk',
      'fusilli (färsk)',
      'färskpasta fusilli',
    ]) {
      expect(open(fusilli, row), {'egg', 'animal-product'}, reason: row);
    }
    for (final row in [
      'fusilli',
      'torkad fusilli',
      'fusilli med färsk basilika',
      'färsk basilika och fusilli',
    ]) {
      expect(open(fusilli, row), isEmpty, reason: row);
    }
    expect(open(food('nudlar'), 'färsk pasta'), isEmpty);
  });

  test('a row that may be of another animal is given by name', () {
    final rum = UnsaidAnimal.mark('rom', food('rom'));
    expect(UnsaidAnimal.rowsIn([food('potatis'), rum]), ['rom']);
  });
}
