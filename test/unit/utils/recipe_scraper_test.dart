/// Unit tests for RecipeScraper - Advanced recipe extraction from HTML content
///
/// Tests comprehensive recipe extraction including:
/// - JSON-LD structured data parsing
/// - Microdata format parsing
/// - Recipe field extraction (name, ingredients, instructions, etc.)
/// - Multi-format support
/// - Error handling and recovery
/// - Edge cases and malformed HTML
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

// Production imports
import 'package:butlery/utils/recipe_scraper.dart';

// Test infrastructure
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';

void main() {
  group('RecipeScraper', () {
    setUpAll(() async {
      // Initialize test infrastructure once for all tests
      await BaseUnitTest.setupUnit();
    });

    setUp(() async {
      // Initialize service locator for each test
      await TestServiceLocator.initialize();
    });

    tearDown(() async {
      // Reset mocks and service locator after each test
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      // Final cleanup after all tests
      await BaseUnitTest.teardownUnit();
    });

    group('JSON-LD Extraction', () {
      test('should extract recipe from single JSON-LD object', () {
        const html = '''
        <html>
          <head>
            <script type="application/ld+json">
            {
              "@type": "Recipe",
              "name": "Swedish Meatballs",
              "recipeIngredient": ["500g ground beef", "1 onion", "2 dl cream"],
              "recipeInstructions": ["Mix ingredients", "Form balls", "Fry until golden"],
              "recipeYield": "4 servings",
              "totalTime": "PT30M",
              "image": "https://example.com/meatballs.jpg"
            }
            </script>
          </head>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['@type'], equals('Recipe'));
        expect(result['name'], equals('Swedish Meatballs'));
        expect(result['recipeIngredient'], hasLength(3));
        expect(result['recipeIngredient'][0], equals('500g ground beef'));
        expect(result['recipeInstructions'], hasLength(3));
        expect(result['recipeInstructions'][0], equals('Mix ingredients'));
        expect(result['recipeYield'], equals('4 servings'));
        expect(result['totalTime'], equals('PT30M'));
        expect(result['image'], equals('https://example.com/meatballs.jpg'));
      });

      test('should extract recipe from JSON-LD array', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          [
            {
              "@type": "Organization",
              "name": "Recipe Site"
            },
            {
              "@type": "Recipe",
              "name": "Kladdkaka",
              "recipeIngredient": ["100g butter", "2 eggs", "3 dl sugar"],
              "recipeInstructions": ["Melt butter", "Mix all", "Bake 15 min"]
            }
          ]
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['@type'], equals('Recipe'));
        expect(result['name'], equals('Kladdkaka'));
        expect(result['recipeIngredient'], hasLength(3));
        expect(result['recipeIngredient'][1], equals('2 eggs'));
      });

      test('should handle case-insensitive script tag', () {
        const html = '''
        <html>
          <SCRIPT TYPE="application/ld+json">
          {
            "@type": "Recipe",
            "name": "Test Recipe"
          }
          </SCRIPT>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Test Recipe'));
      });

      test('should skip non-Recipe JSON-LD objects', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@type": "Organization",
            "name": "Not a Recipe"
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNull);
      });

      test('should handle malformed JSON gracefully', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@type": "Recipe",
            "name": "Broken JSON",
            // Invalid comment in JSON
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNull);
      });

      // BUT-2697: a site that writes its description straight into the JSON
      // leaves raw line breaks inside the strings.
      test('reads a block with raw control characters in its strings', () {
        const html = '''
<html><script type="application/ld+json">
{"@type": "Recipe",
 "name": "Kladdig\tkaka",
 "recipeIngredient": ["2 dl mjöl", "1 msk \\"grov\\" senap"],
 "recipeInstructions": ["Rör ihop,
grädda sedan."]}
</script></html>''';

        final result = extractRecipeFromHtml(html);

        expect(result!['name'], 'Kladdig\tkaka');
        expect(result['recipeIngredient'], ['2 dl mjöl', '1 msk "grov" senap']);
        expect(result['recipeInstructions'], ['Rör ihop,\ngrädda sedan.']);
      });

      test('decodeJsonLd leaves valid JSON alone and refuses broken', () {
        expect(decodeJsonLd(r'{"a": "b\n\\"}'), {'a': 'b\n\\'});
        expect(() => decodeJsonLd('{"a": "b\n"'), throwsFormatException);
        expect(() => decodeJsonLd('<p>\n</p>'), throwsFormatException);
      });

      test('should find Recipe in multiple JSON-LD scripts', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": "WebSite", "name": "Site"}
          </script>
          <script type="application/ld+json">
          {
            "@type": "Recipe",
            "name": "Found Recipe"
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Found Recipe'));
      });
    });

    group('BUG-9: @graph JSON-LD pattern', () {
      test('should extract Recipe from @graph wrapper', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@context": "https://schema.org",
            "@graph": [
              {
                "@type": "WebSite",
                "name": "Recipe Blog"
              },
              {
                "@type": "Recipe",
                "name": "Kanelbullar",
                "recipeIngredient": ["50g jäst", "3 dl mjölk", "150g smör"],
                "recipeInstructions": ["Lös jästen", "Blanda degen", "Grädda"]
              },
              {
                "@type": "Organization",
                "name": "Baking Corp"
              }
            ]
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['@type'], equals('Recipe'));
        expect(result['name'], equals('Kanelbullar'));
        expect(result['recipeIngredient'], hasLength(3));
        expect(result['recipeIngredient'][0], equals('50g jäst'));
        expect(result['recipeInstructions'], hasLength(3));
      });

      test('a recipe held by the article around it is found', () {
        for (final holder in ['recipe', 'mainEntity']) {
          final result = extractRecipeFromHtml(
            '<html><script type="application/ld+json">'
            '{"@type": "NewsArticle", "name": "Nyheter", "$holder": '
            '{"@type": "Recipe", "name": "Linsgryta", '
            '"recipeIngredient": ["2 dl linser"]}}</script></html>',
          );

          expect(result?['name'], 'Linsgryta', reason: holder);
        }
      });

      test('should return null for @graph without Recipe type', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@context": "https://schema.org",
            "@graph": [
              {
                "@type": "WebSite",
                "name": "Just a Blog"
              },
              {
                "@type": "Organization",
                "name": "Some Corp"
              }
            ]
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNull);
      });

      test('should prefer direct Recipe over @graph when both exist', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@type": "Recipe",
            "name": "Direct Recipe"
          }
          </script>
          <script type="application/ld+json">
          {
            "@graph": [
              {
                "@type": "Recipe",
                "name": "Graph Recipe"
              }
            ]
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        // Direct Recipe is found first since scripts are iterated in order
        expect(result!['name'], equals('Direct Recipe'));
      });

      test('should handle @graph with empty list', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@context": "https://schema.org",
            "@graph": []
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNull);
      });
    });

    group('URL-format and array-wrapped @type', () {
      test('should match URL-format @type with https', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": "https://schema.org/Recipe", "name": "URL Type Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNotNull);
        expect(result!['name'], equals('URL Type Recipe'));
      });

      test('should match URL-format @type with http', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": "http://schema.org/Recipe", "name": "HTTP Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNotNull);
        expect(result!['name'], equals('HTTP Recipe'));
      });

      test('should match array-wrapped @type ["Recipe"]', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": ["Recipe"], "name": "Array Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNotNull);
        expect(result!['name'], equals('Array Recipe'));
      });

      test('should match array-wrapped URL-format @type', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": ["https://schema.org/Recipe"], "name": "Array URL Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNotNull);
        expect(result!['name'], equals('Array URL Recipe'));
      });

      test('should match URL-format @type inside @graph', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@context": "https://schema.org",
            "@graph": [
              {"@type": "WebSite", "name": "Blog"},
              {"@type": "https://schema.org/Recipe", "name": "Graph URL Recipe"}
            ]
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNotNull);
        expect(result!['name'], equals('Graph URL Recipe'));
      });

      test('should match Microdata with https schema.org URL', () {
        const html = '''
        <html>
          <div itemscope itemtype="https://schema.org/Recipe">
            <h1 itemprop="name">HTTPS Microdata Recipe</h1>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNotNull);
        expect(result!['name'], equals('HTTPS Microdata Recipe'));
      });
    });

    group('JSON-LD attribute quoting variants', () {
      test('should extract recipe from single-quoted type attribute', () {
        const html = '''
        <html>
          <script type='application/ld+json'>
          {"@type": "Recipe", "name": "Single Quote Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Single Quote Recipe'));
      });

      test('should extract recipe from unquoted type attribute', () {
        const html = '''
        <html>
          <script type=application/ld+json>
          {"@type": "Recipe", "name": "Unquoted Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Unquoted Recipe'));
      });

      test('existing double-quoted type attribute still works', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": "Recipe", "name": "Double Quote Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Double Quote Recipe'));
      });
    });

    group('Microdata Extraction', () {
      test('should extract complete recipe from Microdata', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <h1 itemprop="name">Pannkakor</h1>
            <span itemprop="recipeIngredient">3 dl mjölk</span>
            <span itemprop="recipeIngredient">2 ägg</span>
            <span itemprop="recipeIngredient">1.5 dl mjöl</span>
            <div itemprop="recipeInstructions">Vispa samman mjölk och ägg</div>
            <div itemprop="recipeInstructions">Tillsätt mjöl</div>
            <span itemprop="recipeYield">4 portioner</span>
            <time itemprop="totalTime" content="PT20M">20 minuter</time>
            <img itemprop="image" src="/pannkakor.jpg" />
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['@type'], equals('Recipe'));
        expect(result['name'], equals('Pannkakor'));
        expect(result['recipeIngredient'], hasLength(3));
        expect(result['recipeIngredient'][0], equals('3 dl mjölk'));
        expect(result['recipeInstructions'], hasLength(2));
        expect(
          result['recipeInstructions'][0],
          equals('Vispa samman mjölk och ägg'),
        );
        expect(result['recipeYield'], equals('4 portioner'));
        expect(result['totalTime'], equals('PT20M'));
        expect(result['image'], equals('/pannkakor.jpg'));
      });

      test('should handle nested instruction elements', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <div itemprop="recipeInstructions">
              <li>Step 1</li>
              <li>Step 2</li>
              <p>Step 3</p>
              <span>Step 4</span>
            </div>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['recipeInstructions'], hasLength(4));
        expect(result['recipeInstructions'][0], equals('Step 1'));
        expect(result['recipeInstructions'][1], equals('Step 2'));
        expect(result['recipeInstructions'][2], equals('Step 3'));
        expect(result['recipeInstructions'][3], equals('Step 4'));
      });

      test('should handle instructions without nested elements', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <div itemprop="recipeInstructions">Mix everything and bake</div>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['recipeInstructions'], hasLength(1));
        expect(
          result['recipeInstructions'][0],
          equals('Mix everything and bake'),
        );
      });

      test('should extract image from content attribute', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <meta itemprop="image" content="https://example.com/recipe.jpg" />
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['image'], equals('https://example.com/recipe.jpg'));
      });

      test('should extract totalTime from text when no content attribute', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <span itemprop="totalTime">30 minutes</span>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['totalTime'], equals('30 minutes'));
      });

      test('should handle empty ingredient and instruction elements', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <span itemprop="recipeIngredient"></span>
            <span itemprop="recipeIngredient">   </span>
            <span itemprop="recipeIngredient">Valid ingredient</span>
            <div itemprop="recipeInstructions">   </div>
            <div itemprop="recipeInstructions">Valid instruction</div>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['recipeIngredient'], hasLength(1));
        expect(result['recipeIngredient'][0], equals('Valid ingredient'));
        expect(result['recipeInstructions'], hasLength(1));
        expect(result['recipeInstructions'][0], equals('Valid instruction'));
      });
    });

    group('Priority and Fallback', () {
      test('should prioritize JSON-LD over Microdata', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {
            "@type": "Recipe",
            "name": "JSON-LD Recipe"
          }
          </script>
          <div itemscope itemtype="http://schema.org/Recipe">
            <h1 itemprop="name">Microdata Recipe</h1>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('JSON-LD Recipe'));
      });

      test('should fall back to Microdata when JSON-LD not found', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <h1 itemprop="name">Microdata Only</h1>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Microdata Only'));
      });

      Map<String, dynamic> microdata(String inside) => extractRecipeFromHtml(
        '<div itemscope itemtype="http://schema.org/Recipe">'
        '<h1 itemprop="name">Linsgryta</h1>$inside</div>',
      )!;

      test('a step with its text in a box of its own is read once', () {
        expect(
          microdata(
            '<ol itemprop="recipeInstructions">'
            '<li><span itemprop="text">Skala löken.</span></li>'
            '<li><p>Koka <span>linserna</span>.</p></li></ol>',
          )['recipeInstructions'],
          ['Skala löken.', 'Koka linserna.'],
        );
      });

      test('a box around several steps gives each of them', () {
        expect(
          microdata(
            '<span itemprop="recipeInstructions"><span><p>Skala löken.</p>'
            '<p>Koka linserna.</p></span></span>',
          )['recipeInstructions'],
          ['Skala löken.', 'Koka linserna.'],
        );
      });

      test('a box that says more than the boxes in it is kept whole', () {
        expect(
          microdata(
            '<ol itemprop="recipeInstructions">'
            '<li>Skala löken. <p>Koka linserna.</p></li></ol>',
          )['recipeInstructions'],
          ['Skala löken. Koka linserna.'],
        );
      });

      test('the page says the portions its data lacks, but no row does', () {
        const rows =
            '<ul><li itemprop="recipeIngredient">4 portioner ris</li></ul>';
        expect(
          microdata('$rows<h3>6 portioner linsgryta</h3>')['recipeYield'],
          '6',
        );
        expect(microdata(rows)['recipeYield'], isNull);
      });

      test('should use first Microdata recipe if multiple exist', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <h1 itemprop="name">First Recipe</h1>
          </div>
          <div itemscope itemtype="http://schema.org/Recipe">
            <h1 itemprop="name">Second Recipe</h1>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('First Recipe'));
      });
    });

    group('Edge Cases', () {
      test('should handle empty HTML', () {
        const html = '';
        final result = extractRecipeFromHtml(html);
        expect(result, isNull);
      });

      test('should handle HTML without recipe data', () {
        const html = '''
        <html>
          <body>
            <h1>Regular Web Page</h1>
            <p>No recipe data here</p>
          </body>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);
        expect(result, isNull);
      });

      test('should handle minimal valid recipe', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          {"@type": "Recipe"}
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['@type'], equals('Recipe'));
      });

      test('should handle special characters in content', () {
        const html = r'''
        <html>
          <script type="application/ld+json">
          {
            "@type": "Recipe",
            "name": "Recipe with \"quotes\" & <tags>",
            "recipeIngredient": ["1/2 cup & 2 tsp"]
          }
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Recipe with "quotes" & <tags>'));
        expect(result['recipeIngredient'][0], equals('1/2 cup & 2 tsp'));
      });

      test('should handle whitespace in JSON-LD content', () {
        const html = '''
        <html>
          <script type="application/ld+json">
          
          
            {
              "@type": "Recipe",
              "name": "Spaced Recipe"
            }
          
          
          </script>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Spaced Recipe'));
      });

      test('should handle missing optional fields', () {
        const html = '''
        <html>
          <div itemscope itemtype="http://schema.org/Recipe">
            <h1 itemprop="name">Minimal Recipe</h1>
          </div>
        </html>
        ''';

        final result = extractRecipeFromHtml(html);

        expect(result, isNotNull);
        expect(result!['name'], equals('Minimal Recipe'));
        expect(result['recipeIngredient'], isEmpty);
        expect(result['recipeInstructions'], isEmpty);
        expect(result.containsKey('recipeYield'), isFalse);
        expect(result.containsKey('totalTime'), isFalse);
        expect(result.containsKey('image'), isFalse);
      });
    });
  });

  group('JSON-LD script type recognition (BUT-2020)', () {
    const body =
        '{"@type":"Recipe","name":"Kassler","recipeIngredient":'
        '["400 g kassler","150 g farskost","1 msk senap"],'
        '"recipeInstructions":[{"@type":"HowToStep","text":"Sla ihop."},'
        '{"@type":"HowToStep","text":"Grada."}]}';

    String pageWithScriptType(String typeAttribute) =>
        '<html><head><script type="$typeAttribute">$body</script>'
        '</head><body></body></html>';

    test('accepts the plain spelling', () {
      expect(
        extractRecipeFromHtml(pageWithScriptType('application/ld+json')),
        isNotNull,
      );
    });

    test('accepts an entity-encoded plus, hex or decimal', () {
      expect(
        extractRecipeFromHtml(pageWithScriptType('application/ld&#x2B;json')),
        isNotNull,
      );
      expect(
        extractRecipeFromHtml(pageWithScriptType('application/ld&#43;json')),
        isNotNull,
      );
    });

    test('accepts a media type carrying a parameter', () {
      // `; charset=utf-8` is legal and appears on real pages. Comparing the
      // whole attribute for equality would drop the page entirely.
      expect(
        extractRecipeFromHtml(
          pageWithScriptType('application/ld+json; charset=utf-8'),
        ),
        isNotNull,
      );
      expect(
        extractRecipeFromHtml(
          pageWithScriptType('APPLICATION/LD+JSON;charset=UTF-8'),
        ),
        isNotNull,
      );
    });

    test('rejects a type that merely starts the same way', () {
      // The essence must match in full — a longer media type is a different
      // media type, not a JSON-LD one with a suffix.
      expect(
        extractRecipeFromHtml(pageWithScriptType('application/ld+jsonx')),
        isNull,
      );
      expect(
        extractRecipeFromHtml(pageWithScriptType('text/javascript')),
        isNull,
      );
    });

    test('isJsonLdMediaType decides on the essence alone', () {
      expect(isJsonLdMediaType('application/ld+json'), isTrue);
      expect(isJsonLdMediaType('  application/ld+json  '), isTrue);
      expect(isJsonLdMediaType('application/ld+json;charset=utf-8'), isTrue);
      expect(isJsonLdMediaType('Application/LD+JSON'), isTrue);
      expect(isJsonLdMediaType(null), isFalse);
      expect(isJsonLdMediaType(''), isFalse);
      expect(isJsonLdMediaType('application/json'), isFalse);
    });
  });

  group('recipe data that leaves something out', () {
    Map<String, dynamic> read(String body, {String extra = ''}) =>
        extractRecipeFromHtml(
          '<html><head><script type="application/ld+json">'
          '{"@type":"Recipe","name":"Gryta",$extra'
          '"recipeInstructions":["Koka."]}</script></head>'
          '<body>$body</body></html>',
        )!;
    const rows =
        '<p>4</p><p>portioner</p><div><b>1&nbsp;st</b>&nbsp;lök</div>'
        '<div>2 dl linser</div><div>200 g räkor</div><div>salt</div>';
    String page(String rows) =>
        '<div><h3>Ingredienser</h3></div><div>$rows</div>'
        '<div><h3>Gör så här</h3><p>Koka.</p></div>';

    test('gets the rows the page shows under its heading', () {
      expect(read(page(rows))['recipeIngredient'], [
        '1 st lök',
        '2 dl linser',
        '200 g räkor',
        'salt',
      ]);
    });

    test('a card that says its name twice adds one row, and loses none', () {
      expect(
        read(
          page(
            '$rows<p>2 dl mandel mjölk</p><a href="/p">Fond</a><p>Mjölk</p>'
            '<a href="/p">Fond</a>',
          ),
        )['recipeIngredient'],
        [
          '1 st lök',
          '2 dl linser',
          '200 g räkor',
          'salt',
          '2 dl mandel mjölk',
          'Fond',
          'Mjölk',
        ],
      );
    });

    test('gets none when the page has two lists', () {
      expect(
        read(
          '${page(rows)}${page('<p>1 dl jordnötter</p>')}',
        )['recipeIngredient'],
        isNull,
      );
    });

    test('gets none when a heading or an unknown row could be left out', () {
      expect(
        read(
          page('$rows<h4>Till servering</h4><p>1 dl jordnötter</p>'),
        )['recipeIngredient'],
        isNull,
      );
      expect(
        read(page('<p>Lite pistagekräm</p>$rows'))['recipeIngredient'],
        isNull,
      );
    });

    test(
      'gets none when a sentence stands among them or the list is short',
      () {
        const sentence = '<p>Skölj linserna och koka dem i tjugo minuter.</p>';

        expect(read(page('$rows$sentence'))['recipeIngredient'], isNull);
        expect(
          read(page('<p>2 dl linser</p><p>salt</p>'))['recipeIngredient'],
          isNull,
        );
      },
    );

    test('keeps its own rows', () {
      expect(
        read(
          page(rows),
          extra: '"recipeIngredient":["1 lök"],',
        )['recipeIngredient'],
        ['1 lök'],
      );
    });

    const own = '"recipeIngredient":["2 dl linser"],';

    test('gets the servings that stand alone over its first row', () {
      const list = '<h3>Ingredienser</h3><p>4 portioner</p><p>2 dl linser</p>';

      expect(read(list, extra: own)['recipeYield'], '4 portioner');
      expect(
        read(list, extra: '$own"recipeYield":"6",')['recipeYield'],
        '6',
      );
    });

    test('gets no servings from another place or from talk', () {
      for (final body in const [
        '<p>2 dl linser</p><p>8 personer</p>',
        '<p>Är 4 portioner lagom?</p><p>2 dl linser</p>',
        '<p>8 personer</p><p>En<p>två<p>tre<p>fyra</p><p>2 dl linser</p>',
        '<p>8 personer</p>',
      ]) {
        expect(read(body, extra: own)['recipeYield'], isNull, reason: body);
      }
    });
  });

  group('a block the site closes wrong', () {
    test('is read without its loose commas and brackets', () {
      expect(decodeJsonLd('{"a": ["b, }", 1,],\n},\n}'), {
        'a': ['b, }', 1],
      });
    });

    test('is not read when more than brackets follows', () {
      expect(() => decodeJsonLd('{"a": 1} {"b": 2}'), throwsFormatException);
    });
  });

  group('a HowTo beside the recipe', () {
    String page(Map<String, Object?> recipe, int guides) => [
      jsonEncode({'@type': 'Recipe', 'name': 'Lax', ...recipe}),
      for (var i = 0; i < guides; i++)
        jsonEncode({
          '@type': 'HowTo',
          'step': [
            {
              '@type': 'HowToStep',
              'name': 'Potatis',
              'text': 'Skala potatisen.',
            },
          ],
        }),
    ].map((s) => '<script type="application/ld+json">$s</script>').join();
    List<String> steps(String html) => recipeInstructionTexts(
      extractRecipeFromHtml(html)!['recipeInstructions'],
    );

    test('is the method the recipe lacks', () {
      expect(steps(page({}, 1)), ['Skala potatisen.']);
    });

    test('is left when the recipe has steps, or there are two', () {
      expect(
        steps(
          page({
            'recipeInstructions': ['Koka laxen.'],
          }, 1),
        ),
        [
          'Koka laxen.',
        ],
      );
      expect(steps(page({}, 2)), isEmpty);
    });
  });
}
