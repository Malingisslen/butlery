/// Direct unit tests for [RecipeSiteParser] (BUT-1149 coverage burndown —
/// previously zero direct coverage).
///
/// Covers the parts of the abstract base class that hold real logic without
/// needing a live site: the Swedish difficulty detector, the text cleaner, and
/// the parseRecipe template method's control flow (JSON-LD miss → CSS fallback →
/// quality gate). Tiny concrete subclasses stand in for real site parsers so the
/// template method can be exercised in isolation. No mocks, no network.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/services/extraction/site_parsers/recipe_site_parser.dart';

/// A parser with no site-specific overrides — exercises the default no-op
/// enhanceRecipe / extractWithCssSelectors and the all-paths-fail branch.
class _NoopParser extends RecipeSiteParser {
  @override
  String get domain => 'example.test';
  @override
  String get siteName => 'Example';
}

/// A parser whose CSS fallback returns a recipe complete enough to pass the
/// minimum-quality gate (title + 3 ingredients + 2 instructions = 0.80).
class _CssFallbackParser extends RecipeSiteParser {
  _CssFallbackParser(this._recipe);
  final Map<String, dynamic>? _recipe;
  @override
  String get domain => 'example.test';
  @override
  String get siteName => 'Example';
  @override
  Map<String, dynamic>? extractWithCssSelectors(Document doc) => _recipe;
}

Map<String, dynamic> _completeRecipe() => {
  'name': 'Köttbullar',
  'recipeIngredient': ['500 g köttfärs', '1 ägg', '2 dl ströbröd'],
  'recipeInstructions': ['Blanda allt', 'Stek bullarna'],
};

void main() {
  group('extractDifficulty', () {
    final parser = _NoopParser();

    test('detects each Swedish difficulty level', () {
      expect(parser.extractDifficulty('Svårighetsgrad: Svår'), 'Svår');
      expect(parser.extractDifficulty('En avancerad rätt'), 'Avancerad');
      expect(parser.extractDifficulty('Medel'), 'Medel');
      expect(parser.extractDifficulty('Enkel vardagsmat'), 'Enkel');
      expect(parser.extractDifficulty('Lätt att laga'), 'Lätt');
    });

    test('is case-insensitive', () {
      expect(parser.extractDifficulty('SVÅR'), 'Svår');
    });

    test('returns null when no level is present', () {
      expect(parser.extractDifficulty('Köttbullar med potatismos'), isNull);
    });

    test('harder levels take precedence over easier ones', () {
      // "svår" is checked before "enkel", so the harder reading wins.
      expect(parser.extractDifficulty('inte enkel, snarare svår'), 'Svår');
    });
  });

  group('cleanSwedishText', () {
    final parser = _NoopParser();

    test('collapses whitespace and trims', () {
      expect(parser.cleanSwedishText('  hej   då  '), 'hej då');
    });

    test('normalizes smart quotes and em/en dashes', () {
      expect(parser.cleanSwedishText('“hoj”'), '"hoj"');
      expect(parser.cleanSwedishText('1–2'), '1-2');
      expect(parser.cleanSwedishText('a—b'), 'a-b');
    });

    test('preserves Swedish characters', () {
      expect(
        parser.cleanSwedishText('Köttbullar à la Åsa'),
        'Köttbullar à la Åsa',
      );
    });
  });

  group('default overrides', () {
    final parser = _NoopParser();

    test('enhanceRecipe returns the recipe unchanged', () {
      final recipe = {'name': 'x'};
      expect(parser.enhanceRecipe(recipe, Document()), same(recipe));
    });

    test('extractWithCssSelectors returns null by default', () {
      expect(parser.extractWithCssSelectors(Document()), isNull);
    });
  });

  group('parseRecipe template method', () {
    test('returns null when no JSON-LD and no CSS fallback', () {
      // Plain text has no structured data; default CSS fallback is null too.
      expect(_NoopParser().parseRecipe('inget recept här'), isNull);
    });

    test('surfaces a CSS-fallback recipe that meets minimum quality', () {
      final parser = _CssFallbackParser(_completeRecipe());
      final result = parser.parseRecipe('inget recept här');
      expect(result, isNotNull);
      expect(result!['name'], 'Köttbullar');
    });

    test('rejects a CSS-fallback recipe below the quality bar', () {
      // Title only (0.20) is well below the 0.80 minimum.
      final parser = _CssFallbackParser({'name': 'Bara en titel'});
      expect(parser.parseRecipe('inget recept här'), isNull);
    });
  });

  group('swedishTimeToIso8601', () {
    final parser = _NoopParser();

    test('minutes alone', () {
      expect(parser.swedishTimeToIso8601('30 minuter'), 'PT30M');
    });

    test('hours and minutes, any case', () {
      expect(parser.swedishTimeToIso8601('1 Timme 30 min'), 'PT1H30M');
    });

    test('a zero is matched but not written', () {
      expect(parser.swedishTimeToIso8601('0 min'), 'PT');
    });

    test('text without a number is null', () {
      expect(parser.swedishTimeToIso8601('en stund'), isNull);
    });
  });

  group('extractImage', () {
    final parser = _NoopParser();

    test('itemprop wins over every other selector', () {
      final doc = html_parser.parse(
        '<article><img src="https://x.se/article.jpg"></article>'
        '<div class="site-image"><img src="https://x.se/site.jpg"></div>'
        '<img itemprop="image" src="https://x.se/itemprop.jpg">',
      );
      expect(
        parser.extractImage(doc, siteImageSelector: '.site-image img'),
        'https://x.se/itemprop.jpg',
      );
    });

    test('the site selector is tried before the hero and article images', () {
      final doc = html_parser.parse(
        '<div class="recipe-hero"><img src="https://x.se/hero.jpg"></div>'
        '<div class="site-image"><img src="https://x.se/site.jpg"></div>',
      );
      expect(
        parser.extractImage(doc, siteImageSelector: '.site-image img'),
        'https://x.se/site.jpg',
      );
    });

    test('without a site selector the hero image is next', () {
      final doc = html_parser.parse(
        '<div class="site-image"><img src="https://x.se/site.jpg"></div>'
        '<div class="recipe-hero"><img src="https://x.se/hero.jpg"></div>',
      );
      expect(parser.extractImage(doc), 'https://x.se/hero.jpg');
    });

    test('data-src is used when src is missing', () {
      final doc = html_parser.parse(
        '<div class="recipe-image"><img data-src="https://x.se/lazy.jpg"></div>',
      );
      expect(parser.extractImage(doc), 'https://x.se/lazy.jpg');
    });

    test('a relative URL is skipped for the next selector', () {
      final doc = html_parser.parse(
        '<div class="recipe-image"><img src="/relative.jpg"></div>'
        '<article><img src="https://x.se/article.jpg"></article>',
      );
      expect(parser.extractImage(doc), 'https://x.se/article.jpg');
    });

    test('no image is null', () {
      expect(parser.extractImage(html_parser.parse('<p>inget</p>')), isNull);
    });
  });

  group('extractPortions', () {
    final parser = _NoopParser();

    test('a count of pieces in the running text keeps its unit, so it is not '
        'read as portions (R-43)', () {
      final text = parser.extractPortions(
        html_parser.parse('<p>Portioner: 26 stycken</p>'),
      );

      expect(text, '26 stycken');
      expect(readYield(text).portions, isNull);
    });

    for (final body in ['26 st', '10–12 stycken', '10 - 12 st']) {
      test('"Portioner: $body" in the running text is not portions', () {
        final text = parser.extractPortions(
          html_parser.parse('<p>Portioner: $body</p>'),
        );

        expect(readYield(text).portions, isNull);
      });
    }

    for (final body in ['5 dl', '2 liter', '20 bullar', '12 muffins']) {
      test('"Portioner: $body" in the running text keeps its unit', () {
        final text = parser.extractPortions(
          html_parser.parse('<p>Portioner: $body</p>'),
        );

        expect(readYield(text).makes, body);
      });
    }

    test('"st" opening a longer word is not a unit', () {
      final text = parser.extractPortions(
        html_parser.parse('<p>Portioner: 4 stora</p>'),
      );

      expect(readYield(text).portions, 4);
    });

    test('the site selector is tried after .recipe-portions', () {
      final doc = html_parser.parse(
        '<span itemprop="recipeYield">2</span>'
        '<span class="site-portions">6 portioner</span>'
        '<span class="recipe-portions">4  portioner</span>',
      );
      expect(
        parser.extractPortions(doc, sitePortionsSelector: '.site-portions'),
        '4 portioner',
      );
    });

    test('the site selector wins over itemprop', () {
      final doc = html_parser.parse(
        '<span itemprop="recipeYield">2</span>'
        '<span class="site-portions">6 portioner</span>',
      );
      expect(
        parser.extractPortions(doc, sitePortionsSelector: '.site-portions'),
        '6 portioner',
      );
    });

    test('without a site selector itemprop is next', () {
      final doc = html_parser.parse(
        '<span class="site-portions">6 portioner</span>'
        '<span itemprop="recipeYield">2</span>',
      );
      expect(parser.extractPortions(doc), '2');
    });

    test('an empty element is skipped for the next selector', () {
      final doc = html_parser.parse(
        '<span class="recipe-portions"> </span>'
        '<span class="portions">8</span>',
      );
      expect(parser.extractPortions(doc), '8');
    });

    test('falls back to the number after "Portioner:" in the page text', () {
      final doc = html_parser.parse('<p>Portioner: 3</p>');
      expect(parser.extractPortions(doc), '3');
    });

    test('nothing found is null', () {
      expect(parser.extractPortions(html_parser.parse('<p>inget</p>')), isNull);
    });
  });

  group('firstText', () {
    final parser = _NoopParser();

    test(
      'text exactly at the minimum length is refused, one longer passes',
      () {
        final doc = html_parser.parse('<h1>abc</h1>');
        expect(parser.firstText(doc, ['h1'], 3), isNull);
        expect(
          parser.firstText(html_parser.parse('<h1>abcd</h1>'), ['h1'], 3),
          'abcd',
        );
      },
    );

    test('a too-short match falls through to the next selector, cleaned', () {
      final doc = html_parser.parse(
        '<h1 class="t">Hej</h1><p class="d">  En   lång  rubrik </p>',
      );
      expect(parser.firstText(doc, ['.t', '.d'], 3), 'En lång rubrik');
    });
  });

  group('listTexts', () {
    final parser = _NoopParser();

    test('a selector matching only empty elements falls through', () {
      final doc = html_parser.parse(
        '<ul class="a"><li> </li><li></li></ul>'
        '<ul class="b"><li>2  dl mjölk</li><li> </li><li>1 ägg</li></ul>',
      );
      expect(parser.listTexts(doc, ['.a li', '.b li']), [
        '2 dl mjölk',
        '1 ägg',
      ]);
    });

    test('stops at the first selector that yields text', () {
      final doc = html_parser.parse(
        '<ul class="a"><li>smör</li></ul><ul class="b"><li>salt</li></ul>',
      );
      expect(parser.listTexts(doc, ['.a li', '.b li']), ['smör']);
    });

    test('nothing matched is an empty, growable list', () {
      final result = parser.listTexts(html_parser.parse('<p>x</p>'), ['li']);
      expect(result, isEmpty);
      result.add('ok');
      expect(result, ['ok']);
    });
  });

  group('firstTime', () {
    final parser = _NoopParser();

    test('an ISO content attribute is returned as is', () {
      final doc = html_parser.parse(
        '<meta itemprop="totalTime" content="PT1H15M">',
      );
      expect(parser.firstTime(doc, ['[itemprop="totalTime"]']), 'PT1H15M');
    });

    test('an ISO datetime attribute beats the element text', () {
      final doc = html_parser.parse(
        '<time class="t" datetime="PT20M">45 min</time>',
      );
      expect(parser.firstTime(doc, ['.t']), 'PT20M');
    });

    test('a non-ISO attribute falls back to converting the Swedish text', () {
      final doc = html_parser.parse(
        '<span class="t" content="30 min">1 timme 30 min</span>',
      );
      expect(parser.firstTime(doc, ['.t']), 'PT1H30M');
    });

    test('an empty match moves on to the next selector', () {
      final doc = html_parser.parse(
        '<span class="a"> </span><span class="b">45 min</span>',
      );
      expect(parser.firstTime(doc, ['.a', '.b']), 'PT45M');
    });

    test('text with no recognisable time stops the search with null', () {
      final doc = html_parser.parse(
        '<span class="a">en stund</span><span class="b">45 min</span>',
      );
      expect(parser.firstTime(doc, ['.a', '.b']), isNull);
    });
  });

  group('cleanCirkaFormatting', () {
    final parser = _NoopParser();

    test('strips ca and cirka from the portions', () {
      expect(
        parser.cleanCirkaFormatting({'recipeYield': 'ca 4 portioner'}),
        {'recipeYield': '4 portioner'},
      );
      expect(
        parser.cleanCirkaFormatting({'recipeYield': 'cirka 6 '}),
        {'recipeYield': '6'},
      );
    });

    test('strips a leading ca/cirka from ingredients and drops empty ones', () {
      final recipe = parser.cleanCirkaFormatting({
        'recipeIngredient': [
          'Ca  2 dl mjölk',
          'CIRKA 1 tsk salt',
          '  ',
          'smör',
        ],
      });
      expect(recipe['recipeIngredient'], ['2 dl mjölk', '1 tsk salt', 'smör']);
    });

    test('cleans instruction text and drops empty steps', () {
      final recipe = parser.cleanCirkaFormatting({
        'recipeInstructions': ['Blanda  allt', ' ', 'Stek – klart'],
      });
      expect(recipe['recipeInstructions'], ['Blanda allt', 'Stek - klart']);
    });

    test('leaves a recipe without those fields unchanged', () {
      expect(parser.cleanCirkaFormatting({'name': 'Pannkakor'}), {
        'name': 'Pannkakor',
      });
    });
  });

  group('cleanRecipeFormatting', () {
    final parser = _NoopParser();

    test('keeps a leading ca in ingredients unless asked to strip it', () {
      final lines = ['ca 2 dl mjölk', 'smör'];
      expect(
        parser.cleanRecipeFormatting({
          'recipeIngredient': [...lines],
        })['recipeIngredient'],
        lines,
      );
      expect(
        parser.cleanRecipeFormatting(
          {
            'recipeIngredient': [...lines],
          },
          stripCirkaFromIngredients: true,
        )['recipeIngredient'],
        ['2 dl mjölk', 'smör'],
      );
    });

    test('cleans portions, ingredients and instructions', () {
      final recipe = parser.cleanRecipeFormatting({
        'recipeYield': 'cirka 4',
        'recipeIngredient': ['  1  ägg ', ' '],
        'recipeInstructions': ['Vispa  ägget', ''],
      });
      expect(recipe['recipeYield'], '4');
      expect(recipe['recipeIngredient'], ['1 ägg']);
      expect(recipe['recipeInstructions'], ['Vispa ägget']);
    });
  });
}
