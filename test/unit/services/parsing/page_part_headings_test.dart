import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:butlery/services/parsing/page_part_headings.dart';
import 'package:butlery/services/parsing/recipe_page_content.dart';

String _tidied(String body) {
  final document = html_parser.parse(body);
  tidyPost(document);
  return document.body!.innerHtml;
}

void main() {
  test('a heading that says more says only what stands below it', () {
    expect(
      _tidied('<h3>Gör så här (går att förbereda)</h3>'),
      '<h3>Gör så här</h3>',
    );
    expect(
      _tidied(
        '<title>Ugnsbakad fisk på lätt sätt</title>'
        '<body><h2><b>Ingredienser</b> – Ugnsbakad fisk</h2></body>',
      ),
      '<h2>Ingredienser</h2>',
    );
  });

  test('a heading with the servings, or for a part, is left alone', () {
    for (final heading in [
      '<h2>Ingredienser – 4 portioner</h2>',
      '<h2>Sås – med dill</h2>',
      '<h2>Ingredienser – plus jordnötter</h2>',
    ]) {
      expect(_tidied(heading), heading);
    }
  });

  test('tools under their heading go, food does not', () {
    expect(_tidied('<h3>Utrustning:</h3><p>Du behöver: mixer</p>'), isEmpty);

    const withFood = '<h3>Utrustning</h3><p>Mixer och 2 dl grädde</p>';
    expect(_tidied(withFood), withFood);
  });

  group('rows under the ingredients heading', () {
    String row(String text) =>
        _tidied('<h2>Ingredienser</h2><ul><li>$text</li></ul>');

    test('a remark is put in parentheses', () {
      expect(
        row('Valfri fisk, hel eller filead. Jag valde torsk här.'),
        contains(
          '<li>Valfri fisk, hel eller filead (Jag valde torsk här)</li>',
        ),
      );
      expect(row('Salt efter smak.'), contains('<li>Salt efter smak</li>'));
    });

    test('a post is read with its remarks put so', () {
      final post = recipePostHtml(
        '<html><head><title>Fredagsgryta</title></head><body>'
        '<h1>Fredagsgryta</h1><div class="entry-content">'
        '<h2>Ingredienser</h2><ul><li>2 dl linser</li>'
        '<li>Valfri fisk. Jag valde torsk här.</li></ul>'
        '<h2>Gör så här</h2><p>Koka linserna.</p></div></body></html>',
      );

      expect(post, contains('Valfri fisk (Jag valde torsk här)'));
    });

    test('an abbreviation ends no sentence', () {
      for (final text in [
        'ca. 2 dl mjölk',
        '1 st. gul lök',
        '2 msk. Sojasås',
        '1 burk. Jordnötter',
        'En burk. Jordnötter',
      ]) {
        expect(row(text), contains('<li>$text</li>'));
      }
    });
  });

  test('a list inside a row is left alone', () {
    const list =
        '<h2>Ingredienser</h2><ul><li>Såsen. <ul><li>Jordnötter</li>'
        '<li>Lime</li></ul></li></ul>';

    expect(_tidied(list), list);
  });

  group('the story above the list', () {
    const story =
        'Akronymen är inte okänd för mig, men innebörden har aldrig riktigt '
        'fäst sig hos mig förrän nu.';
    const below = '<h2>Ingredienser</h2><p>salt</p>';

    test('goes when the method has a heading of its own', () {
      expect(
        _tidied('<p>$story</p>$below<h2>Gör så här</h2>'),
        isNot(contains('Akronymen')),
      );
    });

    test('a short row above the heading stays', () {
      expect(
        _tidied('<p>Jordnötter</p>$below<h2>Gör så här</h2>'),
        contains('Jordnötter'),
      );
    });

    test('stays without one, and with a number in it', () {
      expect(_tidied('<p>$story</p>$below'), contains('Akronymen'));
      expect(
        _tidied('<p>Till servering: $story</p>$below<h2>Gör så här</h2>'),
        contains('Till servering'),
      );
      expect(
        _tidied('<p>$story För 4 personer.</p>$below<h2>Gör så här</h2>'),
        contains('4 personer'),
      );
    });
  });

  group('a bold line of its own', () {
    String post(String part, {String rows = '450 g laxfilé<br>8 potatisar'}) =>
        '<p><strong>Ingredienser</strong> för 4<br><strong>Dressing</strong><br>'
        '2 dl yoghurt<br><b>$part<br></b>$rows</p>'
        '<p><strong>$part</strong><br>Varva allt i en form.</p>';

    test('over rows and over steps is a part heading in both places', () {
      final text = _tidied(post('Lax och potatis'));

      expect('Lax och potatis:'.allMatches(text), hasLength(2));
    });

    test('that names food its rows lack stays a line', () {
      expect(
        _tidied(post('Räkor', rows: '450 g laxfilé<br>8 potatisar')),
        isNot(contains('Räkor:')),
      );
    });

    test('that stands only once stays a line', () {
      expect(_tidied(post('Lax och potatis')), isNot(contains('Dressing:')));
    });

    test('over no steps stays a line', () {
      final text = _tidied(
        post('Lax och potatis').replaceFirst('Varva allt i en form.', 'Gott'),
      );
      expect(text, isNot(contains('Lax och potatis:')));
    });

    test('is no part when a step follows its single place', () {
      final text = _tidied(
        '<p><strong>Fyllning</strong><br>2 dl yoghurt.<br>1 dl grädde</p>',
      );
      expect(text, isNot(contains('Fyllning:')));
    });

    test('that is bold in one place only stays a line', () {
      final text = _tidied(
        post(
          'Fyllning',
        ).replaceFirst('<p><strong>Fyllning</strong>', '<p>Fyllning'),
      );
      expect(text, isNot(contains('Fyllning:')));
    });

    test('has no rows below a bold name that ends in a colon', () {
      final text = _tidied(
        post(
          'Räkor',
          rows: '450 g laxfilé<br><b>Gör så här:</b><br>Skala och rensa räkor.',
        ),
      );
      expect(text, isNot(contains('Räkor:')));
    });

    test('is not marked twice', () {
      expect(_tidied(post('Lax och potatis:')), isNot(contains('::')));
    });

    test('that is a food of its own stays a line', () {
      expect(
        _tidied(post('Mjöl', rows: '2 dl mjöl<br>1 dl vatten')),
        isNot(contains('Mjöl:')),
      );
    });

    test('over a sentence and not a row stays a line', () {
      expect(
        _tidied(post('Fyllning', rows: 'Så gott')),
        isNot(contains('Fyllning:')),
      );
    });

    test('over no row stays a line', () {
      final text = _tidied(post('Lax och potatis', rows: 'Så gott'));
      expect(text, isNot(contains('Lax och potatis:')));
    });
  });
}
