import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_support/base_unit_test.dart';

const _structured = '''Krämig pasta

Ingredienser:
300 g pasta
2 dl grädde
1 vitlöksklyfta

Gör så här:
Koka pastan enligt paketet.
Fräs vitlöken och häll i grädden, låt puttra.''';

const _runTogether =
    'Snabba donuts i ugn Du behöver: 3 dl mjöl 1 dl socker 1,5 dl mjölk 2 tsk '
    'bakpulver 1 uppvispat ägg 1 msk smält smör Vispa ihop alla ingredienser. '
    'Grädda mitt i ugnen i ca 10 min.';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<Recipe?> read(String text, {String? fallbackTitle}) =>
      CaptionRulesReader().read(
        text,
        artefactType: SourceArtefactType.tiktokCaption,
        sourceUrl: 'https://www.tiktok.com/@a/video/1',
        fallbackTitle: fallbackTitle,
      );

  test('a caption laid out as a recipe is read without AI, keeping the raw '
      'caption and the post it came from', () async {
    final recipe = await read(_structured);

    expect(recipe, isNotNull);
    expect(recipe!.title, 'Krämig pasta');
    expect(recipe.ingredients, hasLength(3));
    expect(recipe.instructions, isNotEmpty);
    expect(recipe.sourceUrl, 'https://www.tiktok.com/@a/video/1');
    expect(recipe.core.sourceArtefact?.type, SourceArtefactType.tiktokCaption);
    expect(recipe.core.sourceArtefact?.payload, _structured);
  });

  test('a caption of hashtags finds no recipe, although the text parser '
      'calls it a success', () async {
    expect(
      await read('Bästa pastan jag gjort! Följ för mer #pasta #middag'),
      isNull,
    );
  });

  test('steps without ingredients find no recipe', () async {
    expect(
      await read(
        'Krämig pasta på 15 min. Koka pastan, fräs vitlök i smör, häll i '
        'grädde och parmesan, blanda. Klart! #pasta',
      ),
      isNull,
    );
  });

  test(
    'a title made from a hashtag line gives way to the fallback title',
    () async {
      final recipe = await read(
        '#pasta #middag\n\n$_structured'.replaceFirst('Krämig pasta\n\n', ''),
        fallbackTitle: 'Krämig pasta',
      );

      expect(recipe, isNotNull);
      expect(recipe!.title, 'Krämig pasta');
    },
  );

  test('a caption that sends the reader elsewhere for the whole recipe is not '
      'read as one', () async {
    expect(
      await read('$_structured\n\nHela receptet finns på bloggen'),
      isNull,
    );
  });

  test(
    'junk is gone, and an amount of something sold under a name stays',
    () async {
      final recipe = await read(
        _structured.replaceFirst(
          '1 vitlöksklyfta',
          '1 vitlöksklyfta\n200 g @philadelphiasverige\n'
              'Följ mig för mer!',
        ),
      );
      final rows = recipe!.ingredients.join('\n').toLowerCase();
      expect(rows, contains('200 g @philadelphiasverige'));
      expect(recipe.ingredients.join(), isNot(contains('Följ')));
    },
  );

  group('a list whose rows have run together', () {
    test('is told apart from one that has its line breaks', () {
      expect(CaptionRulesReader.isRunTogether(_runTogether), isTrue);
      expect(CaptionRulesReader.isRunTogether(_structured), isFalse);
      expect(
        CaptionRulesReader.isRunTogether(
          'Kaka\n1 cup (240 ml) mjölk och 2 tbsp (30 g) smör\nVispa ihop.',
        ),
        isFalse,
        reason: 'two units for one row are one amount',
      );
      expect(
        CaptionRulesReader.isRunTogether(
          '3 dl mjöl\n1 dl socker\n2 dl mjölk\n50 g smör\n'
          'Blanda 3 dl mjöl, 1 dl socker och 2 dl mjölk.',
        ),
        isFalse,
        reason: 'one step naming amounts does not hold most of them',
      );
    });

    test('is recognised with fractions, without units and on few lines', () {
      for (final text in [
        'Donuts\nBehövs: 3 dl mjöl ½ dl mjölk 1½ tsk salt 1 ägg\nVispa.\nSe.',
        'Pytt Du behöver: 3 ägg 2 lökar 1 gurka Stek allt i smör.',
        'Pytt Du behöver: 3 ägg 2 lökar 1 gurka Stek allt.\n\n#pytt',
      ]) {
        expect(CaptionRulesReader.isRunTogether(text), isTrue, reason: text);
      }
    });

    test(
      'is not read by the rules, which would have dropped the egg',
      () async {
        // The premise: the text parser alone accepts the line.
        final parsed = await TextImportStrategy().import(
          _runTogether,
          options: {TextImportStrategy.postTextOption: true},
        );
        expect(CaptionRulesReader.foundRecipe(parsed), isTrue);
        expect(parsed.recipe!.ingredients.join(), isNot(contains('ägg')));

        expect(await read(_runTogether), isNull);
        expect(
          await CaptionRulesReader().readUnstored(
            _runTogether,
            title: 'Donuts',
            sourceUrl: 'https://www.tiktok.com/@a/video/1',
          ),
          isNull,
        );
      },
    );
  });

  test('a re-read of a post drops the emojis from its title', () async {
    const text =
        'Krämig pasta ⭐\nIngredienser:\n2 dl grädde\n400 g pasta\n'
        'Gör så här:\nKoka pastan.';
    Future<String?> title(Map<String, dynamic>? options) async =>
        (await TextImportStrategy().import(
          text,
          options: options,
        )).recipe?.title;

    expect(
      await title({TextImportStrategy.postTextOption: true}),
      'Krämig pasta',
    );
    expect(await title(null), contains('⭐'));
  });

  group('holdsRecipe', () {
    Recipe recipeWith(List<String> ingredients, List<String> steps) =>
        Recipe.personal(
          title: 'x',
          description: '',
          mealType: 'dinner',
          ingredients: ingredients,
          instructions: steps,
        );

    test('needs at least two ingredients and one step', () {
      expect(
        CaptionRulesReader.holdsRecipe(recipeWith(['a', 'b'], ['c'])),
        isTrue,
      );
      expect(
        CaptionRulesReader.holdsRecipe(recipeWith(['a'], ['c'])),
        isFalse,
      );
      expect(
        CaptionRulesReader.holdsRecipe(recipeWith(['a', 'b'], [])),
        isFalse,
      );
      expect(CaptionRulesReader.holdsRecipe(null), isFalse);
    });

    test('blank lines count as nothing', () {
      expect(
        CaptionRulesReader.holdsRecipe(recipeWith(['a', ' '], ['c'])),
        isFalse,
      );
      expect(
        CaptionRulesReader.holdsRecipe(recipeWith(['a', 'b'], [' '])),
        isFalse,
      );
    });

    test('a failed read never counts, whatever recipe it carries', () {
      expect(
        CaptionRulesReader.foundRecipe(ImportResult.failure('nej')),
        isFalse,
      );
    });
  });

  test('a blog text around a recipe adds no ingredient and no step', () async {
    final recipe = await CaptionRulesReader().read(
      '''
One pot pasta med korv ⭐

Hej och välkomna! Idag lagar jag en av familjens favoriter.

Recept
4 portioner

400 g pasta
2 dl grädde
1 st lök

Gör så här:
Skala och hacka löken.
Knåda ihop resten.
Servera med parmesan.

Vad är din favoritpasta?
\uFFFD
Jag heter Anna och lagar mat för hela familjen varje vecka.
© 2026 Testkocken. All rights reserved.''',
      artefactType: SourceArtefactType.tiktokCaption,
      sourceUrl: 'https://www.tiktok.com/@t/video/1',
    );
    expect(recipe?.title, 'One pot pasta med korv');
    expect(recipe?.ingredients, ['400 g pasta', '2 dl grädde', '1 st lök']);
    expect(recipe?.instructions, [
      'Skala och hacka löken.',
      'Knåda ihop resten.',
      'Servera med parmesan.',
    ]);
  });

  test('a list under a question keeps the foods without an amount', () async {
    final recipe = await CaptionRulesReader().read(
      'Pancakes\nWhat you need?\n3 eggs\nMilk\nSalt\nInstructions:\n'
      'Whisk everything together.\nFry in butter.',
      artefactType: SourceArtefactType.instagramCaption,
      sourceUrl: 'https://www.instagram.com/p/x/',
    );
    expect(recipe?.ingredients.join(' ').toLowerCase(), contains('milk'));
  });
}
