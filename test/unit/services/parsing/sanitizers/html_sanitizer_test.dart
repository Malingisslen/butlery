import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/services/parsing/sanitizers/html_sanitizer.dart';
import 'package:butlery/utils/recipe_scraper.dart';
import 'package:html/parser.dart' as html_parser;

/// The ONE decoy set. Both halves of the JSON-LD decision are pinned against
/// it — `sanitize()`'s exemption and `check()`'s warning — so they cannot be
/// given different sets and drift where nothing reddens.
///
/// Each entry is (markup, payload). The payload must survive in the markup
/// and must NOT survive sanitization.
const jsonLdDecoys = <(String, String)>[
  (
    '<script data-note="application/ld+json">alert(1)</script>',
    'alert(1)',
  ),
  (
    '<script data-note="application/ld&#x2B;json">alert(2)</script>',
    'alert(2)',
  ),
  ('<script data-type="application/ld+json">alert(3)</script>', 'alert(3)'),
  ('<script x-type="application/ld+json">alert(4)</script>', 'alert(4)'),
  (
    '<script data-cfg="type=application/ld+json">alert(5)</script>',
    'alert(5)',
  ),
  (
    '<script data-cfg="type=application/ld&#43;json">alert(6)</script>',
    'alert(6)',
  ),
  (
    '<script type="application/ld+jsonx" src="e.js">alert(7)</script>',
    'alert(7)',
  ),
  // BUT-2034: a `type=` sitting inside ANOTHER attribute's value. The parsed
  // tag carries no `type` attribute at all, so none of these is JSON-LD.
  (
    '<script data-cfg=" type=application/ld+json">alert(8)</script>',
    'alert(8)',
  ),
  (
    '<script data-cfg="text/type=application/ld+json">alert(9)</script>',
    'alert(9)',
  ),
  (
    '<script data-cfg="a/type=application/ld+json">alert(10)</script>',
    'alert(10)',
  ),
  // Tab and newline before the decoy `type=`.
  (
    '<script data-cfg="\ttype=application/ld+json">alert(11)</script>',
    'alert(11)',
  ),
  (
    '<script data-cfg="\ntype=application/ld+json">alert(12)</script>',
    'alert(12)',
  ),
  // A named character reference the parser does NOT resolve: they are
  // case-sensitive, so `&PLUS;` is literal text and this media type is not
  // JSON-LD. Case-folding the tag before asking would make it look like one.
  (
    '<script type="application/ld&PLUS;json">alert(13)</script>',
    'alert(13)',
  ),
];

/// `count` `<script type="$type">` tags in a row, each with distinct
/// (irrelevant) content — used to exercise HtmlSanitizer's per-tag
/// classification cap (BUT-2066) without hand-writing a thousand tags.
String _repeatedScriptTags(int count, {String type = 'text/javascript'}) {
  final buffer = StringBuffer();
  for (var i = 0; i < count; i++) {
    buffer.write('<script type="$type">noop$i()</script>');
  }
  return buffer.toString();
}

void main() {
  late HtmlSanitizer sanitizer;

  setUp(() {
    sanitizer = HtmlSanitizer.instance;
  });

  group('HtmlSanitizer', () {
    // ---------------------------------------------------------------
    // SEC-1: State-machine tag removal (no ReDoS)
    // ---------------------------------------------------------------
    group('sanitize - SEC-1: script/style removal (state-machine)', () {
      test('should remove script tag with content', () {
        final input = '<div>Hello</div><script>alert("x")</script><p>World</p>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('Hello'));
        expect(result, contains('World'));
        expect(result, isNot(contains('script')));
        expect(result, isNot(contains('alert')));
      });

      test('should remove script tag with single-quoted content', () {
        final input = "<script>alert('xss')</script>Safe content";
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe content'));
        expect(result, isNot(contains('alert')));
      });

      test('should remove style tag with content', () {
        final input = '<style>.x{color:red}</style><p>Visible text</p>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('Visible text'));
        expect(result, isNot(contains('style')));
        expect(result, isNot(contains('color:red')));
      });

      test('should remove nested script tags', () {
        final input =
            '<script>outer<script>inner</script>still outer</script>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('<script')));
        expect(result, isNot(contains('inner')));
        expect(result, contains('Safe'));
      });

      test('should remove sequential script tags completely', () {
        // Two separate (non-nested) script blocks are both removed
        final input = '<script>first()</script><script>second()</script>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
        expect(result, isNot(contains('first')));
        expect(result, isNot(contains('second')));
      });

      test(
        'should complete quickly on pathological input with many unclosed <',
        () {
          // Pathological input: many '<' without matching close tags.
          // A naive regex approach would backtrack exponentially here.
          final pathological = '<' * 10000 + 'safe content';
          final stopwatch = Stopwatch()..start();
          final result = sanitizer.sanitize(pathological);
          stopwatch.stop();

          // Should complete in well under 1 second (state-machine is O(n))
          expect(
            stopwatch.elapsedMilliseconds,
            lessThan(1000),
            reason:
                'State-machine approach should not hang on pathological input',
          );
          // The content may be truncated since there is no close tag,
          // but it should not hang
          expect(result, isNotNull);
        },
      );

      test('should remove multiple script tags in same content', () {
        final input =
            'Before<script>first()</script>Middle<script>second()</script>After';
        final result = sanitizer.sanitize(input);

        expect(result, equals('BeforeMiddleAfter'));
      });

      test('should preserve content outside removed tags', () {
        final input = 'Keep this<script>remove this</script> and keep this too';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Keep this and keep this too'));
      });

      test('should handle script tags case-insensitively', () {
        final input =
            '<SCRIPT>evil()</SCRIPT>Safe<Script>alsoEvil()</Script>OK';
        final result = sanitizer.sanitize(input);

        expect(result, equals('SafeOK'));
      });

      test('should handle script tags with attributes', () {
        final input =
            '<script type="text/javascript" src="evil.js">code()</script>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
      });

      test('should preserve JSON-LD script tags', () {
        final input =
            '<div>Hello</div>'
            '<script type="application/ld+json">{"@type":"Recipe","name":"Pancakes"}</script>'
            '<script>alert("xss")</script>'
            '<p>World</p>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('application/ld+json'));
        expect(result, contains('Pancakes'));
        expect(result, isNot(contains('alert')));
        expect(result, contains('Hello'));
        expect(result, contains('World'));
      });

      test('should preserve multiple JSON-LD blocks', () {
        final input =
            '<script type="application/ld+json">{"@type":"Recipe"}</script>'
            '<script>evil()</script>'
            '<script type="application/ld+json">{"@type":"BreadcrumbList"}</script>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('"@type":"Recipe"'));
        expect(result, contains('"@type":"BreadcrumbList"'));
        expect(result, isNot(contains('evil')));
      });

      test('should preserve JSON-LD whose `+` is entity-encoded', () {
        // arla.se writes `application/ld&#x2B;json`. A plain substring test
        // did not match it, so the recipe data was stripped here before any
        // extractor could read it, and the page looked like it had no
        // structured data at all (BUT-2020).
        final input =
            '<script type="application/ld&#x2B;json">{"@type":"Recipe","name":"Kassler"}</script>'
            '<script>alert("xss")</script>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('Kassler'));
        expect(result, isNot(contains('alert')));
      });

      test('should preserve JSON-LD whose media type carries a parameter', () {
        // `; charset=utf-8` is a legal media-type parameter and appears on
        // real pages. An exact-equality test on the whole attribute drops it.
        final input =
            '<script type="application/ld+json; charset=utf-8">{"@type":"Recipe","name":"Kladdkaka"}</script>'
            '<script>alert("xss")</script>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('Kladdkaka'));
        expect(result, isNot(contains('alert')));
      });

      test('these decoy attributes do NOT exempt a script', () {
        final result = sanitizer.sanitize(
          '${jsonLdDecoys.map((d) => d.$1).join()}'
          '<script type="application/ld+json">'
          '{"@type":"Recipe","name":"KEEP"}</script>',
        );

        // Control: without this, deleting the exemption outright leaves every
        // assertion below green.
        expect(result, contains('KEEP'));

        for (final (markup, payload) in jsonLdDecoys) {
          expect(markup, contains(payload));
          expect(result, isNot(contains(payload)), reason: markup);
        }
      });

      // The classification on its own: the suite has no other pin on these
      // spellings resolving to `+`, and the preservation test below reads as
      // true for the wrong reason if they ever stop.
      test('the parser resolves every one of these spellings to `+`', () {
        for (final spelling in const [
          'application/ld&plus;json',
          // Semicolon-less numeric references, with and without leading
          // zeros. A rule, not a list — these are examples of it.
          'application/ld&#x2Bjson',
          'application/ld&#43json',
          'application/ld&#x02Bjson',
          'application/ld&#043json',
        ]) {
          final parsedType = html_parser
              .parse('<script type="$spelling">x</script>')
              .querySelector('script')!
              .attributes['type'];
          expect(
            isJsonLdMediaType(parsedType),
            isTrue,
            reason: '$spelling no longer resolves to application/ld+json',
          );
        }
      });

      // BUT-2037: these are not decoys. The parser resolves each spelling to
      // `+`, so every one of them IS JSON-LD and must survive.
      test('spellings the parser accepts are preserved (BUT-2037)', () {
        for (final (spelling, payload) in const [
          ('application/ld&plus;json', 'KEEPA'),
          ('application/ld&#x2Bjson', 'KEEPB'),
          ('application/ld&#43json', 'KEEPC'),
          ('application/ld&#x02Bjson', 'KEEPD'),
          ('application/ld&#043json', 'KEEPE'),
        ]) {
          final markup =
              '<script type="$spelling">{"@type":"Recipe","name":"$payload"}'
              '</script>';

          final sanitized = sanitizer.sanitize(
            '$markup<script>alert("xss")</script>',
          );
          // Control: the stripped neighbour. Without it, an exemption that
          // preserved EVERY script would satisfy the assertion above it.
          expect(sanitized, isNot(contains('alert')), reason: spelling);
          expect(sanitized, contains(payload), reason: spelling);
          // The check() half moves with it — one predicate, not two patterns.
          expect(
            sanitizer.check(markup).issues,
            isEmpty,
            reason: 'check() warned about legitimate JSON-LD: $spelling',
          );
        }
      });

      test('a named reference the parser leaves alone is not JSON-LD', () {
        final unresolved = html_parser
            .parse('<script type="application/ld&plusjson">x</script>')
            .querySelector('script')!
            .attributes['type'];

        expect(unresolved, 'application/ld&plusjson');
        expect(isJsonLdMediaType(unresolved), isFalse);
      });

      test('check() warns about decoy attributes', () {
        // The warning pattern and the exemption must agree on which tags are
        // JSON-LD. They disagreed while the exemption was a bare substring
        // test: sanitize() KEPT a decoy that check() warned about.
        // The SAME set the sanitize half is pinned against, read from one
        // place, so the two halves cannot be given different decoys.
        for (final (decoy, _) in jsonLdDecoys) {
          expect(
            sanitizer
                .check(decoy)
                .issues
                .any((i) => i.type == IssueType.scriptInjection),
            isTrue,
            reason: 'check() stayed silent about $decoy',
          );
        }

        for (final real in const [
          '<script type="application/ld+json">{"@type":"Recipe"}</script>',
          '<script type="application/ld&#x2B;json">{"@type":"Recipe"}</script>',
          '<script type="application/ld&#43;json">{"@type":"Recipe"}</script>',
          '<script type="application/ld&#x02B;json">{"@type":"Recipe"}</script>',
          '<script type="application/ld&#043;json">{"@type":"Recipe"}</script>',
          '<script type="application/ld+json; charset=utf-8">{"a":1}</script>',
        ]) {
          expect(
            sanitizer.check(real).issues,
            isEmpty,
            reason: 'check() warned about legitimate JSON-LD: $real',
          );
        }
      });

      test('a zero-padded numeric reference is preserved too', () {
        for (final spelling in const ['&#x02B;', '&#043;']) {
          final result = sanitizer.sanitize(
            '<script type="application/ld${spelling}json">'
            '{"@type":"Recipe","name":"Padded"}</script>'
            '<script>alert("xss")</script>',
          );

          expect(result, contains('Padded'), reason: spelling);
          expect(result, isNot(contains('alert')), reason: spelling);
        }
      });

      test('the decimal entity `&#43;` is preserved too', () {
        final input =
            '<script type="application/ld&#43;json">{"@type":"Recipe","name":"Bulle"}</script>'
            '<script>alert("xss")</script>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('Bulle'));
        expect(result, isNot(contains('alert')));
      });
    });

    // ---------------------------------------------------------------
    // SEC-2: Dangerous tag types removal
    // ---------------------------------------------------------------
    group('sanitize - SEC-2: dangerous tag removal', () {
      test('should remove iframe with content', () {
        final input = '<iframe src="evil.com">content</iframe>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
        expect(result, isNot(contains('iframe')));
        expect(result, isNot(contains('evil')));
      });

      test('should remove embed tag with content', () {
        final input = '<embed type="application/pdf">content</embed>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
      });

      test('should remove object tag with content', () {
        final input = '<object data="evil.swf">content</object>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
      });

      test('a recipe card in a form keeps its food and metadata', () {
        final safe = sanitizer.sanitize(
          '<meta property="og:image" content="https://example.com/a.jpg">'
          '<form action="/save"><meta itemprop="cookTime" content="PT5M">'
          '<p>2 ägg + sesamfrön</p><script>noise()</script></form>',
        );
        expect(safe, contains('2 ägg + sesamfrön'));
        expect(safe, contains('PT5M'));
        expect(safe, contains('https://example.com/a.jpg'));
        expect(safe, isNot(contains('noise()')));
        expect(safe, isNot(contains('action=')));
      });

      test('should remove form tag with content', () {
        final input =
            '<form action="steal.php"><input name="secret"></form>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
      });

      test('should remove svg tag with onload handler', () {
        final input = '<svg onload="alert(1)">circle</svg>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
      });

      test('should remove meta tag with http-equiv refresh', () {
        final input =
            '<meta http-equiv="refresh" content="0;url=evil.com">Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
        expect(result, isNot(contains('meta')));
      });

      test('should remove base tag with evil href', () {
        final input = '<base href="https://evil.com/">Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
        expect(result, isNot(contains('base')));
      });

      test('should remove link tag with rel import', () {
        final input = '<link rel="import" href="evil.html">Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
        expect(result, isNot(contains('link')));
      });

      test('should remove self-closing meta tag', () {
        final input = '<meta charset="utf-8"/>Safe';
        final result = sanitizer.sanitize(input);

        expect(result, equals('Safe'));
      });

      test('should NOT remove benign div tag', () {
        final input = '<div class="recipe">Content</div>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('<div'));
        expect(result, contains('Content'));
        expect(result, contains('</div>'));
      });

      test('should NOT remove benign p tag', () {
        final input = '<p>Paragraph text</p>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('<p>'));
        expect(result, contains('Paragraph text'));
      });

      test('should NOT remove benign span tag', () {
        final input = '<span class="highlight">Text</span>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('<span'));
        expect(result, contains('Text'));
      });

      test('should NOT remove benign ul/li tags', () {
        final input = '<ul><li>Item 1</li><li>Item 2</li></ul>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('<ul>'));
        expect(result, contains('<li>'));
        expect(result, contains('Item 1'));
      });

      test('should NOT remove benign h1-h6 tags', () {
        final input = '<h1>Title</h1><h2>Subtitle</h2>';
        final result = sanitizer.sanitize(input);

        expect(result, contains('<h1>'));
        expect(result, contains('Title'));
        expect(result, contains('<h2>'));
      });
    });

    // ---------------------------------------------------------------
    // SEC-3: looksLikeErrorPage false positive fix
    // ---------------------------------------------------------------
    group('looksLikeErrorPage - SEC-3: false positive prevention', () {
      test('should NOT flag "500 g mjol" as error page', () {
        final result = sanitizer.looksLikeErrorPage('500 g mjol');

        expect(
          result,
          isFalse,
          reason: '"500 g" is a cooking quantity, not an HTTP error',
        );
      });

      test('should NOT flag "400 ml vatten" as error page', () {
        final result = sanitizer.looksLikeErrorPage('400 ml vatten');

        expect(
          result,
          isFalse,
          reason: '"400 ml" is a cooking quantity, not an HTTP error',
        );
      });

      test('should flag "Internal server error 500" as error page', () {
        final result = sanitizer.looksLikeErrorPage(
          'Internal server error 500',
        );

        expect(result, isTrue);
      });

      test('should flag "404 Not Found" as error page', () {
        final result = sanitizer.looksLikeErrorPage('Error 404 Not Found');

        expect(result, isTrue);
      });

      test('should flag "Sidan kunde inte hittas" as error page', () {
        final result = sanitizer.looksLikeErrorPage('Sidan kunde inte hittas');

        expect(result, isTrue);
      });

      test(
        'should NOT flag recipe content containing "500 g" with recipe indicators as error',
        () {
          // Cross-check: content has "500" but also recipe indicators
          final recipeContent = '''
          Ingredienser:
          500 g mjol
          2 dl vatten
          Tillagning:
          Blanda allt.
        ''';
          final result = sanitizer.looksLikeErrorPage(recipeContent);

          expect(
            result,
            isFalse,
            reason:
                'Recipe content with "500 g" and recipe indicators should not be an error page',
          );
        },
      );

      test('should NOT flag "403" alone without error context', () {
        final result = sanitizer.looksLikeErrorPage('403 g socker');

        expect(
          result,
          isFalse,
          reason: '"403 g" is a cooking quantity, not a Forbidden error',
        );
      });

      test('should flag "HTTP 403 Forbidden" as error page', () {
        final result = sanitizer.looksLikeErrorPage('Forbidden');

        expect(result, isTrue);
      });

      test('should flag "Access denied" as error page', () {
        final result = sanitizer.looksLikeErrorPage('Access denied');

        expect(result, isTrue);
      });

      test('should NOT flag normal recipe text as error page', () {
        final result = sanitizer.looksLikeErrorPage(
          'Koka pastan i 10 minuter. Servera med sas.',
        );

        expect(result, isFalse);
      });
    });

    // ---------------------------------------------------------------
    // Size guard
    // ---------------------------------------------------------------
    group('sanitize - size guard', () {
      test('should return empty string for content over 5MB', () {
        final hugeContent = 'x' * 5000001;
        final result = sanitizer.sanitize(hugeContent);

        expect(result, equals(''));
      });

      test('should process content exactly at 5MB limit', () {
        final content = 'x' * 5000000;
        final result = sanitizer.sanitize(content);

        expect(result, equals(content));
      });

      test('should flag content over 5MB as critical in check()', () {
        final hugeContent = 'x' * 5000001;
        final result = sanitizer.check(hugeContent);

        expect(result.hasCriticalIssues, isTrue);
        expect(
          result.issues.any((i) => i.type == IssueType.excessiveLength),
          isTrue,
        );
      });
    });

    // ---------------------------------------------------------------
    // Event handler removal
    // ---------------------------------------------------------------
    group('sanitize - event handler removal', () {
      test('should remove onclick handler', () {
        final input = '<div onclick="evil()">Content</div>';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('onclick')));
        expect(result, isNot(contains('evil')));
        expect(result, contains('Content'));
      });

      test('should remove onerror handler', () {
        final input = '<img onerror="alert(1)" src="x.jpg">';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('onerror')));
        expect(result, isNot(contains('alert')));
      });

      test('should remove onload handler', () {
        final input = '<body onload="malicious()">';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('onload')));
        expect(result, isNot(contains('malicious')));
      });

      test('should remove onmouseover handler', () {
        final input = '<a onmouseover="steal()">Link</a>';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('onmouseover')));
        expect(result, isNot(contains('steal')));
      });

      test('should remove event handler without quotes', () {
        final input = '<div onclick=evil()>Content</div>';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('onclick')));
      });
    });

    // ---------------------------------------------------------------
    // javascript: URL neutralization
    // ---------------------------------------------------------------
    group('sanitize - javascript URL neutralization', () {
      test('should neutralize javascript: href', () {
        final input = '<a href="javascript:alert(1)">Click</a>';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('javascript:')));
        expect(result, contains('href="#"'));
      });

      test('should neutralize javascript: with mixed case', () {
        final input = '<a href="JavaScript:void(0)">Click</a>';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('JavaScript:')));
        expect(result, isNot(contains('javascript:')));
      });

      test('should block javascript: URL in sanitizeUrl', () {
        final result = sanitizer.sanitizeUrl('javascript:alert(1)');

        expect(result, equals(''));
      });

      test('should block data: URL in sanitizeUrl', () {
        final result = sanitizer.sanitizeUrl('data:text/html,<h1>evil</h1>');

        expect(result, equals(''));
      });

      test('should block vbscript: URL in sanitizeUrl', () {
        final result = sanitizer.sanitizeUrl('vbscript:MsgBox("evil")');

        expect(result, equals(''));
      });

      test('should allow normal http URL in sanitizeUrl', () {
        final result = sanitizer.sanitizeUrl('https://example.com/recipe');

        expect(result, equals('https://example.com/recipe'));
      });
    });

    group('sanitizeUrl - scheme anchoring', () {
      test('keeps a provenance sentence that merely CONTAINS data:', () {
        const provenance = 'Kopierat från: Tårta med data: 3 ägg';

        expect(sanitizer.sanitizeUrl(provenance), equals(provenance));
      });

      test('keeps an http URL whose path contains javascript:', () {
        const url = 'https://example.com/?q=javascript:alert';

        expect(sanitizer.sanitizeUrl(url), equals(url));
      });

      test('blanks a dangerous scheme after leading whitespace', () {
        expect(sanitizer.sanitizeUrl('  JavaScript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme after a leading control character', () {
        expect(sanitizer.sanitizeUrl('\x01javascript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme after a leading null byte', () {
        expect(sanitizer.sanitizeUrl('\x00javascript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme split by a tab', () {
        expect(sanitizer.sanitizeUrl('java\tscript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme split by a newline', () {
        expect(sanitizer.sanitizeUrl('java\nscript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme split by a null byte', () {
        expect(sanitizer.sanitizeUrl('java\x00script:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme after a leading NBSP', () {
        expect(sanitizer.sanitizeUrl('\u00A0javascript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme after a leading byte-order mark', () {
        expect(sanitizer.sanitizeUrl('\uFEFFjavascript:alert(1)'), isEmpty);
      });

      test('blanks a dangerous scheme after a null byte and an NBSP', () {
        expect(
          sanitizer.sanitizeUrl('\x00\u00A0javascript:alert(1)'),
          isEmpty,
        );
      });

      test('blanks a dangerous scheme spelled with a Cyrillic homoglyph', () {
        // U+0430 CYRILLIC SMALL LETTER A in place of the first `a`.
        expect(sanitizer.sanitizeUrl('j\u0430vascript:alert(1)'), isEmpty);
      });
    });

    // ---------------------------------------------------------------
    // Null byte removal
    // ---------------------------------------------------------------
    group('sanitize - null byte removal', () {
      test('should remove null bytes from HTML', () {
        final input = 'Hello\x00World';
        final result = sanitizer.sanitize(input);

        expect(result, equals('HelloWorld'));
        expect(result, isNot(contains('\x00')));
      });

      test('should remove null bytes from text', () {
        final input = 'Recipe\x00Title';
        final result = sanitizer.sanitizeText(input);

        expect(result, isNot(contains('\x00')));
      });

      test('should remove null bytes from URLs', () {
        final input = 'https://example\x00.com/recipe';
        final result = sanitizer.sanitizeUrl(input);

        expect(result, isNot(contains('\x00')));
      });

      test('should detect null bytes in check()', () {
        final input = 'Clean\x00Content';
        final result = sanitizer.check(input);

        expect(result.hasCriticalIssues, isTrue);
        expect(
          result.issues.any((i) => i.type == IssueType.nullByte),
          isTrue,
        );
      });
    });

    // ---------------------------------------------------------------
    // Homoglyph normalization
    // ---------------------------------------------------------------
    group('sanitize - homoglyph normalization', () {
      test('should normalize Cyrillic "a" to Latin "a"', () {
        // \u0430 is Cyrillic small letter a
        final input = 'p\u0430ssword';
        final result = sanitizer.normalizeHomoglyphs(input);

        expect(result, equals('password'));
      });

      test('should normalize multiple Cyrillic homoglyphs', () {
        // Mix of Cyrillic and Latin characters
        final input = '\u0410\u0412\u0421'; // Cyrillic A, V(B), S(C)
        final result = sanitizer.normalizeHomoglyphs(input);

        expect(result, equals('ABC'));
      });

      test('should detect homoglyphs in check()', () {
        final input = 'p\u0430ssword'; // Cyrillic 'a'
        final result = sanitizer.check(input);

        expect(
          result.issues.any((i) => i.type == IssueType.homoglyph),
          isTrue,
        );
      });

      test('should normalize homoglyphs in sanitize()', () {
        final input = '<div>\u0410pple</div>'; // Cyrillic A + "pple"
        final result = sanitizer.sanitize(input);

        expect(result, contains('Apple'));
        expect(result, isNot(contains('\u0410')));
      });

      test('should normalize homoglyphs in sanitizeText()', () {
        final input = '\u0441\u0430ke'; // Cyrillic c + Cyrillic a + "ke"
        final result = sanitizer.sanitizeText(input);

        expect(result, equals('cake'));
      });

      test('should leave pure Latin text unchanged', () {
        final input = 'Normal Latin text 123';
        final result = sanitizer.normalizeHomoglyphs(input);

        expect(result, equals(input));
      });
    });

    // ---------------------------------------------------------------
    // check() - SanitizationResult
    // ---------------------------------------------------------------
    group('check - result properties', () {
      test('should return clean result for safe content', () {
        final result = sanitizer.check('Safe content with no issues');

        expect(result.isClean, isTrue);
        expect(result.hasCriticalIssues, isFalse);
        expect(result.issues, isEmpty);
      });

      test('surfaces non-JSON-LD script tags as warning (BUT-1061)', () {
        // Warning, not critical, because real recipe sites carry inline
        // analytics scripts — critical severity would abort the URL-import
        // happy path. Warning lets callers audit while keeping imports green.
        final result = sanitizer.check('<script>alert("xss")</script>');

        expect(
          result.hasCriticalIssues,
          isFalse,
          reason: 'Script tags must not abort URL imports',
        );
        expect(
          result.isClean,
          isTrue,
          reason: 'Warnings alone do not fail the security gate',
        );
        expect(
          result.issues.any(
            (i) =>
                i.type == IssueType.scriptInjection &&
                i.severity == IssueSeverity.warning,
          ),
          isTrue,
          reason: 'Script presence must be surfaced for audit',
        );
      });

      test(
        'surfaces <script type="text/javascript"> as warning (BUT-1061)',
        () {
          final result = sanitizer.check(
            '<script type="text/javascript">window.x=1</script>',
          );

          expect(result.hasCriticalIssues, isFalse);
          expect(
            result.issues.any(
              (i) =>
                  i.type == IssueType.scriptInjection &&
                  i.severity == IssueSeverity.warning,
            ),
            isTrue,
          );
        },
      );

      test('does NOT surface JSON-LD script blocks (BUT-1061)', () {
        // schema.org structured data is a legitimate recipe artefact —
        // sanitize() preserves these blocks for the parser to extract.
        final result = sanitizer.check(
          '<script type="application/ld+json">{"@type":"Recipe"}</script>',
        );

        expect(result.hasCriticalIssues, isFalse);
        expect(result.isClean, isTrue);
        expect(
          result.issues.where((i) => i.type == IssueType.scriptInjection),
          isEmpty,
          reason: 'JSON-LD must not generate a warning',
        );
      });

      test(
        'a data-note decoy does NOT bypass check() (BUT-1061)',
        () {
          // A `data-note="application/ld+json"` decoy must still trip the
          // warning.
          final result = sanitizer.check(
            '<script data-note="application/ld+json">alert(1)</script>',
          );

          expect(
            result.issues.any(
              (i) =>
                  i.type == IssueType.scriptInjection &&
                  i.severity == IssueSeverity.warning,
            ),
            isTrue,
          );
        },
      );

      test('should return warning for homoglyphs (not critical)', () {
        // Homoglyphs alone are a warning, not critical
        final result = sanitizer.check('p\u0430ss'); // Cyrillic a

        expect(result.hasCriticalIssues, isFalse);
        expect(
          result.isClean,
          isTrue,
          reason: 'Homoglyph warnings alone do not make content unclean',
        );
        expect(result.issues, hasLength(1));
        expect(result.issues.first.severity, IssueSeverity.warning);
      });

      test(
        'should not flag event handler attributes (handled by sanitize())',
        () {
          final result = sanitizer.check('<div onclick="evil()">');

          expect(
            result.isClean,
            isTrue,
            reason:
                'Event handlers are stripped by sanitize(), not rejected by check()',
          );
        },
      );

      test('should not flag javascript: protocol (handled by sanitize())', () {
        final result = sanitizer.check('href="javascript:void(0)"');

        expect(
          result.isClean,
          isTrue,
          reason:
              'javascript: URLs are neutralized by sanitize(), not rejected by check()',
        );
      });
    });

    // ---------------------------------------------------------------
    // looksLikeRecipeContent
    // ---------------------------------------------------------------
    group('looksLikeRecipeContent', () {
      test('should recognize Swedish recipe content', () {
        final content = 'Ingredienser: 2 dl mjol. Tillagning: Blanda allt.';
        final result = sanitizer.looksLikeRecipeContent(content);

        expect(result, isTrue);
      });

      test('should recognize English recipe content', () {
        final content = 'Ingredients: flour, sugar. Instructions: Mix well.';
        final result = sanitizer.looksLikeRecipeContent(content);

        expect(result, isTrue);
      });

      test('should NOT recognize random text as recipe', () {
        final result = sanitizer.looksLikeRecipeContent(
          'The weather is nice today',
        );

        expect(result, isFalse);
      });

      test('should require at least 2 indicators', () {
        // Only one indicator ("recept")
        final result = sanitizer.looksLikeRecipeContent('Detta ar ett recept');

        expect(result, isFalse, reason: 'A single indicator is not enough');
      });

      test('should recognize content with portion and minutes', () {
        final content = '4 portioner. Tillagningstid: 30 minuter.';
        final result = sanitizer.looksLikeRecipeContent(content);

        expect(result, isTrue);
      });
    });

    // ---------------------------------------------------------------
    // sanitizeText
    // ---------------------------------------------------------------
    group('sanitizeText', () {
      test('should remove control characters except newlines and tabs', () {
        final input = 'Hello\x01World\nNew line\tTab';
        final result = sanitizer.sanitizeText(input);

        expect(result, contains('HelloWorld'));
        expect(result, contains('\n'));
        expect(result, contains('\t'));
      });

      test('should preserve normal text', () {
        const input = 'A normal recipe title with numbers 123';
        final result = sanitizer.sanitizeText(input);

        expect(result, equals(input));
      });

      test('should handle empty string', () {
        final result = sanitizer.sanitizeText('');

        expect(result, equals(''));
      });

      test('changes bytes but NEVER the number of rows', () {
        // `OCRExtractionService` sanitizes a whole on-device page in ONE call
        // and then relies on the recognizer's per-line indices still
        // addressing the right rows of the result. That argument is a property
        // of THIS function: it holds only while every transformation here
        // distributes over the row separator - null-byte removal, 1:1 homoglyph
        // substitution, and a control class that excludes \n, \r and \t.
        //
        // Nothing pinned it, and the plausible break is inside this very class:
        // the sibling `stripToPlainText` already collapses `\n{3,}` to two
        // newlines and trims. Either of those added to `sanitizeText` would
        // shift every line index downstream while leaving the suite green.
        //
        // Escapes, not literal characters: a Cyrillic homoglyph and a control
        // byte are invisible in an editor and would be silently 'tidied' back
        // into plain Latin, leaving the test proving nothing.
        const input =
            'Ingredienser\r\n'
            '\n'
            '\n'
            '2 dl mj\u00f6l\n'
            '\tVisp\u0430 smeten och gr\u00e4dda i ugn.\u0007\n';

        final result = sanitizer.sanitizeText(input);

        expect(
          result,
          isNot(equals(input)),
          reason:
              'positive control - an identity function would satisfy every '
              'assertion below without preserving anything',
        );
        expect(result.split('\n'), hasLength(input.split('\n').length));
        // Row by row, not just the count: a transformation that merged two
        // rows and split a third would keep the total unchanged.
        expect(
          result.split('\n'),
          equals(<String>[
            'Ingredienser\r',
            '',
            '',
            '2 dl mj\u00f6l',
            '\tVispa smeten och gr\u00e4dda i ugn.',
            '',
          ]),
        );
      });
    });

    // ---------------------------------------------------------------
    // Edge cases
    // ---------------------------------------------------------------
    group('sanitize - edge cases', () {
      test('should handle empty string', () {
        final result = sanitizer.sanitize('');

        expect(result, equals(''));
      });

      test('should handle content with no HTML', () {
        const input = 'Just plain text, no HTML here.';
        final result = sanitizer.sanitize(input);

        expect(result, equals(input));
      });

      test('should handle multiple dangerous tags mixed together', () {
        final input =
            '<script>evil()</script><iframe>ad</iframe>'
            '<style>.x{}</style><div>Safe</div>';
        final result = sanitizer.sanitize(input);

        expect(result, isNot(contains('evil')));
        expect(result, isNot(contains('iframe')));
        expect(result, isNot(contains('style')));
        expect(result, contains('<div>Safe</div>'));
      });

      test('should handle script tag with no closing tag', () {
        final input = 'Before<script>evil()After';
        final result = sanitizer.sanitize(input);

        // Without a closing tag, _removeTagWithContent removes
        // everything from the open tag onward
        expect(result, equals('Before'));
        expect(result, isNot(contains('evil')));
      });

      // The optional `>` in `scriptOpeningTagPattern` is what makes the two
      // halves agree on a truncated final tag: sanitize() deletes from it to
      // end of input, so check() must not go quiet about it. Make the `>`
      // mandatory and the finder matches nothing here — check() falls silent
      // while sanitize() still deletes.
      test('a truncated final <script tag is refused by both halves', () {
        const html = '<p>Recept</p><script type="application/ld+json"';

        expect(sanitizer.sanitize(html), equals('<p>Recept</p>'));
        expect(
          sanitizer
              .check(html)
              .issues
              .any((i) => i.type == IssueType.scriptInjection),
          isTrue,
          reason: 'check() went quiet about a tag sanitize() deleted',
        );
      });
    });

    // ---------------------------------------------------------------
    // BUT-2066: cap on per-tag script classification
    // ---------------------------------------------------------------
    group('script-tag classification cap (BUT-2066)', () {
      test(
        'check() classifies up to the cap, then emits ONE aggregate warning',
        () {
          // 1005 tags, not 1001: at exactly cap+1 a loop that keeps going
          // instead of halting still yields 1001 issues, so the fixture sat on
          // the one count that cannot tell a halt from a skip.
          final result = sanitizer.check(_repeatedScriptTags(1005));

          expect(result.issues.length, equals(1001));
          expect(
            result.issues
                .take(1000)
                .every(
                  (i) =>
                      i.description ==
                      'Non-JSON-LD script tag present (will be stripped by sanitize)',
                ),
            isTrue,
          );
          expect(
            result.issues.last.description,
            contains('Many script tags present'),
          );
        },
      );

      test(
        'check() does NOT aggregate when the tag count sits exactly at the cap',
        () {
          final result = sanitizer.check(_repeatedScriptTags(1000));

          expect(result.issues.length, equals(1000));
          expect(
            result.issues.any(
              (i) => i.description.contains('Many script tags present'),
            ),
            isFalse,
          );
        },
      );

      test(
        'sanitize() strips a JSON-LD block sitting PAST the cap, without parsing it',
        () {
          // Over-stripping loses data; it is never a security regression, so
          // this is the accepted trade-off once a page carries far more
          // script tags than any real recipe page measured.
          final pastCap =
              '<script type="application/ld+json">'
              '{"@type":"Recipe","name":"PastCap"}</script>';
          final result = sanitizer.sanitize(
            '${_repeatedScriptTags(1000)}$pastCap',
          );

          expect(
            result,
            isNot(contains('PastCap')),
            reason:
                'a JSON-LD block past the classification cap must be '
                'stripped, not preserved by a check nobody ran',
          );
        },
      );

      test(
        'sanitize() still preserves JSON-LD sitting WITHIN the cap',
        () {
          final withinCap =
              '<script type="application/ld+json">'
              '{"@type":"Recipe","name":"WithinCap"}</script>';
          final result = sanitizer.sanitize(
            '$withinCap${_repeatedScriptTags(998)}',
          );

          expect(result, contains('WithinCap'));
        },
      );

      test(
        'an ordinary page (tens of scripts) behaves exactly as before the fix',
        () {
          const jsonLd =
              '<script type="application/ld+json">'
              '{"@type":"Recipe","name":"Pannkakor"}</script>';
          final html =
              '${_repeatedScriptTags(24)}$jsonLd${_repeatedScriptTags(24)}';

          final sanitizeResult = sanitizer.sanitize(html);
          expect(sanitizeResult, contains('Pannkakor'));
          expect(sanitizeResult, isNot(contains('noop')));

          final checkResult = sanitizer.check(html);
          expect(
            checkResult.issues.any(
              (i) => i.description.contains('Many script tags present'),
            ),
            isFalse,
          );
          // One warning per plain script tag; none for the JSON-LD one.
          expect(checkResult.issues.length, equals(48));
        },
      );
    });
  });

  // BUT-2699: "2 dlgrädde" is a row whose food nobody can read.
  group('stripToPlainText keeps cells and terms apart', () {
    test('a table with no white space between its cells', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<table><tr><td>2 dl</td><td>grädde</td></tr>'
          '<tr><th>200 g</th><td>räkor</td></tr></table>',
        ),
        '2 dl grädde\n 200 g räkor',
      );
    });

    test('a list of terms', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<dl><dt>grädde</dt><dd>2 dl</dd><dt>räkor</dt><dd>200 g</dd></dl>',
        ),
        'grädde 2 dl\nräkor 200 g',
      );
    });

    test('a table with every cell on a line of its own', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<table>\n<tr>\n<th>\n Ingrediens </th>\n<th>Mängd</th>\n</tr>\n'
          '<tr>\n<td><b>Salt</b></td>\n<td>1 tsk</td>\n</tr>\n'
          '<tr>\n<td>Olja</td>\n<td>2 msk</td>\n</tr>\n</table>',
        ).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty),
        ['Ingrediens Mängd', 'Salt 1 tsk', 'Olja 2 msk'],
      );
    });

    test('but not two lists side by side', () {
      for (final cells in [
        ['2 dl mjölk', '1 msk jordnötssmör', '3 ägg', '1 dl olja'],
        ['Salt', 'Sesamfrön', 'Olja', 'Räkor'],
        ['Salt', '2 msk jordnötssmör', 'Olja', '2 dl mjölk'],
      ]) {
        expect(
          HtmlSanitizer.stripToPlainText(
            '<table>\n<tr>\n<td>${cells[0]}</td>\n<td>${cells[1]}</td>\n</tr>\n'
            '<tr>\n<td>${cells[2]}</td>\n<td>${cells[3]}</td>\n</tr></table>',
          ).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty),
          cells,
        );
      }
    });

    test('a word for how much joins the rows of an amount table', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<table><tr>\n<td>Olja</td>\n<td>&frac12;&nbsp;dl</td></tr>'
          '<tr>\n<td>Chili</td>\n<td>Efter smak</td></tr>'
          '<tr>\n<td>2</td>\n<td>dl</td>\n<td>mjölk</td></tr></table>',
        ).split('\n').map((l) => l.trim().replaceAll('\u00a0', ' ')),
        ['Olja ½ dl', 'Chili Efter smak', '2 dl mjölk'],
      );
    });

    List<String> items(String html) => HtmlSanitizer.stripToPlainText(html)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    test('a list row with its amount, unit and food in boxes', () {
      expect(
        items(
          '<ul><li><div class="row">\n<span>1 </span>\n<span>st</span>\n'
          '<span>\ngul lök</span></div></li>'
          '<li>\n<span>2</span>\n<span>burkar à 400 g</span>\n'
          '<span>kikärter</span></li></ul>',
        ),
        ['1 st gul lök', '2 burkar à 400 g kikärter'],
      );
    });

    test('nor a step with its number in a box', () {
      expect(
        items(
          '<ol><li>\n<span>1</span>\n<span>Skala löken.</span></li>'
          '<li>\n<span>2</span>\n<span>Koka linserna</span></li></ol>',
        ),
        ['1', 'Skala löken.', '2', 'Koka linserna'],
      );
    });

    test('a row the source breaks after its amount', () {
      expect(
        items('<p>· </p><p>2\n\t\tmsk socker</p><p>3 st\n  Räkor</p>'),
        ['·', '2 msk socker', '3 st', 'Räkor'],
      );
      expect(items('<p>Salt\npeppar</p>'), ['Salt', 'peppar']);
    });

    test('but not a list row that holds two foods', () {
      expect(
        items(
          '<ul><li><span>2 dl</span>\n<span>mjölk</span>\n<span>1 msk</span>\n'
          '<span>jordnötssmör</span></li>'
          '<li><span>Mjölk</span>\n<span>Räkor</span></li>'
          '<li><span>1</span>\n<span>Sojasås</span>\n<span>Jordnötter</span>'
          '</li></ul>',
        ),
        [
          ...['2 dl', 'mjölk', '1 msk', 'jordnötssmör', 'Mjölk', 'Räkor'],
          ...['1', 'Sojasås', 'Jordnötter'],
        ],
      );
    });

    test('two foods on one row of an amount table stay apart', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<table>\n<tr>\n<td>Salt</td>\n<td>1 tsk</td>\n</tr>\n'
          '<tr>\n<td>2 dl mjölk</td>\n<td>1 msk jordnötssmör</td>\n</tr></table>',
        ).split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty),
        ['Salt 1 tsk', '2 dl mjölk', '1 msk jordnötssmör'],
      );
    });

    test('a cell the page never closed is not lost', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<table><tr><td>1 dl</td>\n<td>olja</td>\n<td>jordnötter</tr></table>',
        ),
        contains('jordnötter'),
      );
    });

    test('but not a cell that holds a list of its own', () {
      expect(
        HtmlSanitizer.stripToPlainText(
          '<table><tr><td>1 dl mjölk<br>2 ägg</td>\n<td>Vispa.</td></tr></table>',
        ).split('\n').map((l) => l.trim()),
        ['1 dl mjölk', '2 ägg', 'Vispa.'],
      );
    });

    test('a "<" that is no tag', () {
      expect(
        HtmlSanitizer.stripToPlainText('<p>räkor, vikt < 200 g</p><p>dill</p>'),
        'räkor, vikt < 200 g\ndill',
      );
    });
  });
}
