/// BUT-2609 B.3: food a post names outside its ingredient rows must never
/// turn into "fritt från" it. Runs the real chain: the post read by the
/// rules, ingredient lookup over the committed register snapshot, tag
/// generation, and the verdict the app shows. The posts are invented.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/post_text/post_allergen_rows.dart';
import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../test_support/base_unit_test.dart';

void main() {
  late IngredientLookupService lookup;
  final generator = TagGenerator();

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    final raw =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    final firestore = FakeFirebaseFirestore();
    for (final record in raw.cast<Map<String, dynamic>>()) {
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(record['id'] as String)
          .set(record);
    }
    final repository = FirebaseIngredientRepository(firestore: firestore);
    await repository.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repository,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  tearDownAll(BaseUnitTest.teardownUnit);

  Future<Recipe> read(String post) async {
    final recipe = await CaptionRulesReader().readUnstored(
      post,
      title: 'Middag',
      sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
    expect(recipe, isNotNull, reason: 'the rules must read the post');
    return recipe!.copyWith(
      tagResult: generator.generate(
        ingredients: await lookup.lookupFromRaw(recipe.ingredients),
        recipe: recipe,
      ),
    );
  }

  String post({String group = '', String after = ''}) =>
      'Ingredienser:\n500 g potatis\n1 tsk salt\n$group\n'
      'Gör så här:\nKoka potatisen mjuk.\nBlanda allt och servera.\n$after';

  TriState shown(Recipe recipe, String allergen) =>
      AllergenVerdict.forAllergen(recipe, allergen).effective;

  Recipe plain(List<String> rows) => Recipe.personal(
    title: 'Middag',
    description: '',
    ingredients: rows,
    instructions: const ['Blanda.'],
    mealType: 'middag',
  );

  Future<Map<String, TriState>> tags(List<String> rows) async {
    final recipe = plain(rows);
    final tagged = recipe.copyWith(
      tagResult: generator.generate(
        ingredients: await lookup.lookupFromRaw(rows),
        recipe: recipe,
      ),
    );
    return {
      for (final allergen in AllergenConfig.allKeys)
        allergen: shown(tagged, allergen),
    };
  }

  test('the plain post reads as free from what the cases below add', () async {
    final recipe = await read(post());
    for (final allergen in ['sesam', 'jordnötter', 'trädnötter', 'mjölk']) {
      expect(shown(recipe, allergen), TriState.free, reason: allergen);
    }
  });

  group('is never shown as free from', () {
    for (final (name, text, allergen) in [
      (
        'a bare heading with a count',
        post(group: '\nSesamsås (4 port)\n1 dl vatten'),
        'sesam',
      ),
      (
        'a long bare heading',
        post(group: '\nTill den krämiga jordnötssåsen med lime\n1 dl vatten'),
        'jordnötter',
      ),
      (
        'a bare heading',
        post(group: '\nJordnötssås\n1 dl vatten'),
        'jordnötter',
      ),
      (
        'a trace warning',
        post(after: 'Kan innehålla spår av jordnötter.'),
        'jordnötter',
      ),
      ('a statement', post(after: 'Innehåller cashewnötter'), 'trädnötter'),
      ('an English statement', post(after: 'Contains: milk, egg'), 'mjölk'),
      (
        'an English trace warning',
        post(after: 'May contain traces of peanuts'),
        'jordnötter',
      ),
      (
        'a warning that goes on to say who it is not for',
        post(
          after: 'Innehåller jordnötter, så den passar inte för nötallergiker',
        ),
        'jordnötter',
      ),
      (
        'an English warning that goes on to say who it is not for',
        post(after: 'Contains peanuts, so not suitable for nut allergies'),
        'jordnötter',
      ),
      (
        'the second food of a list',
        post(after: 'Contains: milk, egg'),
        'ägg',
      ),
      (
        'the food in the middle of a list',
        post(after: 'Innehåller jordnötter, mandel och ägg'),
        'trädnötter',
      ),
      (
        'gluten beside a row of gluten-free pasta',
        post(
          group: '300 g glutenfri pasta',
          after: 'Såsen innehåller gluten.',
        ),
        'gluten',
      ),
      (
        'milk beside a row of milk-free cream',
        post(group: '2 dl mjölkfri grädde', after: 'Innehåller mjölk'),
        'mjölk',
      ),
    ]) {
      test('$name: $allergen', () async {
        final recipe = await read(text);
        expect(
          shown(recipe, allergen),
          isNot(TriState.free),
          reason: '${recipe.ingredients}',
        );
      });
    }
  });

  test('the row keeps its place under its heading and the structured list '
      'stays aligned', () async {
    final recipe = await read(post(group: '\nJordnötssås\n1 dl vatten'));

    final rows = [for (final r in recipe.ingredients) r.toLowerCase()];
    expect(rows, contains('jordnötssås'));
    expect(
      rows.indexOf('jordnötssås'),
      lessThan(rows.indexWhere((r) => r.contains('vatten'))),
    );
    expect(
      recipe.structuredIngredients,
      hasLength(recipe.ingredients.length),
    );
  });

  test('a heading with a colon stays a heading (BUT-2626), and a statement '
      'about the same food still counts', () async {
    for (final heading in [
      'Räkor:',
      'Sesamsås:',
      'Till den krämiga jordnötssåsen:',
    ]) {
      final recipe = await read(post(group: '$heading\n1 dl vatten'));
      expect(
        recipe.ingredients,
        hasLength(3),
        reason: '$heading ${recipe.ingredients}',
      );
    }
    final stated = await read(
      post(group: 'Sesamsås:\n1 dl vatten', after: 'Innehåller sesam'),
    );
    expect(stated.ingredients, contains('sesam'));
  });

  test('a colon heading the AI worded its own way is not put back either', () {
    const water = RecipeIngredient(
      raw: '1 dl vatten',
      name: 'vatten',
      section: 'Sesamsås',
    );
    final kept = PostAllergenRows.keep(
      plain(['1 dl vatten']).copyWith(structuredIngredients: const [water]),
      'Till sesamsåsen:\n1 dl vatten',
    );
    expect(kept.added, isEmpty);
  });

  test('a section of its own is put back beside a colon heading for another '
      'sauce', () {
    const water = RecipeIngredient(
      raw: '1 dl vatten',
      name: 'vatten',
      section: 'Dressing med sesam',
    );
    final kept = PostAllergenRows.keep(
      plain(['1 dl vatten']).copyWith(structuredIngredients: const [water]),
      'Dressing:\n1 dl olja',
    );
    expect(kept.recipe.ingredients, contains('sesam'));
  });

  test('a label the colon rule keeps as an ingredient is put back', () {
    final kept = PostAllergenRows.keep(
      plain(['1 citron']),
      'Mjölk:\n1 citron',
    );
    expect(kept.recipe.ingredients.join(' ').toLowerCase(), contains('mjölk'));
  });

  test('a stated food reads as it does in a row of its own', () async {
    // Foods that tagging reads as another food behind "Innehåller".
    for (final food in [
      'rågsikt', 'hetvägg', 'lakrom', 'löksill', 'monodon', 'oatflakes', //
      'katrinplommon', 'andbröst', 'jordnötter', 'mjölk',
    ]) {
      final alone = await tags([food]);
      for (final text in [
        'Innehåller $food',
        'Kan innehålla spår av $food',
        'May contain $food',
      ]) {
        final rows = PostAllergenRows.keep(plain(['1 zorbino']), text);
        expect(
          await tags([rows.recipe.ingredients.last]),
          alone,
          reason: text,
        );
      }
    }
  });

  test('the food of an allergy word is a row that tagging reads', () async {
    final lost = <String>[];
    for (final (word, allergen) in [
      ('nöt', 'trädnötter'),
      ('jordnöts', 'jordnötter'),
      ('trädnöts', 'trädnötter'),
      ('cashewnöts', 'trädnötter'),
      ('mandel', 'trädnötter'),
      ('skaldjurs', 'skaldjur'),
      ('kräftdjurs', 'skaldjur'),
      ('blötdjurs', 'blötdjur'),
      ('mjölk', 'mjölk'),
      ('mjölkprotein', 'mjölk'),
      ('komjölks', 'mjölk'),
      ('laktos', 'laktos'),
      ('ägg', 'ägg'),
      ('soja', 'soja'),
      ('sesam', 'sesam'),
      ('fisk', 'fisk'),
      ('vete', 'gluten'),
      ('gluten', 'gluten'),
      ('selleri', 'selleri'),
      ('senaps', 'senap'),
      ('lupin', 'lupin'),
      ('sulfit', 'sulfiter'),
      ('nut ', 'trädnötter'),
      ('tree nut ', 'trädnötter'),
      ('peanut ', 'jordnötter'),
      ('milk ', 'mjölk'),
      ('dairy ', 'mjölk'),
      ('lactose ', 'laktos'),
      ('egg ', 'ägg'),
      ('soy ', 'soja'),
      ('sesame ', 'sesam'),
      ('fish ', 'fisk'),
      ('shellfish ', 'skaldjur'),
      ('wheat ', 'gluten'),
      ('celery ', 'selleri'),
      ('mustard ', 'senap'),
      ('lupin ', 'lupin'),
      ('sulphite ', 'sulfiter'),
    ]) {
      final text = word.endsWith(' ')
          ? 'Not for anyone with a ${word}allergy'
          : 'Ej för dig med ${word}allergi';
      final rows = PostAllergenRows.keep(plain(['1 citron']), text);
      final read = await tags(rows.recipe.ingredients);
      if (read[allergen] == TriState.free || !read.containsKey(allergen)) {
        lost.add('$text ${rows.recipe.ingredients} ${read[allergen]}');
      }
    }
    expect(lost, isEmpty);
  });

  test('a food the rows already hold is not added twice', () {
    final kept = PostAllergenRows.keep(
      plain(['200 g räkor', '1 citron']),
      'Räkor:\n200 g räkor\n1 citron\nInnehåller räkor',
    );
    expect(kept.added, isEmpty);
  });

  test(
    'a row that names another food does not stand in for the stated one',
    () {
      for (final (row, food) in [
        ('1 mjölksyrad gurka', 'mjölk'),
        ('500 g mandelpotatis', 'mandel'),
        ('2 dl havremjölk', 'mjölk'),
        ('1 dl jordnötter', 'nötter'),
        ('2 msk jordnötssmör', 'smör'),
        ('2 dl oat milk', 'milk'),
        ('2 dl hemp milk', 'milk'),
        ('2 tbsp peanut butter', 'butter'),
        ('200 g fet fisk', 'feta'),
      ]) {
        final kept = PostAllergenRows.keep(plain([row]), 'Innehåller $food');
        expect(kept.recipe.ingredients, [row, food]);
      }
    },
  );

  test('a row in another form of the food says it', () {
    for (final (row, food) in [
      ('500 g kyckling', 'kycklingen'),
      ('2 dl vispad grädde', 'grädde'),
      ('2 cups whole milk', 'milk'),
      ('4 large eggs', 'eggs'),
      ('2 msk mjölkpulver', 'mjölk'),
      ('1 msk sesamfrön', 'sesam'),
      ('100 g rostade mandlar', 'mandel'),
    ]) {
      final kept = PostAllergenRows.keep(plain([row]), 'Innehåller $food');
      expect(kept.added, isEmpty, reason: '$row $food');
    }
  });

  test('every food the app knows is put back from a heading and from a '
      'statement', () {
    // Names that stand for a part of a dish, not for what is in it.
    const parts = {
      'buljong', 'dressing', 'kryddblandning', 'sås', 'marinad', //
      'deg', 'glasyr', 'kryddor', 'frosting', 'sauce',
      // Swedish for "oh" before it is orange juice.
      'oj',
    };
    final lost = <String>[];
    // "Cheddar,engelsk ost" is a list, and is read as one.
    final names = {
      for (final name in KnownIngredients.all)
        if (name.contains(','))
          for (final piece in name.split(',')) ...PostFoodWords.foodsIn(piece)
        else
          name,
    };
    for (final food in names) {
      if (parts.contains(food) || food.contains(RegExp(r'\d'))) continue;
      // "Glutenfri bakmix" names what is not in it.
      if (PostFoodTokens.withoutFreeOf(food) != food) continue;
      for (final text in ['$food\n1 dl vatten', 'Innehåller $food']) {
        final rows = PostAllergenRows.keep(
          plain(['1 zorbino']),
          text,
        ).recipe.ingredients.join(' ').toLowerCase();
        if (!PostFoodWords.wordsOf(food).every(rows.contains)) lost.add(text);
      }
    }
    expect(lost, isEmpty);
  });

  test('a sentence that says the food is not there adds nothing', () {
    for (final line in [
      'Innehåller inte nötter',
      'Contains no nuts',
      'Fri från gluten och laktos',
      'Contains no milk, soy or eggs',
      'Innehåller varken mjölk, ägg eller nötter',
    ]) {
      final kept = PostAllergenRows.keep(plain(['1 citron']), line);
      expect(kept.added, isEmpty, reason: line);
    }
  });

  test('a free-of word in a row does not name the food', () {
    for (final (row, line) in [
      ('300 g glutenfri pasta', 'Innehåller gluten'),
      ('300 g gluten-free pasta', 'Contains gluten'),
      ('2 dl mjölkfri grädde', 'Innehåller mjölk'),
      ('300 g pasta utan ägg', 'Innehåller ägg'),
    ]) {
      final kept = PostAllergenRows.keep(plain([row]), line);
      expect(
        kept.recipe.ingredients.last,
        line.split(' ').last,
        reason: row,
      );
    }
  });

  test('a text about the dish adds what it states and no heading', () {
    final kept = PostAllergenRows.keep(
      plain(['300 g pasta']),
      'Jordnötssås\n2 dl grädde\nJag älskar mandel.\nInnehåller sesam.',
      onlyOutright: true,
    );
    expect(kept.recipe.ingredients, ['300 g pasta', 'sesam']);
  });

  test('one read ingredient and one put-back row are not a recipe', () async {
    final recipe = await CaptionRulesReader().readUnstored(
      'Ingredienser:\n500 g potatis\nGör så här:\nKoka potatisen.\n'
      'Innehåller cashewnötter',
      title: 'Middag',
      sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
    expect(recipe, isNull);
  });
}

class _NoUserIngredients extends Fake implements UserIngredientRepository {
  @override
  Future<IngredientData?> findByName(String userId, String name) async => null;
}
