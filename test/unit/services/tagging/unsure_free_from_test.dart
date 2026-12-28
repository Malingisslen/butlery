/// BUT-2760: a code that can mean something else ("LF mjölk", low fat), or a
/// no ("pasta, ej glutenfri"), is never settled as free by a registry name.
/// Run over the committed registry snapshot and the real tagger.
library;

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../import_gate/tag_gate.dart';

void main() {
  late Future<TagResult?> Function(Recipe) generate;

  setUpAll(() async => generate = (await buildTagger()).tagger.generateTags);

  Future<TagResult> tagged(List<String> rows) async => (await generate(
    Recipe(
      core: RecipeCore(
        id: rows.join('|'),
        title: 'Rätt',
        description: '',
        ingredients: rows,
        structuredIngredients: [
          for (final row in rows) RecipeIngredient.rawOnly(row),
        ],
        instructions: const ['Blanda.'],
        mealType: 'Middag',
        portions: 4,
      ),
      type: RecipeType.personal,
    ),
  ))!;

  Future<TriState?> status(String row, String allergen) async =>
      (await tagged([row])).allergenStatus[allergen];

  test('LF is not lactose-free', () async {
    for (final food in ['mjölk', 'grädde', 'yoghurt']) {
      for (final row in [
        ...['LF $food', 'lf $food', '2 dl LF $food', '2 dl $food (LF)'],
        ...['ej LF $food', '2 dl inte LF $food', 'LF $food eller vatten'],
        ...['laktosfri $food, LF grädde', '$food, LF'],
      ]) {
        expect(
          await status(row, 'laktos'),
          isIn([TriState.unknown, TriState.contains]),
          reason: row,
        );
        expect(await status(row, 'mjölk'), TriState.contains, reason: row);
      }
    }
  });

  test('a no before the word is not free', () async {
    for (final (row, allergen) in [
      ('2 dl mjölk, ej laktosfri', 'laktos'),
      ('2 dl grädde, icke laktosfri', 'laktos'),
      ('2 dl non lactose-free milk', 'laktos'),
      ('400 g pasta, ej glutenfri', 'gluten'),
      ('8 tortilla, inte glutenfri', 'gluten'),
      ('2 dl ej GF flour', 'gluten'),
    ]) {
      expect(
        await status(row, allergen),
        isIn([TriState.unknown, TriState.contains]),
        reason: row,
      );
    }
  });

  test('one uncertain row decides over a certain one', () async {
    final result = await tagged(['1 dl laktosfri mjölk', '1 dl LF mjölk']);
    expect(result.allergenStatus['laktos'], TriState.unknown);
  });

  test(
    'an uncertain alternative is no pick for the one who avoids it',
    () async {
      for (final (row, free) in [
        ('2 dl grädde eller laktosfri grädde', true),
        ('2 dl grädde eller LF grädde', false),
      ]) {
        final lines = (await tagged([row])).lineChoices!.lines;
        final last = lines.single.alternatives.last;
        expect(last.allergens.contains('laktos'), !free, reason: row);
      }
    },
  );

  test('the word itself is free as before, and other allergens too', () async {
    for (final row in [
      ...['2 dl laktosfri mjölk', 'laktosfri mjölk (LF)'],
      ...['LF mjölk (laktosfri)', '2 dl lactose-free milk'],
    ]) {
      expect(await status(row, 'laktos'), TriState.free, reason: row);
    }
    for (final row in ['400 g GF pasta', '400 g glutenfri pasta']) {
      expect(await status(row, 'gluten'), TriState.free, reason: row);
    }
    expect(await status('2 dl LF mjölk', 'gluten'), TriState.free);
  });

  test(
    '"minus L" before another food is never free of gluten or lactose',
    () async {
      for (final (row, allergen) in [
        ('2 dl minus L pasta', 'gluten'),
        ('2 dl minus L pasta', 'laktos'),
        ('2 dl minus L färsk pasta', 'gluten'),
        ('2 dl minus L färsk pasta', 'laktos'),
        ('2 dl minus L kokt pasta', 'gluten'),
        ('2 dl minus L hackad pasta', 'gluten'),
        ('2 dl minus l pasta', 'gluten'),
        ('2 dl minus L pasta plus salt', 'gluten'),
        ('2 dl minus L grädde', 'laktos'),
        ('2 dl minus L bröd', 'gluten'),
      ]) {
        expect(
          await status(row, allergen),
          isIn([TriState.unknown, TriState.contains]),
          reason: row,
        );
      }
      expect(await status('2 dl minus L', 'laktos'), TriState.free);
      expect(await status('2 dl minus L mjölk', 'laktos'), TriState.free);
      expect(await status('2 dl minus L mjölk', 'mjölk'), TriState.contains);
    },
  );

  test(
    'a negated unsure code overrides a free-from word on the same line',
    () async {
      for (final (row, allergen) in [
        ('laktosfri mjölk (ej L)', 'laktos'),
        ('laktosfri mjölk (ej LF)', 'laktos'),
        ('laktosfri mjölk, ej LF', 'laktos'),
        ('laktosfri mjölk, inte LF', 'laktos'),
        ('laktosfri mjölk, ej L', 'laktos'),
        ('LF mjölk (laktosfri), ej LF', 'laktos'),
        ('laktosfri mjölk (ej Lfri)', 'laktos'),
        ('laktosfri mjölk (ej L-fri)', 'laktos'),
        ('glutenfri pasta (ej G)', 'gluten'),
        ('glutenfri pasta, ej Gfri', 'gluten'),
        ('glutenfri pasta (ej GF)', 'gluten'),
        ('glutenfri pasta (ej G-fri)', 'gluten'),
      ]) {
        expect(
          await status(row, allergen),
          isIn([TriState.unknown, TriState.contains]),
          reason: row,
        );
      }
      // Cross-allergen negation does not unset the other claim.
      expect(await status('laktosfri mjölk (ej G)', 'laktos'), TriState.free);
      expect(
        await status('glutenfri pasta, ej laktosfri', 'gluten'),
        TriState.free,
      );
    },
  );
}
