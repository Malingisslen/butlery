/// BUT-2609: a page without recipe data is read as its article, and as a
/// whole only when the article alone holds no recipe.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/parsing_tier.dart';
import 'package:butlery/services/parsing/tiers/rule_based_tier.dart';

Future<ParsedRecipe> _parse(String body, {String dish = 'Linsgryta'}) async {
  final result = await RuleBasedTier(getFeatureFlags: () => null).parse(
    ParsingContext.fromUrl(
      url: 'https://matbloggen.example/linsgryta',
      htmlContent:
          '<html><head><title>$dish - Matbloggen</title></head>'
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

class _Scorer with QualityScoring {}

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

  // The first line is read as the dish, and it must not be the first row.
  for (final first in ['Jordnötter', 'Mjölk', 'Smör till formen']) {
    for (final (where, before, inside) in [
      ('over', '<h1>Linsgryta</h1>', ''),
      ('in', '', '<h1>Linsgryta</h1>'),
    ]) {
      test('"$first" first in the post box stays, title $where it', () async {
        final recipe = await _parse(
          '$before<div class="entry-content">$inside<p>$first</p>'
          '<p>2 dl röda linser</p><p>1 gul lök</p><p>4 dl vatten</p>'
          '$_method</div>',
        );

        expect(recipe.title.value, 'Linsgryta');
        expect(_rows(recipe), [
          first,
          '2 dl röda linser',
          '1 gul lök',
          '4 dl vatten',
        ]);
      });
    }
  }

  test('the title repeated over the list is no row', () async {
    final recipe = await _parse(
      '<h1>Linsgryta</h1><p>Linsgryta</p>'
      '<ul><li>2 dl röda linser</li><li>1 gul lök</li><li>4 dl vatten</li></ul>'
      '$_method',
    );

    expect(_rows(recipe), ['2 dl röda linser', '1 gul lök', '4 dl vatten']);
  });

  test('a row equal to the title inside the list stays', () async {
    final recipe = await _parse(
      '<h1>Jordnötskräm</h1><h2>Ingredienser</h2>'
      '<ul><li>2 dl grädde</li><li>Jordnötskräm</li><li>1 gul lök</li></ul>'
      '$_method',
      dish: 'Jordnötskräm',
    );

    expect(_rows(recipe), ['2 dl grädde', 'Jordnötskräm', '1 gul lök']);
  });

  test('a title that is a food stays a row with no list heading', () async {
    final recipe = await _parse(
      '<h1>Räkor</h1><p>Räkor</p>'
      '<ul><li>2 dl grädde</li><li>1 gul lök</li><li>4 dl vatten</li></ul>'
      '$_method',
      dish: 'Räkor',
    );

    expect(_rows(recipe), contains('Räkor'));
  });

  test('a short step beside a long one never lowers the score', () {
    const long =
        'Hacka löken fint och fräs den länge i en stor gryta med lock.';
    final scorer = _Scorer();

    expect(
      scorer.scoreInstructions([long, 'Servera.']),
      greaterThanOrEqualTo(scorer.scoreInstructions([long])),
    );
  });
}
