import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/extraction/web_scraper.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';

import '../../../import_gate/tag_gate.dart';

class _StubPersonalOps extends Mock implements PersonalRecipeOperations {}

class _MockScraper extends Mock implements WebScraper {}

String _schemaOrgPage({
  required String name,
  required String description,
  required List<String> ingredients,
  required List<String> instructions,
}) {
  final ld = jsonEncode({
    '@context': 'https://schema.org',
    '@type': 'Recipe',
    'name': name,
    'description': description,
    'recipeIngredient': ingredients,
    'recipeInstructions': [
      for (final step in instructions) {'@type': 'HowToStep', 'text': step},
    ],
  });
  return '<html><head><title>$name</title>'
      '<script type="application/ld+json">$ld</script>'
      '</head><body><h1>$name</h1></body></html>';
}

void main() {
  late TaggingService tagger;

  setUpAll(() async {
    tagger = (await buildTagger()).tagger;
  });

  ImportManager managerForHtml(String url, String html) =>
      ImportManager.withStrategies(
        _StubPersonalOps(),
        [
          UrlImportStrategy(
            httpClient: MockClient(
              (req) async => req.url.toString() == url
                  ? http.Response(
                      html,
                      200,
                      headers: {'content-type': 'text/html; charset=utf-8'},
                    )
                  : http.Response('', 404),
            ),
            webScraperFactory: () => _MockScraper(),
            dnsLookup: (_) async => [InternetAddress('8.8.8.8')],
            // pageLines left null -> rule path (enable_ai_page_lines OFF)
          ),
          TextImportStrategy(),
        ],
        links: ImportLinks(tagging: () => tagger),
      );

  group('Rule path (enable_ai_page_lines OFF) unmeasured allergens', () {
    test('Schema.org URL import with mandelflarn in step withholds free-from '
        'in preview and full tagging, without inventing rows', () async {
      const url = 'https://example.com/kycklinggryta';
      final html = _schemaOrgPage(
        name: 'Kycklinggryta',
        description: 'God gryta till vardags.',
        ingredients: const ['500 g kyckling', '2 dl grädde', '1 krm salt'],
        instructions: const [
          'Bryn kycklingen och häll i grädde.',
          'Serveras gärna med rostade mandelflarn.',
        ],
      );

      final imported = await managerForHtml(url, html).autoImport(url);
      expect(imported.isSuccess, isTrue);
      final recipe = imported.recipe!;

      // Never invents ingredient rows.
      expect(recipe.ingredients, [
        '500 g kyckling',
        '2 dl grädde',
        '1 krm salt',
      ]);

      // Preview tagging on import already withholds free-from.
      expect(recipe.tagResult, isNotNull);
      expect(recipe.tagResult!.allergenStatus['nötter'], TriState.unknown);
      expect(recipe.tagResult!.allergenStatus['gluten'], TriState.unknown);
      expect(recipe.tagResult!.allergenStatus['mjölk'], TriState.contains);
      expect(
        AllergenVerdict.forAllergen(recipe, 'nötter').effective,
        TriState.unknown,
      );

      // Full save-time tagging also withholds free-from, and recovers when added.
      final full = await tagger.generateTags(recipe);
      expect(full!.allergenStatus['nötter'], TriState.unknown);
      expect(full.allergenStatus['mjölk'], TriState.contains);

      final withAlmonds = recipe.copyWith(
        ingredients: [...recipe.ingredients, '50 g mandelflarn'],
      );
      final retagged = await tagger.generateTags(withAlmonds);
      expect(retagged!.allergenStatus['nötter'], TriState.contains);
      expect(retagged.allergenStatus['gluten'], TriState.free);
    });

    test('Schema.org URL import with allergen in title or description '
        'withholds free-from', () async {
      const titleUrl = 'https://example.com/lax-mandel';
      final titleHtml = _schemaOrgPage(
        name: 'Lax med mandelflarn',
        description: '',
        ingredients: const ['500 g kyckling', '1 gul lök', '1 krm salt'],
        instructions: const ['Stek kycklingen i panna.'],
      );
      final titleRes = await managerForHtml(
        titleUrl,
        titleHtml,
      ).autoImport(titleUrl);
      expect(titleRes.isSuccess, isTrue);
      expect(
        titleRes.recipe!.tagResult!.allergenStatus['nötter'],
        TriState.unknown,
      );

      const descUrl = 'https://example.com/chicken-walnut';
      final descHtml = _schemaOrgPage(
        name: 'Chicken stew',
        description: 'Top with walnut crumbs before serving.',
        ingredients: const ['500 g chicken', '1 onion', '5 g salt'],
        instructions: const ['Simmer until tender.'],
      );
      final descRes = await managerForHtml(
        descUrl,
        descHtml,
      ).autoImport(descUrl);
      expect(descRes.isSuccess, isTrue);
      expect(
        descRes.recipe!.tagResult!.allergenStatus['nötter'],
        TriState.unknown,
      );
    });

    test('TextImportStrategy via ImportManager withholds free-from when step '
        'mentions unmeasured allergen (Swedish & English)', () async {
      final manager = managerForHtml(
        'https://example.com/unused',
        '<html></html>',
      );

      const svText = '''
Kycklinggryta

Ingredienser:
500 g kyckling
1 gul lök
1 krm salt

Gör så här:
1. Bryn kycklingen med lök.
2. Serveras gärna med rostade mandelflarn.
''';
      final svRes = await manager.autoImport(svText);
      expect(svRes.isSuccess, isTrue);
      expect(svRes.recipe!.ingredients, [
        '500 g kyckling',
        '1 gul lök',
        '1 krm salt',
      ]);
      expect(
        svRes.recipe!.tagResult!.allergenStatus['nötter'],
        TriState.unknown,
      );
      expect(
        svRes.recipe!.tagResult!.allergenStatus['mjölk'],
        TriState.unknown,
      );

      const enText = '''
Chicken stew

Ingredients:
500 g chicken
1 onion
5 g salt

Instructions:
1. Brown the chicken and onion.
2. Serve with peanut sauce.
''';
      final enRes = await manager.autoImport(enText);
      expect(enRes.isSuccess, isTrue);
      expect(
        enRes.recipe!.tagResult!.allergenStatus['jordnötter'],
        TriState.unknown,
      );
      expect(
        enRes.recipe!.tagResult!.allergenStatus['gluten'],
        TriState.unknown,
      );
    });
  });
}
