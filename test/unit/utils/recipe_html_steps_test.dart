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
}
