import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/parsing/recipe_page_content.dart';

RecipePage _read(String body, {String name = 'Linsgryta - Matbloggen'}) =>
    readRecipePage(
      '<html><head><title>$name</title></head><body>$body</body></html>',
    );

void main() {
  group('title', () {
    test('is the heading that is also in the page name', () {
      expect(_read('<h2>Meny</h2><h1>Linsgryta</h1>').title, 'Linsgryta');
    });

    test('is not the site logo that leads home', () {
      final page = _read(
        '<h1><a href="/">Matbloggen</a></h1><h2>Linsgryta</h2>'
        '<h3>Ingredienser</h3><p>2 dl linser</p>',
        name: 'Matbloggen: Linsgryta',
      );

      expect(page.title, 'Linsgryta');
    });

    test('loses a column name before the dish', () {
      final page = _read(
        '<h1>Veckans recept: Linsgryta</h1>',
        name: 'Veckans recept: Linsgryta - Matbloggen',
      );

      expect(page.title, 'Linsgryta');
    });

    test('is not the site name beside a dish named otherwise', () {
      final page = _read(
        '<h2>Matbloggen</h2><h1>Grytan alla älskar</h1><p>2 dl linser</p>',
      );

      expect(page.title, isNull);
    });

    test('is not a heading that only begins the first word', () {
      expect(_read('<h2>Lins</h2>').title, isNull);
    });

    test('is null when no heading matches', () {
      expect(_read('<h1>Välkommen hit</h1>').title, isNull);
    });
  });

  group('surroundings', () {
    test('menu, aside, footer, comments and sidebar are removed', () {
      final html = _read('''
        <nav>Startsidan</nav>
        <article><p>Koka linserna.</p></article>
        <aside>Om mig</aside>
        <div class="comments">Vad gott!</div>
        <div id="sidebar">Arkiv</div>
        <footer>Kontakt</footer>
      ''').html!;

      expect(html, contains('Koka linserna.'));
      for (final gone in [
        'Startsidan',
        'Om mig',
        'Vad gott!',
        'Arkiv',
        'Kontakt',
      ]) {
        expect(html, isNot(contains(gone)));
      }
    });

    // A lost row can hide an allergen.
    for (final (what, content) in [
      ('the ingredients heading', '<h3>Ingredienser</h3><p>Grädde</p>'),
      ('a measured row', '<p>2 dl grädde</p>'),
      (
        'counted rows without units',
        '<ul><li>2 ägg</li><li>1 citron</li></ul>',
      ),
    ]) {
      for (final name in ['sidebar', 'menu']) {
        test('a box named $name with $what is kept', () {
          final html = _read(
            '<nav>Startsidan</nav><div class="$name">$content</div>',
          ).html!;

          expect(html, contains('<div class="$name">$content</div>'));
          expect(html, isNot(contains('Startsidan')));
        });
      }
    }

    test('posts after the linked one are removed', () {
      final html = _read('''
        <div class="post"><h2>Linsgryta</h2><p>2 dl linser</p>
          <p>Gör så här:</p><p>Koka linserna.</p></div>
        <div class="post"><h2><a href="/paj">Paj</a></h2><p>2 dl mjölk</p></div>
        <div class="post"><h2><a href="/bulle">Bulle</a></h2></div>
      ''').html!;

      expect(html, contains('Koka linserna.'));
      expect(html, isNot(contains('2 dl mjölk')));
    });

    test('parts of the recipe under anchor headings keep their rows', () {
      final page = _read('''
        <div class="part"><h1>Linsgryta</h1><p>2 dl linser</p>
          <h3>Gör så här</h3><p>Koka linserna.</p></div>
        <div class="part"><h2><a href="#sas">Sås</a></h2>
          <p>1 dl jordnötter</p></div>
        <div class="part"><h2>Salsa <a href="#salsa">#</a></h2>
          <p>3 tomater</p></div>
      ''');

      expect(page.html, isNull);
    });

    test('linked food in an aside keeps its box', () {
      final page = _read('<aside><a href="/rakor">Räkor</a></aside>');

      expect(page.html, isNull);
    });

    test('a linked sauce beside the dish keeps its rows', () {
      final page = _read('''
        <div class="block"><h1>Linsgryta</h1><p>2 dl linser</p></div>
        <div class="block"><h3><a href="/sas">Jordnötssås</a></h3>
          <p>2 msk jordnötssmör</p></div>
        <div class="block"><h3><a href="/ris">Ris</a></h3><p>3 dl ris</p></div>
        <p>Koka linserna.</p>
      ''');

      expect(page.html, isNull);
    });

    test('a single linked box after a whole recipe keeps its rows', () {
      final page = _read('''
        <div class="block"><h1>Linsgryta</h1><p>2 dl linser</p>
          <p>Gör så här:</p><p>Koka linserna.</p></div>
        <div class="block"><h3><a href="/sas">Jordnötssås</a></h3>
          <p>2 msk jordnötssmör</p></div>
      ''');

      expect(page.html, isNull);
    });

    test('the box around the recipe heading is kept whatever its name', () {
      final page = _read(
        '<div class="content has-sidebar"><header><h1>Linsgryta</h1>'
        '</header>'
        '<p>Enligt smak</p></div><p>Koka linserna.</p>',
      );

      expect(page.html, isNull);
    });

    test('food without an amount keeps its box, a menu link does not', () {
      final html = _read(
        '<aside><p>Jordnötter</p></aside>'
        '<div class="menu"><a href="/fisk">Fisk</a></div>',
      ).html!;

      expect(html, contains('Jordnötter'));
      expect(html, isNot(contains('Fisk')));
    });

    test('html is null when nothing was removed', () {
      expect(_read('<h1>Linsgryta</h1><p>2 dl linser</p>').html, isNull);
    });
  });
}
