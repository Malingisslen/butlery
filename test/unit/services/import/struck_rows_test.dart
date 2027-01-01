// BUT-2602: which ingredient row a crossed-out line on the photo became.
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/services/import/struck_rows.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

void main() {
  StruckPage page(List<String> lines, Set<int> struck) =>
      (text: lines.join('\n'), struckLines: struck);

  Set<int> rows(List<String> lines, Set<int> struck, List<String> rows) =>
      StruckRows.find([page(lines, struck)], [rows]).single;

  test('the row is found through case, punctuation and spacing', () {
    expect(rows(['3 dl ris', '1 TSK Salt.'], {1}, ['3 dl ris', '1 tsk salt']), {
      1,
    });
    expect(rows(['2dl mjölk,'], {0}, ['2 dl mjölk']), {0});
    expect(rows(['1/2 dl olja'], {0}, ['½ dl olja']), {0});
  });

  test('the row is found through what the import cleans away', () {
    expect(rows(['2 msk smör till stekning'], {0}, ['2 msk smör']), {0});
    expect(rows(['4 di mjölk'], {0}, ['4 dl mjölk']), {0});
  });

  test('the row is found when its line was joined with the next', () {
    expect(
      rows(
        ['4 tortillas av vete eller', 'majs', '1 lök'],
        {0},
        ['4 tortillas av vete eller majs', '1 lök'],
      ),
      {0},
    );
    expect(rows(['2 dl visp-', 'grädde'], {0}, ['2 dl vispgrädde']), {0});
  });

  test('a short line marks no other row', () {
    expect(
      rows(
        ['1 ägg', '1 äggula', '2 dl mjöl'],
        {0},
        ['1 äggula', '11 ägg', '1 ägg till pensling och 2 dl mjöl', '2 ägg'],
      ),
      isEmpty,
    );
    expect(rows(['15 dl vatten'], {0}, ['1,5 dl vatten']), isEmpty);
    expect(rows(['1 dl mjöl'], {0}, ['1 dl mjölk']), isEmpty);
  });

  test('of two equal rows only the crossed-out one is marked', () {
    const lines = ['Deg', '1 dl socker', 'Fyllning', '1 dl socker'];
    expect(rows(lines, {3}, ['1 dl socker', '1 dl socker']), {1});
    expect(rows(lines, {1}, ['1 dl socker', '1 dl socker']), {0});
    expect(rows(lines, {1, 3}, ['1 dl socker', '1 dl socker']), {0, 1});
  });

  test('when it is unclear which row it was, none is marked', () {
    const lines = ['1 dl socker', 'Fyllning', '1 dl socker'];
    expect(rows(lines, {0}, ['1 dl socker']), isEmpty);
  });

  test('more rows than lines read that way marks none', () {
    const lines = ['1 dl socker'];
    expect(rows(lines, {0}, ['1 dl socker', '1 dl socker']), isEmpty);
  });

  test('the recipe the line stood in gets the mark, not its neighbour', () {
    final found = StruckRows.find(
      [
        page(['Ris', '1 citron', '3 dl ris'], {}),
        page(['Sås', '2 dl grädde', '1 citron'], {2}),
      ],
      [
        ['1 citron', '3 dl ris'],
        ['2 dl grädde', '1 citron'],
      ],
    );
    expect(found, [
      <int>{},
      {1},
    ]);
  });

  test('each recipe is noted on its own snapshot', () {
    final cache = ParsedRecipeCache();
    final recipes = [
      for (final (id, line) in [('a', '3 dl ris'), ('b', '2 dl mjöl')])
        RecipeBuilder().withId(id).withIngredients([line]).build(),
    ];
    for (final recipe in recipes) {
      ImportCorrectionSnapshot.capture(
        recipe,
        source: ImportSource.photo,
        cache: cache,
      );
    }

    StruckRows.note(recipes, [
      page(['3 dl ris', '2 dl mjöl'], {1}),
    ], cache: cache);

    expect(cache.retrieve('a')!.struckRows, isEmpty);
    expect(cache.retrieve('b')!.struckRows, {0});
  });

  test('a fault while noting never costs the import', () {
    expect(
      () => StruckRows.note(
        [
          RecipeBuilder().withId('r').withIngredients(['3 dl ris']).build(),
        ],
        [
          page(['3 dl ris'], {0}),
        ],
        cache: _BrokenCache(),
      ),
      returnsNormally,
    );
  });

  test('the note changes nothing in the snapshot but the marks, and is never '
      'written out', () {
    final recipe = RecipeBuilder().withId('r').withIngredients([
      '3 dl ris',
      '1 tsk salt',
    ]).build();
    final cache = ParsedRecipeCache();
    ImportCorrectionSnapshot.capture(
      recipe,
      source: ImportSource.photo,
      cache: cache,
    );
    final before = cache.retrieve('r')!;
    cache.store('r', before);

    StruckRows.note(
      [recipe],
      [
        page(['3 dl ris', '1 tsk salt'], {1}),
      ],
      cache: cache,
    );

    final after = cache.retrieve('r')!;
    expect(after.struckRows, {1});
    expect(after.toJson(), before.toJson());
    expect(after.toRecipeData(), before.toRecipeData());
  });
}

class _BrokenCache extends ParsedRecipeCache {
  @override
  ParsedRecipe? retrieve(String sourceKey) => throw StateError('no cache');
}
