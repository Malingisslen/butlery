/// BUT-2629: text around a recipe on a web page must not become ingredients,
/// and a page with no recipe must not become one. The pages are made up; the
/// first has the build of the page that failed: no Recipe JSON-LD, the recipe
/// first, then "Fler recept!", a travel guide and a recipe filter.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/repositories/site_config_repository.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/extraction/platform_detector.dart'
    show SourcePlatform;
import 'package:butlery/services/extraction/web_scraper.dart';

import '../parsing/_fake_local_recipe_cache.dart';

class _MockLlm extends Mock implements LlmService {}

class _MockScraper extends Mock implements WebScraper {}

/// Neighbouring entries share a block of lines; an empty entry ends it. Lines
/// that touch are what the line classifier pulls into one run.
String _page(Iterable<String> lines) =>
    '<!doctype html><html><head><title>Sida</title></head><body><p>'
    '${lines.map((l) => l.isEmpty ? '</p>\n<p>' : '$l<br>').join()}'
    '</p></body></html>';

const _recipeRows = [
  '150 g rotselleri',
  '150 g vitkål',
  '1 morot',
  '1 gul lök',
  '3 klyftor vitlök',
  '2 msk tomatpuré',
  '4 lagerblad',
  '2 burkar krossade tomater',
  '1,5 msk mörk sojasås',
  '2 portabellosvampar',
  '3 dl gröna linser',
  'Salt och svartpeppar efter smak',
  'Olivolja till stekning',
  '100 g växtbaserad färskost',
  '1 paket pastaskivor',
  'Olivolja',
];

const _recipe = [
  'Lasagne med linser',
  '',
  'Ingredienser, 8 portioner',
  '',
  ..._recipeRows,
  '',
  'Gör så här',
  '',
  '1. Börja med att skölja rotsakerna och löken. Finhacka alla grönsakerna.',
  '2. Fräs grönsakerna i rikligt med olivolja på medelvärme i en gryta.',
  '3. Tillsätt linserna och låt koka under lock på låg värme i en timme.',
  '4. Grädda lasagnen på 210 grader i ca 25 minuter tills den fått färg.',
];

List<String> _place(String name, String handle, String street) => [
  '',
  'Visa detta inlägg på Instagram',
  'Ett inlägg delat av $name (@$handle)',
  '',
  '$name – helt veganskt',
  '',
  'Namn: $name',
  'Adress: $street',
  'Typ: Helt vegansk ramen',
  'Instagram: @$handle',
  'Webb: $handle.example',
  '',
  'Det här var ett riktigt bra ställe och personalen var fantastisk.',
];

final _tail = [
  '',
  'Skriv ut receptet',
  '',
  'Fler recept!',
  '',
  'Kommentera gärna!',
  '',
  'Hej! Jag har precis kommit hem från några dagar i Påhittstad.',
  ..._place('Testkrogen', 'testkrogen', 'Provgatan 36'),
  ..._place('Kafé Exempel', 'kafe_exempel', 'Fantasivägen 23/m44'),
  '',
  'på vårt nyhetsbrev!',
  '',
  'Gör som',
  '0',
  '+',
  '',
  'Skribent',
  '',
  'Alla',
  'Test Testsson',
  'Prov Provsdotter',
  'Visa alla författare',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => registerFallbackValue(SourcePlatform.unknown));
  setUp(() {
    app_provider.ServiceLocator.reset();
    app_provider.ServiceLocator.initialize(DIContainer());
  });
  tearDown(app_provider.ServiceLocator.reset);

  /// The production chain, with the network, the headless browser and the AI
  /// replaced. [scraped] is what the headless browser reads as text.
  Future<ImportResult> import(
    Iterable<String> lines, {
    bool withParser = true,
    String? scraped,
    String? html,
  }) async {
    final source = html ?? _page(lines);
    final ingredients = IngredientParsingStrategy();
    final parser = RecipeParserService(
      getCurrentUserId: () => 'test-user',
      siteConfigRepository: SiteConfigRepository(
        firestore: FakeFirebaseFirestore(),
      ),
      llmService: _MockLlm(),
      ingredientStrategy: ingredients,
      cache: FakeLocalRecipeCache(),
    );
    await parser.init();
    final scraper = _MockScraper();
    when(() => scraper.fetchPage(any(), any())).thenAnswer(
      (_) async => scraped == null ? null : (html: source, text: scraped),
    );
    when(scraper.dispose).thenReturn(null);
    return UrlImportStrategy(
      recipeParser: () => withParser ? parser : null,
      ingredientStrategy: () => ingredients,
      httpClient: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(source),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      ),
      webScraperFactory: () => scraper,
      dnsLookup: (_) async => [InternetAddress('8.8.8.8')],
    ).import('https://recept.example/lasagne', options: {'skipLlm': true});
  }

  group('page text around the recipe', () {
    test('only the recipe rows become ingredients', () async {
      final result = await import([
        'Produkter',
        'Recept',
        'Kokböcker',
        'Om oss',
        '',
        ..._recipe,
        ..._tail,
      ]);

      expect(result.metadata?['successfulTier'], 'RuleBased');
      expect(result.recipe!.ingredients, _recipeRows);
    });
  });

  test('a post is read before all that the browser shows of its page', () async {
    const rows = ['Torsk', 'Citron, skivad', 'Salt och peppar'];
    const steps = [
      'Sätt ugnen på 200 grader.',
      'Krydda torsken med salt och peppar och lägg den i ett fat.',
      'Låt den bakas i ugnen i 15 minuter.',
    ];
    const more = [
      'Missa inte detta',
      'Test: ny luftfritös',
      '29 september 2026',
    ];
    final result = await import(
      const [],
      withParser: false,
      html:
          '<html><head><title>Ugnsbakad torsk - Sidan</title></head><body>'
          '<h1>Ugnsbakad torsk</h1><div class="entry-content">'
          '<h2>Ingredienser</h2><ul>${rows.map((r) => '<li>$r</li>').join()}</ul>'
          '<h2>Tillagning</h2>${steps.map((s) => '<p>$s</p>').join()}</div>'
          '<div>${more.map((m) => '<p>$m</p>').join()}</div></body></html>',
      scraped: [
        'Ugnsbakad torsk',
        'Ingredienser',
        ...rows,
        'Tillagning',
        ...steps,
        ...more,
      ].join('\n'),
    );

    expect(result.metadata?['successfulTier'], 'HtmlTextParse');
    expect(result.recipe!.ingredients, hasLength(rows.length));
    expect(result.recipe!.instructions.join(), isNot(contains('luftfritös')));
  });

  group('a row stands apart from its neighbours (BUT-2632)', () {
    /// Every row in a paragraph of its own, as a list of `<li>` reads.
    Iterable<String> apart(Iterable<String> lines) =>
        lines.where((l) => l.isNotEmpty).expand((l) => [l, '']);

    test('a blank line between the rows loses none of them', () async {
      final result = await import([
        'Produkter',
        'Om oss',
        '',
        ...apart(_recipe),
        ..._tail,
      ]);

      expect(result.metadata?['successfulTier'], 'RuleBased');
      expect(result.recipe!.ingredients, _recipeRows);
    });

    test('rows without amounts do not make the page a menu', () async {
      const rows = [
        '2 dl grädde',
        '1 dl mjölk',
        'Riven parmesan',
        'Räkor',
        'Smör till formen',
        'Salt',
        'Svartpeppar',
        'Persilja',
      ];
      final result = await import(
        apart([
          'Provgratäng',
          'Ingredienser (4 portioner)',
          ...rows,
          'Gör så här',
          'Blanda grädde och mjölk och häll över räkorna i formen.',
          'Grädda i ugnen i 20 minuter tills osten har smält.',
        ]),
      );

      expect(result.metadata?['successfulTier'], 'RuleBased');
      expect(result.recipe!.ingredients, rows);
    });
  });

  test(
    'short rows reach the recipe through the whole chain (BUT-2636)',
    () async {
      const rows = ['2 dl grädde', 'Ål', '🦐', 'Öl', '1 dl mjölk'];
      final result = await import([
        for (final line in [
          'Provgryta',
          'Ingredienser',
          ...rows,
          'Gör så här',
          'Blanda grädde och mjölk och häll över fisken i grytan.',
          'Låt koka i 20 minuter tills fisken är klar.',
        ]) ...[line, ''],
      ]);

      expect(result.metadata?['successfulTier'], 'RuleBased');
      expect(result.recipe!.ingredients, rows);
    },
  );

  test('component headings do not make the page a menu', () async {
    const parts = ['Botten:', 'Fyllning:', 'Glasyr:', 'Garnering:', 'Kräm:'];
    const rows = [
      '3 dl vetemjöl',
      '100 g smör',
      '2 dl grädde',
      'florsocker',
      'hasselnötter',
    ];
    final result = await import([
      'Provtårta',
      'Ingredienser',
      for (var i = 0; i < parts.length; i++) ...[parts[i], rows[i]],
      'Gör så här',
      'Blanda mjöl och smör och tryck ut degen i en form.',
      'Grädda bottnen i ugnen i 20 minuter och låt den svalna.',
    ]);

    expect(result.metadata?['successfulTier'], 'RuleBased');
    expect(result.recipe!.ingredients, rows);
  });

  group('a page with no recipe is not a recipe', () {
    const news = [
      'Påhittade Nyheter',
      'Stäng meny. Till startsidan för aktuellt.',
      'Gör en budget innan du handlar julklappar i år.',
      '21 december 2026',
      'Ta reda på vad som gäller när du byter en vara i butiken.',
      '18 december 2026',
      'Mål, domar och förelägganden',
      'Låt inte bedragare lura dig på pengar i mellandagarna.',
    ];

    for (final withParser in [true, false]) {
      test('a news page, parser ${withParser ? 'on' : 'off'}', () async {
        final result = await import(news, withParser: withParser);

        expect(result.isSuccess, isFalse);
        expect(result.recipe, isNull);
      });
    }

    test('a news page read by the headless browser', () async {
      final result = await import(news, scraped: news.join('\n'));

      expect(result.isSuccess, isFalse);
      expect(result.recipe, isNull);
    });

    test('a list of recipe names', () async {
      final result = await import(const [
        'Mat',
        'Lingonrulltårta',
        'Pasta puttanesca',
        'Kryddig lutfisk med knaprig fläsksida',
        'Lisas ugnspannkaka med kapris',
        'Ta en titt på våra bästa recept för helgen och hela veckan.',
        'Låt dig inspireras av säsongens bästa råvaror hos oss.',
      ]);

      expect(result.isSuccess, isFalse);
    });

    test('says why when nothing on the page can be used', () async {
      final result = await import(const [
        'Påhittade Nyheter',
        'Gör en budget innan du handlar julklappar i år.',
        'Ta reda på vad som gäller när du byter en vara i butiken.',
      ]);

      expect(result.errorCode, ImportErrorCode.noRecipeContent);
    });
  });

  group('a real recipe still passes', () {
    test('rows whose amounts the page draws elsewhere', () async {
      final result = await import(const [
        'Svamplasagne',
        'Ingredienser',
        'burkar krossade tomater',
        'olivolja',
        'gul lök',
        'riven parmesanost',
        'Gör så här',
        'Hacka löken och fräs den mjuk i olivoljan i en gryta.',
        'Tillsätt tomaterna och låt koka i 20 minuter.',
      ], withParser: false);

      expect(result.isSuccess, isTrue);
      expect(result.recipe!.ingredients, contains('riven parmesanost'));
    });
  });
}
