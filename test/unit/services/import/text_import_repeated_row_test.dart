import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/text_import_strategy.dart';

import '../../../infrastructure/di/test_service_locator.dart';

/// The same row in two parts of a recipe is two amounts to buy.
void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await TestServiceLocator.initialize();
  });

  Future<Recipe> read(String body, {String method = 'Gör så här'}) async =>
      (await TextImportStrategy().import(
        'Mormors kanelbullar\nGer 20 bullar\nIngredienser\n$body'
        '$method\n1. Smält smöret, häll i mjölken och rör ut jästen.\n'
        '2. Blanda i socker, salt och mjöl. Låt jäsa i 45 minuter.\n'
        '3. Kavla ut degen, bred på fyllningen, rulla och skär i bitar.\n'
        '4. Grädda i 225 grader i 8 minuter.\n',
      )).recipe!;

  int butter(Recipe r) => r.ingredients.where((i) => i == '150 g smör').length;

  const dough = '50 g jäst\n5 dl mjölk\n150 g smör\n14 dl vetemjöl\n';
  const filling = '150 g smör\n1 dl strösocker\n2 msk kanel\n';

  for (final heading in [
    'Fyllning',
    'Fyllning:',
    'FYLLNING',
    'Till servering',
    'Till fyllningen',
    'Kanelfyllning',
    'Fyllning.',
    'Smörkräm',
    'Övrigt',
    'Till degen och fyllningen',
  ]) {
    test('butter in the dough and under "$heading" is kept twice', () async {
      final recipe = await read('$dough$heading\n$filling');
      expect(butter(recipe), 2);
      expect(
        recipe.ingredients.where((i) => i.startsWith(RegExp(r'\d'))),
        hasLength(7),
      );
      expect(recipe.instructions, hasLength(4));
    });
  }

  test('a list written twice is still one list', () async {
    const list = 'Ingredienser\n${dough}Fyllning\n$filling';
    final recipe = await read('${dough}Fyllning\n$filling$list');
    expect(butter(recipe), 2);
    expect(recipe.ingredients, hasLength(7));
  });

  for (final marker in ['Deg:', 'Detta behövs:']) {
    test('a "$marker" list written twice is still one list', () async {
      final list = '$marker\n${dough}Fyllning\n$filling';
      final recipe = await read('$list$list');
      expect(butter(recipe), 2);
      expect(
        recipe.ingredients.where((i) => i == '50 g jäst'),
        hasLength(1),
      );
    });
  }

  test('an egg in the dough and one for brushing are two rows', () async {
    final recipe = await read('${dough}1 ägg\nPensling\n1 ägg\n');
    expect(recipe.ingredients.where((i) => i == '1 ägg'), hasLength(2));
  });

  test('a plain row between two copies is no heading', () async {
    final recipe = await read('${dough}Salt\n150 g smör\n');
    expect(butter(recipe), 1);
  });

  test('an amount a step repeats is not a second row', () async {
    for (final (heading, row, step) in [
      ('Fyllning', '2 msk kanel', 'Pensla med 2 msk kanel.'),
      ('Till servering', '2 dl grädde', 'Vispa 2 dl grädde.'),
    ]) {
      final recipe = await read(
        '$dough$heading\n$row\n',
        method: 'Gör så här\n$step',
      );
      expect(recipe.ingredients.where((i) => i == row), hasLength(1));
    }
  });

  test('a row written twice in the same part is one row', () async {
    final recipe = await read('${dough}150 g smör\n');
    expect(butter(recipe), 1);
  });

  test('a method heading the reader got one letter wrong is no step', () async {
    final recipe = await read(
      '${dough}Fyllning\n$filling',
      method: 'Gör så hår',
    );
    expect(butter(recipe), 2);
    expect(recipe.instructions, hasLength(4));
  });
}
