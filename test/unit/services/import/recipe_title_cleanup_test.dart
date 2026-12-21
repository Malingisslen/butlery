/// A title that is a page label, a cut-off sentence or a skip link is no title
/// (helhetstest omgång 1: "Veckans recept: …", "Och här kommer ännu ett...",
/// "Början på sidans innehåll").
library;

import 'dart:io';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  group('RecipeTitlePicker.cleanedTitle', () {
    test('drops a "Veckans recept:" label and keeps the name', () {
      expect(
        RecipeTitlePicker.cleanedTitle('Veckans recept: Vegansk grönsakswok'),
        'Vegansk grönsakswok',
      );
      expect(
        RecipeTitlePicker.cleanedTitle('Recept: Kladdkaka'),
        'Kladdkaka',
      );
    });

    test('a sentence cut off with an ellipsis is no title', () {
      expect(RecipeTitlePicker.cleanedTitle('Och här kommer ännu ett...'), '');
      expect(RecipeTitlePicker.cleanedTitle('Och här kommer ännu ett…'), '');
    });

    test('a skip link is no title', () {
      expect(RecipeTitlePicker.cleanedTitle('Början på sidans innehåll'), '');
      expect(RecipeTitlePicker.cleanedTitle('Skip to content'), '');
    });

    test('real titles stay as they are', () {
      for (final t in [
        'Recept på kladdkaka',
        'Potatis- och purjolökssoppa',
        'Pasta: krämig och len',
        'Receptfri paj',
      ]) {
        expect(RecipeTitlePicker.cleanedTitle(t), t);
      }
    });
  });

  group('pasted text', () {
    late TextImportStrategy strategy;

    setUp(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();
      strategy = TextImportStrategy();
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    const body = '''
400 g pasta
2 dl grädde
Gör så här
Koka pastan enligt anvisningen på paketet.
Rör ner grädden och låt det bli varmt.''';

    Future<Recipe> parse(String text) async {
      final result = await strategy.import(text);
      expect(result.isSuccess, isTrue, reason: result.errorMessage);
      return result.recipe!;
    }

    test('a "Veckans recept:" label does not reach the saved title', () async {
      final recipe = await parse('Veckans recept: Krämig pasta\n$body');
      expect(recipe.title, 'Krämig pasta');
      expect(recipe.description, isNot(contains('Veckans')));
    });

    test('a cut-off sentence in the headerless fallback is not taken as the '
        'title', () async {
      final recipe = await parse('Och här kommer ännu ett...\n$body');
      expect(recipe.title, isNot(contains('Och här')));
    });
  });

  group('link import', () {
    setUp(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    const page =
        '<html><head><title>Sida</title>'
        '<script type="application/ld+json">'
        '{"@context":"https://schema.org","@type":"Recipe",'
        '"name":"Veckans recept: Krämig pasta","recipeYield":"4",'
        '"recipeIngredient":["400 g pasta","2 dl grädde"],'
        '"recipeInstructions":["Koka pastan enligt anvisningen på paketet.",'
        '"Rör ner grädden och låt det bli varmt."]}'
        '</script></head><body><p>Recept</p></body></html>';

    test('a "Veckans recept:" label does not reach the saved title', () async {
      final strategy = UrlImportStrategy(
        httpClient: MockClient((_) async => http.Response(page, 200)),
        dnsLookup: (_) async => [InternetAddress('8.8.8.8')],
      );
      final result = await strategy.import('https://example.com/recept');
      expect(result.isSuccess, isTrue, reason: result.errorMessage);
      expect(result.recipe!.title, 'Krämig pasta');
    });
  });
}
