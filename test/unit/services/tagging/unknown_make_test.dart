import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:butlery/services/tagging/unknown_make.dart';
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

  const broth = {
    'contains-gluten',
    'dairy',
    'contains-lactose',
    'soy',
    'celery',
  };
  const chocolate = {'contains-gluten', 'dairy', 'contains-lactose', 'soy'};

  for (final (name, id, open) in [
    ('buljong', 'x', broth),
    ('kalvfond', 'x', broth),
    ('spad', 'beef-broth', broth),
    ('spad', 'bouillon-cube', broth),
    ('spad', 'veal-stock', broth),
    ('falukorv', 'x', broth),
    ('kabanoss', 'pork-sausage', broth),
    ('chilisås', 'x', broth),
    ('salsa', 'tomato-sauce', broth),
    ('sås', 'sas', broth),
    ('mörk choklad', 'x', chocolate),
    ('kakaokaka', 'chocolate-dark', chocolate),
    ('majonnäs', 'x', {'mustard'}),
    ('ströbröd', 'x', {'dairy', 'contains-lactose'}),
    ('ättiksgurka', 'x', {'sulfites'}),
  ]) {
    test('$name ($id) is open for what makers put in it', () {
      expect(UnknownMake.of(food(name, id: id)), open);
    });
  }

  for (final (name, id) in [
    ('sojasås', 'x'),
    ('tamari', 'soy-sauce-tamari'),
    ('fisksås', 'x'),
    ('nam pla', 'fish-sauce'),
    ('äppelmos', 'apple-sauce'),
    ('potatis', 'potato'),
  ]) {
    test('$name ($id) is a food of one known make', () {
      expect(UnknownMake.of(food(name, id: id)), isEmpty);
    });
  }

  test('a mark for what the row leaves out is read', () {
    expect(
      UnknownMake.of(food('lamm', properties: {UnsaidAnimal.property})),
      UnsaidAnimal.animals,
    );
    expect(
      UnknownMake.of(food('aprikos', properties: {DriedFruit.property})),
      {'sulfites'},
    );
  });
}
