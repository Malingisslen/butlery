/// Microdata with the older `itemprop="ingredients"`, one element per group
/// of lines separated by `<br>` (helhetstest omgång 1: a Swedish food blog).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/utils/recipe_scraper.dart';

const _page = '''
<html><body>
<div itemscope itemtype="http://schema.org/Recipe">
  <h1 itemprop="name">Bönbiffar</h1>
  <p class="ingredients" itemprop="ingredients"> 3 dl kokta vita bönor<br /> 2 palsternackor<br /> 1 tsk <a href="https://example.com/">sumak</a></p>
  <h2 itemprop="ingredients">Sallad:</h2>
  <p itemprop="ingredients">2 dl bulgur<br>1/2 lime</p>
  <ul itemprop="recipeInstructions"><li>Mosa bönorna.</li><li>Stek biffarna.</li></ul>
</div>
</body></html>
''';

void main() {
  test('each <br>-separated line is its own ingredient', () {
    final data = extractRecipeFromHtml(_page)!;

    expect(data['recipeIngredient'], [
      '3 dl kokta vita bönor',
      '2 palsternackor',
      '1 tsk sumak',
      'Sallad:',
      '2 dl bulgur',
      '1/2 lime',
    ]);
  });

  test(
    'a Landleyskok element is split at <br> and its comments are dropped',
    () {
      final data = extractRecipeFromHtml('''
<div itemscope itemtype="http://schema.org/Recipe">
  <p itemprop="recipeIngredient" itemprop="ingredients"> 4 dl vatten<br /> 1 tsk salt</p>
  <p itemprop="recipeIngredient" itemprop="ingredients"><!-- cms -->2 gula lökar<br>1,3 kg potatis</p>
</div>
''')!;

      expect(data['recipeIngredient'], [
        '4 dl vatten',
        '1 tsk salt',
        '2 gula lökar',
        '1,3 kg potatis',
      ]);
    },
  );

  test('recipeIngredient, when present, is read as before', () {
    final data = extractRecipeFromHtml('''
<div itemscope itemtype="https://schema.org/Recipe">
  <span itemprop="name">Omelett</span>
  <span itemprop="recipeIngredient">3 ägg</span>
  <span itemprop="ingredients">ignoreras<br>också</span>
</div>''')!;

    expect(data['recipeIngredient'], ['3 ägg']);
  });
}
