import 'package:butlery/services/import/recipe_web_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('words go to DuckDuckGo in Swedish with strict safe search', () {
    final uri = RecipeWebSearch.addressFor('  lax &  dill ')!;
    expect(uri.scheme, 'https');
    expect(uri.host, 'duckduckgo.com');
    expect(uri.queryParameters, {
      'q': 'lax & dill recept',
      'kl': 'se-sv',
      'kad': 'sv_SE',
      'kp': '1',
    });
  });

  test('"recept" is not said twice', () {
    for (final typed in [
      'laxpudding recept',
      'Recept på bullar',
      'pie recipe',
    ]) {
      expect(RecipeWebSearch.addressFor(typed)!.queryParameters['q'], typed);
    }
  });

  test('a typed web address opens that page', () {
    expect(
      RecipeWebSearch.addressFor('http://matbloggen.se/lax').toString(),
      'https://matbloggen.se/lax',
    );
  });

  test('an address that may not be shown is searched for, never opened', () {
    for (final typed in ['https://192.168.1.1/x', 'https://a@evil.com/']) {
      expect(RecipeWebSearch.addressFor(typed)!.host, 'duckduckgo.com');
    }
  });

  test('what an ad adds is taken off a link, and nothing else is', () {
    const page = 'https://matbloggen.se/lax';
    for (final (given, kept) in [
      ('$page?gclid=1', page),
      ('$page?a=%C3%A5+b&fbclid=1&UTM_medium=x', '$page?a=%C3%A5+b'),
      ('$page?utm_source=x#steg', '$page#steg'),
      ('$page?id=7&gclidish=1', '$page?id=7&gclidish=1'),
      (page, page),
    ]) {
      expect(RecipeWebSearch.withoutTracking(given), kept);
    }
  });

  test('nothing typed looks for nothing', () {
    expect(RecipeWebSearch.addressFor('   '), isNull);
  });

  test('only the engine itself counts as the engine', () {
    expect(RecipeWebSearch.isEngine('DuckDuckGo.com'), isTrue);
    expect(RecipeWebSearch.isEngine('html.duckduckgo.com'), isTrue);
    expect(RecipeWebSearch.isEngine('notduckduckgo.com'), isFalse);
  });
}
