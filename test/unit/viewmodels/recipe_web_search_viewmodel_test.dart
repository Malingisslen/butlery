import 'dart:async';

import 'package:butlery/services/import/recipe_web_search.dart';
import 'package:butlery/viewmodels/recipe_web_search_viewmodel.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

String _page(String jsonLd) =>
    '<html><head><script type="application/ld+json">$jsonLd</script></head>'
    '<body></body></html>';

const _lax = 'https://matbloggen.se/lax';
const _recipe = (title: 'Lax', ingredients: 5);
const _dill = 'https://matbloggen.se/dill';

void main() {
  group('a page holds a recipe', () {
    test('when its recipe data has ingredients', () {
      expect(
        recipeOnPage(
          _page(
            '{"@type":"Recipe","name":"Lax",'
            '"recipeIngredient":["400 g lax"," ","dill"]}',
          ),
        ),
        (title: 'Lax', ingredients: 2),
      );
    });

    test('and the group headings among its ingredients are not counted', () {
      expect(
        recipeOnPage('''
<html><head><script type="application/ld+json">{"@type":"Recipe","name":"Lax",
"recipeIngredient":["Laxfyllning","400 g lax","dill","Topping","1 citron"]}</script></head><body>
<h3>Laxfyllning</h3><ul><li>400 g lax</li><li>dill</li></ul>
<h3>Topping</h3><ul><li>1 citron</li></ul></body></html>'''),
        (title: 'Lax', ingredients: 3),
      );
      expect(
        recipeOnPage(
          _page(
            '{"@type":"Recipe","name":"Lax",'
            '"recipeIngredient":["Ingredienser:","Till servering:","potatis"]}',
          ),
        ),
        (title: 'Lax', ingredients: 1),
        reason: 'headings known by their colon, on a page that draws none',
      );
    });

    test(
      'not when the data has no ingredients, is an article or is missing',
      () {
        expect(
          recipeOnPage(_page('{"@type":"Recipe","name":"Lax"}')),
          isNull,
        );
        expect(
          recipeOnPage(
            _page('{"@type":"Recipe","name":"Lax","recipeIngredient":[" "]}'),
          ),
          isNull,
        );
        expect(recipeOnPage(_page('{"@type":"Article"}')), isNull);
        expect(recipeOnPage('<p>400 g lax</p>'), isNull);
      },
    );
  });

  group('Hämta', () {
    late List<String> checked;
    late RecipeWebSearchViewModel vm;

    setUp(() {
      checked = [];
      vm = RecipeWebSearchViewModel(
        readRecipe: (html) async {
          checked.add(html);
          return html.contains('recipe') ? _recipe : null;
        },
      )..searchFor('lax');
    });
    tearDown(() => vm.dispose());

    test('is lit by the page shown, with its address and markup', () async {
      vm.pageChanged(_lax);
      await vm.pageRead(_lax, 'recipe');
      expect(vm.found, (url: _lax, html: 'recipe', recipe: _recipe));
    });

    test('stays dark on a page without a recipe, until one is there', () async {
      vm.pageChanged(_lax);
      await vm.pageRead(_lax, 'half');
      expect(vm.found, isNull);
      await vm.pageRead(_lax, 'recipe');
      expect(vm.found, isNotNull);
    });

    test('goes dark when another page opens or a new search starts', () async {
      vm.pageChanged(_lax);
      await vm.pageRead(_lax, 'recipe');
      vm.pageChanged(_dill);
      expect(vm.found, isNull);

      await vm.pageRead(_dill, 'recipe');
      expect(vm.found, isNotNull);
      vm.searchFor('dill');
      expect(vm.found, isNull);
    });

    test('is never lit by a page that has gone away', () async {
      final answer = Completer<RecipeOnPage?>();
      final slow = RecipeWebSearchViewModel(readRecipe: (_) => answer.future);
      addTearDown(slow.dispose);
      slow
        ..searchFor('lax')
        ..pageChanged(_lax);
      final read = slow.pageRead(_lax, 'recipe');
      slow.pageChanged(_dill);
      answer.complete(_recipe);
      await read;
      expect(slow.found, isNull);

      await vm.pageRead(_lax, 'recipe');
      expect(checked, isEmpty, reason: 'not the page shown');
    });

    test('is never lit by the search engine or an endless page', () async {
      const results = 'https://duckduckgo.com/?q=lax';
      vm.pageChanged(results);
      await vm.pageRead(results, 'recipe');
      vm.pageChanged(_lax);
      await vm.pageRead(
        _lax,
        'recipe'.padRight(RecipeWebSearch.maxPageLength + 1),
      );
      expect(vm.found, isNull);
      expect(checked, isEmpty);
    });

    test(
      'holds the latest reading of a page that fills in its recipe',
      () async {
        final filling = RecipeWebSearchViewModel(
          readRecipe: (html) async => (title: 'Lax', ingredients: html.length),
        );
        addTearDown(filling.dispose);
        filling.pageChanged(_lax);
        final reads = [
          filling.pageRead(_lax, '123'),
          filling.pageRead(_lax, '1234567890'),
        ];
        await Future.wait(reads);
        expect(filling.found?.recipe.ingredients, 10);
        expect(filling.found?.html, '1234567890');

        await filling.pageRead(_lax, '123456789012');
        expect(filling.found?.html, '123456789012');
      },
    );

    test('reads one page at a time and then only the latest', () async {
      final asked = <String>[];
      final first = Completer<RecipeOnPage?>();
      final busy = RecipeWebSearchViewModel(
        readRecipe: (html) {
          asked.add(html);
          return html == '1' ? first.future : Future.value(_recipe);
        },
      );
      addTearDown(busy.dispose);
      final reads = <Future<void>>[];
      for (final n in ['1', '2', '3']) {
        busy.pageChanged('$_lax$n');
        reads.add(busy.pageRead('$_lax$n', n));
      }
      expect(asked, ['1']);
      first.complete(_recipe);
      await Future.wait(reads);
      expect(asked, ['1', '3']);
      expect(busy.found?.url, '${_lax}3');
    });

    test('a page that is never read through does not stop the next', () {
      fakeAsync((async) {
        final stuck = RecipeWebSearchViewModel(
          readRecipe: (html) => html == 'stuck'
              ? Completer<RecipeOnPage?>().future
              : Future.value(_recipe),
        );
        stuck.pageChanged(_lax);
        unawaited(stuck.pageRead(_lax, 'stuck'));
        stuck.pageChanged(_dill);
        unawaited(stuck.pageRead(_dill, 'recipe'));
        async.elapse(const Duration(seconds: 9));
        expect(stuck.found, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(stuck.found?.url, _dill);
        stuck.dispose();
      });
    });

    test('gives the link without what an ad added to it', () async {
      const address = '$_lax?msclkid=abc&portioner=4&utm_source=x';
      vm.pageChanged(address);
      await vm.pageRead(address, 'recipe');
      expect(vm.found?.url, '$_lax?portioner=4');
    });

    test('survives a page the reader cannot take in', () async {
      final broken = RecipeWebSearchViewModel(
        readRecipe: (_) async => throw const FormatException('x'),
      );
      addTearDown(broken.dispose);
      broken.pageChanged(_lax);
      await broken.pageRead(_lax, 'recipe');
      expect(broken.found, isNull);
    });
  });

  test('the site is named once the user has left the search engine', () {
    final vm = RecipeWebSearchViewModel();
    addTearDown(vm.dispose);
    vm.showHost('duckduckgo.com');
    expect(vm.site, isNull);
    vm.showHost('www.matbloggen.se');
    expect(vm.site, 'www.matbloggen.se');
  });

  test('trying again opens the same search anew', () {
    final vm = RecipeWebSearchViewModel();
    addTearDown(vm.dispose);
    vm.retry();
    expect(vm.search, 0);
    vm.searchFor('lax');
    final before = (vm.start, vm.search);
    vm.pageCouldNotBeShown();
    expect(vm.failed, isTrue);
    vm.retry();
    expect(vm.failed, isFalse);
    expect(vm.start, before.$1);
    expect(vm.search, greaterThan(before.$2));
  });
}
