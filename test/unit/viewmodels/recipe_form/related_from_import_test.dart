/// BUT-2518/2519 del 5c: the sides an import names are offered as links to
/// the user's own recipes, and written only once the dish is saved.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form/related_from_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

void main() {
  Recipe own(String id, String title) =>
      RecipeBuilder().withId(id).withTitle(title).build();

  group('offers', () {
    test('one own recipe with the name gives one offer', () {
      final r = RelatedFromImport(['Pressgurka']);
      final offers = r.offers([own('a', 'Pressgurka'), own('b', 'Gratäng')]);
      expect(offers.map((o) => o.recipe.id), ['a']);
      expect(offers.single.name, 'Pressgurka');
    });

    test('no match gives no offer', () {
      expect(
        RelatedFromImport(['Pressgurka']).offers([own('b', 'Gratäng')]),
        isEmpty,
      );
    });

    test('two recipes that could be meant give no offer, never a guess', () {
      final r = RelatedFromImport(['Sallad']);
      expect(
        r.offers([own('a', 'Grön sallad'), own('b', 'Sallad med fetaost')]),
        isEmpty,
      );
    });

    test('the dish itself and an already linked recipe are left out', () {
      final r = RelatedFromImport(['Pressgurka', 'Potatismos']);
      final offers = r.offers(
        [own('d', 'Pressgurka'), own('p', 'Potatismos')],
        dishId: 'd',
        alreadyLinked: ['p'],
      );
      expect(offers, isEmpty);
    });

    test('blank and repeated names count once', () {
      expect(RelatedFromImport(['  ', 'Sås', 'Sås']).names, ['Sås']);
    });
  });

  group('link', () {
    test(
      'writes only the recipes the user picked, to the saved dish',
      () async {
        final r = RelatedFromImport(['Pressgurka'])
          ..toggle('a')
          ..toggle('b')
          ..toggle('b');
        final calls = <(String, String)>[];
        await r.link('dish', (a, b) async {
          calls.add((a, b));
          return true;
        });
        expect(calls, [('dish', 'a')]);
      },
    );

    test('a refused or throwing link never stops the others', () async {
      final r = RelatedFromImport(['x'])
        ..toggle('a')
        ..toggle('b')
        ..toggle('c');
      final tried = <String>[];
      await r.link('dish', (a, b) async {
        tried.add(b);
        if (b == 'a') return false;
        if (b == 'b') throw StateError('offline');
        return true;
      });
      expect(tried, ['a', 'b', 'c']);
    });

    test('a second save links nothing again', () async {
      final r = RelatedFromImport(['x'])..toggle('a');
      var count = 0;
      Future<bool> counter(String a, String b) async {
        count++;
        return true;
      }

      await r.link('dish', counter);
      await r.link('dish', counter);
      expect(count, 1);
    });
  });

  group('relatedNamesOf', () {
    test('reads the names the importer left, trimmed', () {
      expect(
        relatedNamesOf({
          'relatedRecipeNames': [' Pressgurka ', '', 3, 'Sås'],
        }),
        ['Pressgurka', 'Sås'],
      );
    });

    test('no metadata or another shape gives none', () {
      expect(relatedNamesOf(null), isEmpty);
      expect(relatedNamesOf({'relatedRecipeNames': 'Pressgurka'}), isEmpty);
    });
  });
}
