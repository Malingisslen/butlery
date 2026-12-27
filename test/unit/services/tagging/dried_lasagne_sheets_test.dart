/// BUT-2743: dried lasagne sheets are not meat. Run over the committed registry
/// snapshot, the real lookup and the real tagger.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

void main() {
  late IngredientLookupService lookup;

  setUpAll(() async {
    lookup = IngredientLookupService(
      ingredientRepository: await registrySnapshot(),
      userIngredientRepository: NoUserIngredients(),
    );
  });

  Future<TagResult> read(List<String> rows) async =>
      TagGenerator(firebaseConfig: null).generate(
        ingredients: await lookup.lookupFromRaw(rows),
        recipe: Recipe.personal(
          title: 'Rätt',
          description: '',
          ingredients: rows,
          instructions: const ['Blanda.'],
          mealType: 'middag',
          portions: 4,
          timeMinutes: 10,
        ),
      );

  Set<String> contained(TagResult tags) => {
    for (final MapEntry(:key, :value) in tags.allergenStatus.entries)
      if (value == TriState.contains) key,
  };

  group('dried sheets lose the meat and nothing else', () {
    for (final (row, warnings) in [
      ('9 torkade lasagneplattor', {'gluten', 'mjölk', 'laktos', 'ägg'}),
      ('250 g torkade lasagneplattor', {'gluten', 'mjölk', 'laktos', 'ägg'}),
      (
        '1 paket torkade gröna lasagneplattor',
        {'gluten', 'mjölk', 'laktos', 'ägg'},
      ),
      ('Torkade Lasagneplattor', {'gluten', 'mjölk', 'laktos', 'ägg'}),
      ('torkade lasagne plattor', {'gluten', 'mjölk', 'laktos', 'ägg'}),
      ('lasagneplattor torkade', {'gluten', 'mjölk', 'laktos', 'ägg'}),
      ('torkade lasagneark', {'gluten', 'mjölk', 'laktos'}),
      ('torkade glutenfria lasagneplattor', {'mjölk', 'laktos'}),
      ('lasagne sheets, dried', {'gluten', 'mjölk', 'laktos'}),
    ]) {
      test(row, () async {
        final tags = await read([row]);
        expect(contained(tags), warnings);
        expect(tags.allergenStatus['ägg'], isNot(TriState.free));
        expect(tags.allergenStatus['gluten'], isNot(TriState.free));
        for (final diet in ['vegetarisk', 'pescetarian']) {
          expect(tags.dietaryStatus[diet], isNot(TriState.contains));
        }
        expect(tags.dietaryStatus['vegansk'], TriState.contains);
      });
    }
  });

  group('rows read as the sheets before are unchanged', () {
    for (final row in [
      '9 lasagneplattor',
      'lasagneplattor, torra',
      '9 lasagneplattor (torkade)',
    ]) {
      test(row, () async {
        expect(contained(await read([row])), {'gluten', 'ägg'});
      });
    }
  });

  group('still meat and milk', () {
    for (final row in [
      // Sheets that do not say dried: every word but the sheets is on the list.
      'gröna lasagneplattor',
      '1 paket lasagneark',
      'lasagne sheets',
      'lasagne',
      '1 färdig lasagne',
      'fryst lasagne',
      'torkad lasagne',
      'färska lasagneplattor',
      'torkade eller färska lasagneplattor',
      'färdig lasagne med torkade lasagneplattor',
      'torkade lasagneplattor eller 1 färdig lasagne',
    ]) {
      test(row, () async {
        final tags = await read([row]);
        expect(contained(tags), containsAll(['kött', 'mjölk', 'laktos']));
        expect(tags.dietaryStatus['vegetarisk'], TriState.contains);
      });
    }

    for (final row in [
      'torkade lasagneplattor med köttfärs',
      'torkade lasagneplattor, köttfärs',
    ]) {
      test(row, () async {
        expect(contained(await read([row])), contains('kött'));
      });
    }

    for (final rows in [
      ['9 torkade lasagneplattor', '1 färdig lasagne'],
      ['1 färdig lasagne', '9 torkade lasagneplattor'],
      ['9 torkade lasagneplattor', '500 g nötfärs'],
    ]) {
      test('$rows', () async {
        final tags = await read(rows);
        expect(contained(tags), containsAll(['kött', 'mjölk']));
        expect(tags.dietaryStatus['vegetarisk'], TriState.contains);
      });
    }
  });
}
