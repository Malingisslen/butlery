import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:butlery/services/tagging/unknown_make.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';
import 'package:flutter_test/flutter_test.dart';

const _meatballs = {
  'contains-gluten', 'dairy', 'contains-lactose', 'egg', 'soy', //
};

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

  // Named one by one over the whole registry, so a new row or a wider rule
  // shows here (BUT-2688).
  group('in the registry', () {
    final registry = [
      for (final row
          in (jsonDecode(
                    File(
                      'scripts/crf/data/firebase_ingredients.json',
                    ).readAsStringSync(),
                  )
                  as List)
              .cast<Map<String, dynamic>>())
        food(
          row['swedish'] as String,
          id: row['id'] as String,
          group: row['group'] as String,
        ),
    ];
    Set<String> open(Set<String> properties, {required String within}) => {
      for (final row in registry)
        if (row.group.startsWith(within) &&
            UnknownMake.of(row).containsAll(properties))
          row.id,
    };

    test(
      'only seasoning mixes and herb salt are open for flour, milk and soy',
      () {
        expect(
          open({
            'contains-gluten',
            'dairy',
            'contains-lactose',
            'soy',
          }, within: 'spice/'),
          {
            'steak-seasoning', 'cajun-seasoning', 'cajunskrydda', //
            'fajita-seasoning', 'fish-seasoning', 'bbq-rub', 'jerk-seasoning',
            'kebab-spice', 'chicken-seasoning', 'pizza-seasoning',
            'shawarma-spice', 'taco-seasoning', 'taco-spice', 'aromat-spice',
            'herb-salt', 'vegeta',
          },
        );
      },
    );

    test('of the fats, margarine for milk and chilli oils for peanut', () {
      expect(open({'dairy', 'soy'}, within: 'fat/'), {
        'margarine',
        'light-margarine',
        'shortening',
      });
      expect(open({'peanut', 'sesame'}, within: 'fat/'), {
        'chili-oil',
        'chiu-chow-oil',
      });
    });

    for (final (id, properties) in [
      ('dressing', {'sesame', 'sulfites'}),
      ('harissa', {'sulfites'}),
      ('gochujang', {'sesame', 'sulfites'}),
      ('kimchi', {'crustacean', 'mollusc', 'sulfites'}),
      ('tapenade', {'sulfites'}),
      ('massaman-curry-paste', {'peanut', 'tree-nut', 'crustacean'}),
      ('pepparkakor', {'dairy', 'contains-lactose'}),
      ('ajvar', {'sulfites'}),
      ('worcestershire', {'sulfites'}),
      ('hoisin-sauce', {'sesame', 'sulfites'}),
      ('fond', {'sulfites'}),
      (
        'herb-salt',
        {
          'contains-gluten', 'dairy', 'contains-lactose', 'soy', 'celery', //
        },
      ),
      ('maggi-seasoning', {'dairy', 'contains-lactose', 'soy', 'celery'}),
      ('garlic-sauce', {'mustard', 'soy'}),
      ('falafel', {'celery'}),
      ('falafel-frozen', {'celery'}),
      ('gronsaksblandning', {'celery', 'soy'}),
      ('mixed-vegetables-frozen', {'celery', 'soy'}),
      ('chili-oil', {'peanut', 'sesame', 'soy'}),
      ('ganache', {'tree-nut', 'contains-gluten', 'soy'}),
      ('ganachetryfflar', {'tree-nut', 'contains-gluten', 'soy'}),
      ('chocolate-ganache', {'tree-nut'}),
      ('beef-burger-patty', {'contains-gluten', 'soy'}),
      ('swedish-meatballs', _meatballs),
      ('beef-meatballs', _meatballs),
      ('chicken-meatballs', _meatballs),
    ]) {
      test('$id is open for $properties', () {
        final row = registry.singleWhere((r) => r.id == id);
        expect(UnknownMake.of(row), containsAll(properties));
      });
    }
  });
}
