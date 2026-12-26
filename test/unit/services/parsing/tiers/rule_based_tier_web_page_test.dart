/// BUT-2609: a page without recipe data is read as its article, and as a
/// whole only when the article alone holds no recipe.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/rule_based_tier.dart';

Future<ParsedRecipe> _parse(String body) async {
  final result = await RuleBasedTier(getFeatureFlags: () => null).parse(
    ParsingContext.fromUrl(
      url: 'https://matbloggen.example/linsgryta',
      htmlContent:
          '<html><head><title>Linsgryta - Matbloggen</title></head>'
          '<body>$body</body></html>',
      userId: 'u',
      parserVersion: '2.0.0',
    ),
  );
  expect(result.recipe, isNotNull);
  return result.recipe!;
}

List<String> _rows(ParsedRecipe recipe) => [
  for (final row in recipe.ingredients.value!) row.originalLine,
];

const _ingredients = '''
<h2>Ingredienser</h2>
<ul><li>2 dl röda linser</li><li>1 gul lök</li><li>4 dl vatten</li></ul>
''';

const _method = '''
<h2>Gör så här</h2>
<p>Hacka löken och fräs den i en gryta.</p>
<p>Koka linserna i vattnet i tjugo minuter.</p>
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('menu and comments give no rows, the heading gives the title', () async {
    final recipe = await _parse('''
      <nav><ul><li>Frukost</li><li>Middag</li></ul></nav>
      <article><h1>Linsgryta</h1>$_ingredients$_method</article>
      <div class="comments"><p>Jag tog 3 msk smör</p></div>
    ''');

    expect(recipe.title.value, 'Linsgryta');
    expect(_rows(recipe), ['2 dl röda linser', '1 gul lök', '4 dl vatten']);
  });

  test('steps that stand in an aside are still found', () async {
    final recipe = await _parse(
      '<h1>Linsgryta</h1>$_ingredients<aside>$_method</aside>',
    );

    expect(recipe.title.value, 'Linsgryta');
    expect(recipe.instructions.value, [
      'Hacka löken och fräs den i en gryta.',
      'Koka linserna i vattnet i tjugo minuter.',
    ]);
  });
}
