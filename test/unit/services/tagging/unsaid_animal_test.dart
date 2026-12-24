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
}
