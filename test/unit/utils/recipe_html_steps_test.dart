import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;

import 'package:butlery/utils/recipe_html_steps.dart';

void main() {
  test('a recipe class on <body> does not make a payment list the steps', () {
    final doc = html.parse('''
<html><body class="single-recipe">
  <ul class="payment-method"><li>Kort</li><li>Swish</li></ul>
</body></html>''');
    expect(recipeStepsFromHtml(doc), isEmpty);
  });

  test('a steps list named so but outside any recipe container is ignored', () {
    final doc = html.parse('''
<html><body>
  <div class="footer"><ol class="steps"><li>Registrera dig.</li></ol></div>
</body></html>''');
    expect(recipeStepsFromHtml(doc), isEmpty);
  });

  test('a schema.org Recipe item with a named wrapper around the list', () {
    final doc = html.parse('''
<html><body>
  <div itemscope itemtype="https://schema.org/Recipe">
    <div class="method"><ol><li>Hacka löken.</li><li> </li><li>Stek.</li></ol></div>
  </div>
</body></html>''');
    expect(recipeStepsFromHtml(doc), ['Hacka löken.', 'Stek.']);
  });

  test('a steps list inside a recipe container is read', () {
    final doc = html.parse('''
<html><body class="single-recipe">
  <div class="recipe-card">
    <ol class="recipe-instructions"><li>Koka riset.</li><li>Servera.</li></ol>
  </div>
</body></html>''');
    expect(recipeStepsFromHtml(doc), ['Koka riset.', 'Servera.']);
  });

  test(
    'a box named for its path around the recipe does not hide the steps',
    () {
      final doc = html.parse('''
<html><body><div class="with-breadcrumbs">
  <div class="recipe"><ol class="recipe-steps"><li>Koka riset.</li></ol></div>
</div></body></html>''');
      expect(recipeStepsFromHtml(doc), ['Koka riset.']);
    },
  );

  test('the path to the page is not the method, in a box named steps', () {
    for (final path in [
      '<nav><ol><li>Recept</li><li>Grytor</li></ol></nav>',
      '<div class="BreadCrumbs"><ol><li>Recept</li><li>Grytor</li></ol></div>',
    ]) {
      final doc = html.parse('''
<html><body>
  <div class="recipe"><div class="recipe-steps">$path
    <ol><li>Koka riset.</li><li>Servera.</li></ol>
  </div></div>
</body></html>''');
      expect(recipeStepsFromHtml(doc), ['Koka riset.', 'Servera.']);
    }
  });

  test('boxes never closed are read in one pass', () {
    final doc = html.parse('<span><p>a</p>' * 60);
    final watch = Stopwatch()..start();
    expect(stepBoxes(doc.body!), isNotEmpty);
    expect(watch.elapsedMilliseconds, lessThan(2000));
  });

  group('numbered paragraphs', () {
    List<String> steps(String body) =>
        recipeStepsFromHtml(html.parse('<html><body>$body</body></html>'));

    test('three in order from 1 are the method', () {
      expect(
        steps(
          '<div><p>Vispa.</p><p>1. Blanda mjöl och salt.</p>'
          '<p>2. Vispa i mjölken.</p><p>3. Stek.</p><p>Tips! Rör om.</p></div>',
        ),
        ['Blanda mjöl och salt.', 'Vispa i mjölken.', 'Stek.'],
      );
    });

    test('two, a gap or a list of things are not', () {
      for (final body in [
        '<p>1. Blanda mjöl.</p><p>2. Stek.</p>',
        '<p>1. Blanda mjöl.</p><p>3. Stek.</p><p>4. Servera.</p>',
        '<p>1. Linsgryta</p><p>2. Pannkakor</p><p>3. Kladdkaka</p>',
      ]) {
        expect(steps(body), isEmpty, reason: body);
      }
    });
  });

  group('paragraphs under the method heading', () {
    List<String> read(String body) =>
        recipeStepsFromHtml(html.parse('<body>$body</body>'));
    const steps = '<p>Stek kyllingen.</p><p>&nbsp;</p><p>Tilsett vann.</p>';

    test('are the steps, up to the next heading', () {
      expect(
        read('<h3>SLIK GJØR DU</h3><div>$steps</div><h3>Mer</h3><p>Les.</p>'),
        ['Stek kyllingen.', 'Tilsett vann.'],
      );
      expect(
        read(
          '<div class="t"><span>fremgangsmåte</span></div>'
          '<p>Gni kyllingen.</p><p>Ha opp i risen.</p><p>Server.</p>',
        ),
        hasLength(3),
      );
    });

    test('end at a box with a heading in it', () {
      expect(
        read('<h3>Slik gjør du</h3>$steps<div><h4>Mer</h4><p>Les.</p></div>'),
        ['Stek kyllingen.', 'Tilsett vann.'],
      );
    });

    test('are none under two such headings, or when they are no method', () {
      expect(read('<h3>Slik gjør du</h3>$steps<h3>Metod</h3>$steps'), isEmpty);
      expect(read('<h3>Slik gjør du</h3><p>Skriv ut</p>'), isEmpty);
      expect(
        read('<h3>Slik gjør du</h3><p>Vi er glade.</p><p>Veldig.</p>'),
        isEmpty,
      );
    });
  });
}
