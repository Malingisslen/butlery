import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/text_import_strategy.dart';

import '../../../infrastructure/di/test_service_locator.dart';

/// FO-70: pasted text that says what the recipe makes keeps it as that, and
/// the line is neither the title, a row nor a step.
void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await TestServiceLocator.initialize();
  });

  Future<Recipe> read(String head, {String tail = ''}) async =>
      (await TextImportStrategy().import(
        '${head}Ingredienser\n5 dl mjölk\n14 dl vetemjöl\n'
        'Gör så här\nBlanda allt till en deg och låt den jäsa.\n'
        'Grädda bullarna mitt i ugnen.\n$tail',
      )).recipe!;

  for (final (line, makes) in [
    ('Ger ca 20 bullar', '20 bullar'),
    ('Antal: 26 st', '26 st'),
    ('Portioner: 26 st', '26 st'),
    ('20 bullar', '20 bullar'),
  ]) {
    test('"$line" is what the recipe makes', () async {
      for (final head in ['Kanelbullar\n$line\n', '$line\nKanelbullar\n']) {
        final recipe = await read(head);
        expect(recipe.core.yieldText, makes);
        expect(recipe.portions, isNull);
        expect(recipe.title, 'Kanelbullar');
        expect(recipe.ingredients, ['5 dl mjölk', '14 dl vetemjöl']);
        expect(recipe.instructions, hasLength(2));
      }
    });
  }

  test('said last in the text it is not a step', () async {
    final recipe = await read('Kanelbullar\n', tail: 'Receptet ger 20 bullar.');
    expect(recipe.core.yieldText, '20 bullar');
    expect(recipe.instructions.join(' '), isNot(contains('20 bullar')));
  });

  test('an ingredient above the heading is kept, for the allergens', () async {
    final recipe = await read('Cheesecake\n200 g digestivekex\n75 g smör\n');
    expect(recipe.core.yieldText, isNull);
    expect(
      recipe.ingredients,
      containsAll(['200 g digestivekex', '75 g smör']),
    );
  });

  test('stated portions win', () async {
    final recipe = await read('Kanelbullar\n4 portioner\nGer 20 bullar\n');
    expect(recipe.portions, 4);
    expect(recipe.core.yieldText, isNull);
  });
}
