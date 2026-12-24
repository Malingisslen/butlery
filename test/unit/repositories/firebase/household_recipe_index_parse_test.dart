/// BUT-2561 del 3b: an index row has the server's locked keys and no owner.
/// The parse must stamp the owner as creator, or a dish placed from it could
/// not name its owner in the week and the household could not open it.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_household_recipe_index_repository.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

Map<String, dynamic> _core({String title = 'Pannkakor'}) => {
  'title': title,
  'ingredients': ['2 dl mjöl', '3 dl mjölk'],
  'mealType': 'Middag',
  'timeMinutes': 30,
  'imageUrls': ['https://example.com/a.jpg'],
  'thumbnailUrl': 'https://example.com/t.jpg',
  'tagResult': TagResult(
    tags: const {'snabb'},
    allergenStatus: const {'gluten': TriState.contains},
    dietaryStatus: const {'vegetarisk': TriState.free},
    coverage: 1.0,
    generatedAt: DateTime(2026, 12),
    generatorVersion: kTagGeneratorVersion,
  ).toFirestore(),
  'tagOverrides': {
    'allergenOverrides': {'mjölk': 'contains'},
    'dietaryOverrides': <String, String>{},
    'addedTags': <String>[],
    'removedTags': <String>[],
  },
  'embeddedParts': [
    {'status': 'ready'},
  ],
  'ratingPoolKey': 'pool-1',
  'rating': 4.0,
  'ratingCount': 3,
  'familyAverage': 4.5,
  'familyRatingCount': 2,
  'familyLowest': 2,
  'lastCookedAt': Timestamp.fromDate(DateTime(2026, 11, 20)),
  'isFavorite': true,
};

Map<String, dynamic> _index(Map<String, dynamic> recipes, {Object? version}) =>
    {'schemaVersion': version ?? 1, 'recipes': recipes};

void main() {
  const parse = FirebaseHouseholdRecipeIndexRepository.recipesFromIndex;

  test('a row with the server\'s locked keys parses and names its owner', () {
    final out = parse(
      'anna',
      _index({
        'r1': {'core': _core()},
      }),
    );

    expect(out, hasLength(1));
    final recipe = out.single;
    expect(recipe.id, 'r1');
    expect(recipe.title, 'Pannkakor');
    expect(recipe.createdBy, 'anna');
    expect(recipe.core.createdBy, 'anna');
    expect(recipe.core.isFavorite, isTrue);
    expect(recipe.core.embeddedParts, hasLength(1));
    expect(recipe.core.lastCookedAt, DateTime(2026, 11, 20));
    expect(
      recipe.tagResult!.getAllergenStatus('gluten'),
      TriState.contains,
    );
    expect(
      recipe.core.tagOverrides!.allergenOverrides['mjölk'],
      TriState.contains,
    );
  });

  test('the owner overrides any createdBy the row carries', () {
    final out = parse(
      'anna',
      _index({
        'r1': {
          'core': {..._core(), 'createdBy': 'mallory'},
        },
      }),
    );
    expect(out.single.core.createdBy, 'anna');
  });

  test('a schema version other than the known one reads as empty', () {
    final rows = {
      'r1': {'core': _core()},
    };
    expect(parse('anna', _index(rows, version: 2)), isEmpty);
    expect(parse('anna', {'recipes': rows}), isEmpty);
    expect(parse('anna', _index(rows, version: '1')), isEmpty);
  });

  test('null data reads as empty', () {
    expect(parse('anna', null), isEmpty);
  });

  test('a malformed row is skipped and a good one stays', () {
    final out = parse(
      'anna',
      _index({
        'bad': {'core': 'not a map'},
        'bad2': 'nope',
        'good': {'core': _core(title: 'Gott')},
      }),
    );
    expect(out.map((r) => r.id), ['good']);
  });
}
