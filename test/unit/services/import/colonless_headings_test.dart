// A heading with no colon ("Deg", "Till servering") groups the rows below it
// when a recipe is read from pasted text or from the phone's own reading of a
// photo, as it does for links (Malin 2026-12-25, "Ja, behåll rubrikerna").
// Which rows are kept, and so what the allergen check reads, does not change.
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';

const _method = ['', 'Gör så här', 'Blanda allt och grädda i 30 minuter.'];

Future<Recipe> _read(List<String> lines, {bool photo = false}) async {
  final recipe = (await TextImportStrategy().import(
    lines.join('\n'),
    options: {if (photo) RecipeTitlePicker.photoPageOption: true},
  )).recipe;
  expect(recipe, isNotNull);
  return recipe!;
}

/// Each row as "heading|row", with "-" for no heading.
List<String> _rows(Recipe recipe) {
  final structured = recipe.structuredIngredients;
  expect([for (final i in structured) i.raw], recipe.ingredients);
  return [for (final i in structured) '${i.section ?? '-'}|${i.raw}'];
}

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
  });
  tearDown(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  for (final photo in [false, true]) {
    group(photo ? 'a photo the phone read' : 'pasted text', () {
      test('every heading groups its rows, written as on the page', () async {
        final recipe = await _read([
          'Kanelbullar',
          'Ingredienser',
          'Deg',
          '5 dl mjölk',
          '2 dl socker',
          'Fyllning',
          '100 g smör',
          '2 dl socker',
          'Till servering',
          'hallon',
          'grädde',
          ..._method,
        ], photo: photo);

        expect(_rows(recipe), [
          'Deg|5 dl mjölk',
          'Deg|2 dl socker',
          'Fyllning|100 g smör',
          'Fyllning|2 dl socker',
          'Till servering|hallon',
          'Till servering|grädde',
        ]);
      });

      test('with no "Ingredienser" over the list', () async {
        final recipe = await _read([
          'Kanelbullar',
          '',
          'Deg',
          '5 dl mjölk',
          '1 kg vetemjöl',
          '',
          'Fyllning',
          '100 g smör',
          ..._method,
        ], photo: photo);

        expect(_rows(recipe), [
          'Deg|5 dl mjölk',
          'Deg|1 kg vetemjöl',
          'Fyllning|100 g smör',
        ]);
      });

      test('a sauce kept as a row is the heading of its rows too', () async {
        final recipe = await _read([
          'Tårta',
          'Ingredienser',
          'Botten',
          '3 dl vetemjöl',
          '2 ägg',
          'Kolasås',
          '2 dl grädde',
          '1 dl sirap',
          ..._method,
        ], photo: photo);

        expect(_rows(recipe), [
          'Botten|3 dl vetemjöl',
          'Botten|2 ägg',
          'Kolasås|kolasås',
          'Kolasås|2 dl grädde',
          'Kolasås|1 dl sirap',
        ]);
      });
    });
  }

  test('headings with and without a colon in one list', () async {
    final recipe = await _read([
      'Kanelbullar',
      'Ingredienser',
      'Deg:',
      '5 dl mjölk',
      'Fyllning',
      '100 g smör',
      'Glasyr:',
      '2 dl florsocker',
      ..._method,
    ]);

    expect(_rows(recipe), [
      'Deg|5 dl mjölk',
      'Fyllning|100 g smör',
      'Glasyr|2 dl florsocker',
    ]);
  });

  test('a new "Ingredienser" ends the group above it', () async {
    final recipe = await _read([
      'Kanelbullar',
      'Ingredienser',
      'Deg',
      '5 dl mjölk',
      'Ingredienser',
      '100 g smör',
      ..._method,
    ]);

    expect(_rows(recipe), ['Deg|5 dl mjölk', '-|100 g smör']);
  });

  test('"Detta behövs:" ends the group above it', () async {
    final recipe = await _read([
      'Kanelbullar',
      'Ingredienser',
      'Deg',
      '5 dl mjölk',
      'Detta behövs:',
      '100 g smör',
      ..._method,
    ]);

    expect(_rows(recipe), ['Deg|5 dl mjölk', '-|100 g smör']);
  });

  test('a heading over the rows does not reach past the method', () async {
    final recipe = await _read([
      'Kanelbullar',
      'Ingredienser',
      'Fyllning',
      '100 g smör',
      ..._method,
      'hasselnötter',
      'räkor',
    ]);

    expect(_rows(recipe), [
      'Fyllning|100 g smör',
      '-|hasselnötter',
      '-|räkor',
    ]);
  });

  test('a row broken over two lines keeps its heading', () async {
    final recipe = await _read([
      'Kanelbullar',
      'Ingredienser',
      'Fyllning',
      '2 dl hackade',
      'mandlar',
      '2 dl socker',
      ..._method,
    ]);

    expect(_rows(recipe), [
      'Fyllning|2 dl hackade mandlar',
      'Fyllning|2 dl socker',
    ]);
  });

  for (final line in [
    'Tillagning',
    'Servera',
    'Woka ihop',
    'Till startsidan',
  ]) {
    test('"$line" is never a heading over rows', () async {
      final recipe = await _read([
        'Kanelbullar',
        'Ingredienser',
        '5 dl mjölk',
        line,
        '100 g smör',
        ..._method,
      ]);

      expect(
        [for (final i in recipe.structuredIngredients) i.section],
        everyElement(isNull),
      );
    });
  }

  for (final line in [
    'Till sist',
    'Till slut',
    'Till fyra personer',
    'Till fyra portioner',
    'Sojasås',
    'Smördeg',
    'chokladsås',
  ]) {
    test('"$line" does not end the part it stands in', () async {
      final recipe = await _read([
        'Kanelbullar',
        'Ingredienser',
        'Deg',
        '5 dl mjölk',
        line,
        '100 g smör',
        ..._method,
      ]);

      expect(
        _rows(recipe),
        containsAllInOrder(['Deg|5 dl mjölk', 'Deg|100 g smör']),
      );
      expect(_rows(recipe), everyElement(startsWith('Deg|')));
    });
  }

  test('an amount found in a step leaves the row under its heading', () async {
    final recipe = await _read([
      'Kanelbullar',
      'Ingredienser',
      '5 dl mjölk',
      'Fyllning',
      'parmesan',
      '2 dl socker',
      '',
      'Gör så här',
      'Rör ihop allt i en stor bunke.',
      'Avsluta med 50 g parmesan',
    ]);

    expect(_rows(recipe), [
      '-|5 dl mjölk',
      'Fyllning|50 g parmesan',
      'Fyllning|2 dl socker',
    ]);
  });

  test('"Till såsen" groups the food right under it, not page text', () async {
    Future<Recipe> read(String below) => _read([
      'Biff',
      '',
      '4 biffar',
      '1 tsk salt',
      '',
      'Till såsen',
      below,
      '2 dl grädde',
      ..._method,
    ]);

    expect(_rows(await read('1 dl fond')), [
      '-|4 biffar',
      '-|1 tsk salt',
      'Till såsen|1 dl fond',
      'Till såsen|2 dl grädde',
    ]);
    expect(
      _rows(await read('Kontakta oss')),
      isNot(contains(startsWith('Till såsen|'))),
    );
  });

  // Both headings stand over a new part, one shown and one kept as a row.
  test('the rows are the same whether the heading is shown or not', () async {
    List<String> page(String heading) => [
      'Kanelbullar',
      'Ingredienser',
      '5 dl mjölk',
      '1 tsk salt',
      heading,
      '1 tsk salt',
      'hasselnötter',
      'räkor',
      ..._method,
    ];
    const rows = ['1 tsk salt', 'hasselnötter', 'räkor'];
    final shown = await _read(page('Till servering'));
    final kept = await _read(page('Kolasås'));

    expect(shown.ingredients, ['5 dl mjölk', '1 tsk salt', ...rows]);
    expect(kept.ingredients, ['5 dl mjölk', '1 tsk salt', 'kolasås', ...rows]);
  });
}
