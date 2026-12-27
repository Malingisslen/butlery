/// BUT-2241: where a shared text lands. A link starts Smart import on its own,
/// a recipe text keeps its link as the source. All of it opens the import box.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/shared_import_route.dart';

void main() {
  test('a bare link starts Smart import on that link', () {
    final route = routeForSharedText('https://www.ica.se/recept/pannkakor-1/');

    expect(route?.route, Routes.smartImport);
    final args = route?.arguments as SmartImportRouteArgs;
    expect(args.text, 'https://www.ica.se/recept/pannkakor-1/');
    expect(args.autoStart, isTrue);
  });

  test('a caption with a link inside starts Smart import on the link', () {
    final route = routeForSharedText(
      'Kolla in det här!\nhttps://www.arla.se/recept/kladdkaka/ via Chrome',
    );

    expect(route?.route, Routes.smartImport);
    expect(
      (route?.arguments as SmartImportRouteArgs).text,
      'https://www.arla.se/recept/kladdkaka/',
    );
  });

  test('a recipe text with its source link keeps the text and the link', () {
    const text =
        'Pannkakor\n3 dl mjöl\n6 dl mjölk\n3 ägg\nVispa ihop och stek.\n'
        'Källa: https://www.ica.se/recept/pannkakor-1/';
    final route = routeForSharedText('  $text  ');

    expect(route?.route, Routes.smartImport);
    final args = route?.arguments as SmartImportRouteArgs;
    expect(args.text, text);
    expect(args.sourceUrl, 'https://www.ica.se/recept/pannkakor-1/');
    expect(args.autoStart, isTrue);
  });

  test('three lines around the link are a recipe, two are a blurb', () {
    const link = 'https://www.ica.se/recept/x/';
    String landsOn(String text) =>
        (routeForSharedText(text)!.arguments as SmartImportRouteArgs).text;

    expect(landsOn('Pannkakor\nMjöl, mjölk\n$link'), link);
    const recipe = 'Pannkakor\nMjöl, mjölk\nVispa och stek\n$link';
    expect(landsOn(recipe), recipe);
  });

  test(
    'importLinkIn takes the link from a blurb and nothing from a recipe',
    () {
      const link = 'https://www.ica.se/recept/x/';
      expect(importLinkIn('Testa den här! $link'), link);
      expect(importLinkIn('Pannkakor\n3 dl mjöl\nStek.\n$link'), isNull);
      expect(importLinkIn('2 dl mjölk\n3 ägg'), isNull);
    },
  );

  test('a caption with hashtags is a blurb, not a recipe', () {
    final route = routeForSharedText(
      'Så steker du 5 st ägg #bake #cook #grill\n'
      'https://www.instagram.com/reel/abc/',
    );

    expect(route?.route, Routes.smartImport);
  });

  test('recipe words inside the link itself do not count as a recipe', () {
    final route = routeForSharedText(
      'https://www.ica.se/recept/stek-3-dl-mjolk-och-vispa-ihop-500-g/',
    );

    expect(route?.route, Routes.smartImport);
  });

  test('text without a link opens the box on it, trimmed', () {
    final route = routeForSharedText('  2 dl mjölk\n3 ägg\nVispa ihop.  ');

    expect(route?.route, Routes.smartImport);
    final args = route?.arguments as SmartImportRouteArgs;
    expect(args.text, '2 dl mjölk\n3 ägg\nVispa ihop.');
    expect(args.sourceUrl, isNull);
  });

  test('punctuation closing a sentence around the link is not part of it', () {
    final route = routeForSharedText(
      'Receptet (https://www.ica.se/recept/x/). Testa!',
    );

    expect(
      (route?.arguments as SmartImportRouteArgs).text,
      'https://www.ica.se/recept/x/',
    );
  });

  test('autoStart false hands the link over to prefill only', () {
    final route = routeForSharedText(
      'https://www.ica.se/recept/x/',
      autoStart: false,
    );

    expect((route?.arguments as SmartImportRouteArgs).autoStart, isFalse);
  });

  test('the first link wins, and plain http counts', () {
    final route = routeForSharedText(
      'http://www.ica.se/recept/a/ eller https://www.arla.se/recept/b/',
    );

    expect(
      (route?.arguments as SmartImportRouteArgs).text,
      'http://www.ica.se/recept/a/',
    );
  });

  test('blank text goes nowhere', () {
    expect(routeForSharedText('   \n '), isNull);
  });

  test('text marked in Chrome loses its quotes and the link its echo', () {
    const page = 'https://www.example.se/recept/pannkakor/';
    final route = routeForSharedText(
      '"Ingredienser\n3 dl mjöl\n3\nägg"\n $page#:~:text=Ingredienser,%C3%A4gg',
    );
    final args = route!.arguments as SmartImportRouteArgs;
    expect(args.text, 'Ingredienser\n3 dl mjöl\n3\nägg');
    expect(args.sourceUrl, page);
    expect(firstLinkIn('"a"\n $page#:~:text=a'), page);
  });

  test('marked text loses its quotes when the link scheme is in capitals', () {
    final route = routeForSharedText(
      '"Ingredienser\n3 dl mjöl\n3\nägg"\n HTTPS://www.example.se/recept/x/',
    );

    expect(
      (route!.arguments as SmartImportRouteArgs).text,
      'Ingredienser\n3 dl mjöl\n3\nägg',
    );
  });
}
