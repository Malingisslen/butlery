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

    test('is not the heading for screen readers, with the site in it', () {
      final page = _read(
        '<h1>Linsgryta</h1><p>2 dl linser</p>'
        '<h2 class="screen-reader-text">Linsgryta – Matbloggen</h2>',
        name: 'Linsgryta – Matbloggen',
      );

      expect(page.title, 'Linsgryta');
    });

    test('is not a heading that only begins the first word', () {
      expect(_read('<h2>Lins</h2>').title, isNull);
    });

    test('is null when no heading matches', () {
      expect(_read('<h1>Välkommen hit</h1>').title, isNull);
    });
  });

  test('the title is the dish before the site, when the page says it', () {
    expect(
      _read(
        '<div class="top">Linsgryta</div><p>2 dl linser</p>',
        name: 'Linsgryta | Matbloggen',
      ).title,
      'Linsgryta',
    );
    expect(
      _read('<p>2 dl linser</p>', name: 'Linsgryta | Matbloggen').title,
      isNull,
    );
  });

  test('the words under a picture are not in the recipe', () {
    final html = _read(
      '<h1>Linsgryta</h1><h3>Ingredienser</h3><p>2 dl linser</p>'
      '<figure><figcaption>Voila, en god gryta.</figcaption></figure>',
    ).html;

    expect(html, contains('2 dl linser'));
    expect(html, isNot(contains('Voila')));
  });

  group('headings in the list', () {
    const over = '<h1>Linsgryta</h1><h3>Ingredienser</h3><p>2 dl linser</p>';

    test('a heading over rows is marked as a part', () {
      for (final rows in [
        '<p>1 dl socker</p><p>1 ägg</p>',
        '<ul><li>1 dl socker</li></ul>',
      ]) {
        final html = _read('$over<h4>Glasyr</h4>$rows').html;
        expect(html, contains('Glasyr:'));
      }
    });

    test('one that names food no row under it has stays a row', () {
      final html = _read(
        '<nav>Meny</nav>$over<h4>Räkor</h4><p>1 dl olja</p>',
      ).html;
      expect(html, isNotNull);
      expect(html, isNot(contains('Räkor:')));
    });

    test('the first one, before any row, is not marked', () {
      final html = _read(
        '<nav>Meny</nav><h1>Tårta</h1><h4>Glasyr</h4><p>1 dl socker</p>',
      ).html;
      expect(html, isNotNull);
      expect(html, isNot(contains('Glasyr:')));
    });

    test('one over text or above the list is not marked', () {
      final html = _read(
        '<nav>Meny</nav><h4>Glasyr</h4>$over<h4>Fyllning</h4><p>Så god!</p>',
      ).html;
      expect(html, isNotNull);
      expect(html, isNot(contains(RegExp('Glasyr:|Fyllning:'))));
    });
  });

  group('surroundings', () {
    test('what stands above the dish name is removed', () {
      final html = _read(
        '<p>Sörmland</p><div><p>Läs mer om oss</p>'
        '<h1>Linsgryta</h1><p>2 dl linser</p></div>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Sörmland')));
      expect(html, isNot(contains('Läs mer')));
      expect(html, contains('2 dl linser'));
    });

    test('but not when a row stands there', () {
      final html = _read(
        '<nav>Meny</nav><p>Läs detta</p><p>2 dl linser</p>'
        '<h1>Linsgryta</h1><p>Koka.</p>',
      ).html;

      expect(html, contains('2 dl linser'));
      expect(html, contains('Läs detta'));
    });

    test('nor when a food or the heading of the list stands there', () {
      for (final row in ['Jordnötter', 'Råvaror', '4 portioner']) {
        final html = _read(
          '<nav>Meny</nav><p>Till servering</p><p>$row</p>'
          '<h1>Linsgryta</h1><p>2 dl linser</p>',
        ).html;

        expect(html, contains('Till servering'), reason: row);
        expect(html, contains(row));
      }
    });

    test('a print button and a box that leads on are removed', () {
      final html = _read(
        '<h1>Linsgryta</h1><a class="btn-print-link">Print</a>'
        '<p>2 dl linser</p><section class="trip-cta">Utforska fler</section>'
        '<div class="star-rating">Lämna omdöme</div>'
        '<div class="print-area"><p>1 dl räkor</p></div>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Print')));
      expect(html, isNot(contains('Utforska')));
      expect(html, isNot(contains('omdöme')));
      expect(html, contains('1 dl räkor'));
    });

    test('but a list in a box named for its rating stays', () {
      for (final name in ['recipe has-rating', 'ingredients cta']) {
        final html = _read(
          '<nav>Meny</nav><h1>Linsgryta</h1><p>2 dl linser</p>'
          '<div class="$name"><ul><li>Nougat</li></ul></div>',
        ).html;

        expect(html, contains('Nougat'), reason: name);
      }
    });

    test('a date inside the heading is not part of the dish', () {
      final page = _read(
        '<h3>Sök recept</h3>'
        '<h2><time>Oct 13</time> Linsgryta</h2><p>2 dl linser</p>',
      );

      expect(page.title, 'Linsgryta');
      expect(page.html, isNot(contains('Sök recept')));
    });

    test('a window that opens over the page is removed', () {
      final html = _read(
        '<h1>Linsgryta</h1><p>2 dl linser</p>'
        '<div class="modal fade">Få nyhetsbrevet</div>'
        '<div role="dialog">Logga in här</div>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('nyhetsbrevet')));
      expect(html, isNot(contains('Logga in')));
    });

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

  group('a page that goes on under the method', () {
    const recipe =
        '<h3>Ingredienser</h3><ul><li>2 dl linser</li><li>1 gul lök</li></ul>'
        '<h3>Gör så här</h3><ol><li>Koka linserna.</li></ol><p>Servera.</p>';
    const advice = '<h2>Så lyckas du</h2><p>Rör om ofta.</p>';

    test('ends at the next heading of a higher rank', () {
      final html = _read(
        '<div><h2>Linsgryta</h2>$recipe$advice</div><div><h2>Frågor</h2></div>',
      ).html;

      expect(html, contains('Servera.'));
      expect(html, isNot(contains('Rör om ofta')));
      expect(html, isNot(contains('Frågor')));
    });

    for (final (what, below) in [
      ('a measured row', '<p>1 dl jordnötssmör</p>'),
      ('food with no amount', '<p>Jordnötssmör</p>'),
      ('another list', '<h3>Du behöver även</h3><p>Dadelsirap</p>'),
      ('bare text', '2 msk jordnötssmör<br>Sesamfrön<br>'),
      (
        'a post that has comments',
        '<div class="entry has-comments"><p>1 dl jordnötter</p></div>',
      ),
    ]) {
      test('is kept whole when $what stands below', () {
        final html = '<h2>Linsgryta</h2>$recipe$advice$below';

        expect(_read(html).html, isNull);
      });
    }

    test('ends there although a numbered heading names a food', () {
      final html = _read(
        '<h2>Linsgryta</h2>$recipe$advice'
        '<h3>2. Lägg inte för många linser i samma kastrull</h3>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Rör om ofta')));
    });

    for (final row in ['2. Salta jordnötter', '2. Rosta 1 dl jordnötter']) {
      test('is kept whole when "$row" stands below', () {
        expect(
          _read('<h2>Linsgryta</h2>$recipe$advice<p>$row</p>').html,
          isNull,
        );
      });
    }

    test('ends there although the comments name an amount', () {
      final html = _read(
        '<h2>Linsgryta</h2>$recipe$advice'
        '<div id="comments"><p>1 dl grädde</p></div>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Rör om ofta')));
    });

    for (final part in ['Glasyr', 'Servering', 'Så här gör du såsen']) {
      test('is kept whole when "$part" may head a part of the recipe', () {
        expect(
          _read(
            '<h2>Linsgryta</h2>$recipe<h2>$part</h2><p>Vispa grädden.</p>',
          ).html,
          isNull,
        );
      });
    }

    for (final (name, title) in [
      ('Veckans recept – Linsgryta', 'Linsgryta'),
      ('Recept - Linsgryta', 'Linsgryta'),
      ('Kyckling – thailändsk stil', 'Kyckling – thailändsk stil'),
    ]) {
      test('named "$name" is called "$title"', () {
        expect(_read('<h2>$name</h2>$recipe', name: name).title, title);
      });
    }

    test('is never named by a column that both begin with', () {
      expect(
        _read(
          '<h2>Recept – linsgryta som värmer</h2>$recipe',
          name: 'Recept – så blir grytan bäst',
        ).title,
        isNot('Recept'),
      );
    });

    test('loses "Tips" of the same rank, up to the next heading', () {
      final html = _read(
        '<h2>Linsgryta</h2>$recipe<h3>Tips</h3><p>Rör om ofta.</p>'
        '<h3>Glasyr</h3><p>Vispa grädden.</p>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Tips')));
      expect(html, isNot(contains('Rör om ofta')));
      expect(html, contains('Vispa grädden.'));
      expect(html, contains('Servera.'));
    });

    test('keeps "Tips" of the same rank when a row stands in it', () {
      expect(
        _read(
          '<h2>Linsgryta</h2>$recipe<h3>Tips</h3><p>1 dl jordnötssmör</p>',
        ).html,
        anyOf(isNull, contains('1 dl jordnötssmör')),
      );
    });

    test('keeps "Tips" of a lower rank', () {
      expect(
        _read(
          '<h2>Linsgryta</h2>$recipe<h4>Tips</h4><p>Rör om ofta.</p>',
        ).html,
        isNull,
      );
    });

    test('knows its method heading by how it begins', () {
      final html = _read(
        '<h2>Linsgryta</h2>'
        '${recipe.replaceFirst('Gör så här', 'Så här gör du linsgrytan')}'
        '<h3>Tips</h3><p>Rör om ofta.</p>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Rör om ofta')));
    });

    test('is named by what the page and the heading both begin with', () {
      expect(
        _read(
          '<h2>Linsgryta – så gör du den bäst</h2>$recipe',
          name: 'Linsgryta – så lyckas du',
        ).title,
        'Linsgryta',
      );
    });
  });

  group('a menu to choose from', () {
    const recipe =
        '<h3>Linsgryta</h3><div class="post-body">2 dl linser<br>'
        '1 gul lök<br>1 dl grädde<br>Gör så här:<br>Koka linserna.</div>';

    test('is not the recipe, and does not hide the post box', () {
      final html = recipePostHtml(
        '<html><head><title>Linsgryta</title></head><body>'
        '<select><option value="">Flytta till</option>'
        '<option value="https://blogg.example/ost">Ost</option></select>'
        '$recipe</body></html>',
      );

      expect(html, contains('2 dl linser'));
      expect(html, isNot(contains('Ost')));
    });

    test('goes from a page with no post box when it leads to pages', () {
      final html = _read(
        '<select><option value="">Välj sida</option>'
        '<option value="/ost">Ost</option></select>'
        '<select><option value="4">4 portioner</option></select>'
        '<h2>Linsgryta</h2><p>2 dl linser</p>',
      ).html;

      expect(html, isNot(contains('Ost')));
      expect(html, contains('4 portioner'));
    });
  });

  group('the post box', () {
    const list = '<p>2 dl linser</p><p>1 gul lök</p><p>4 dl vatten</p>';
    const method = '<p>Gör så här</p><p>Koka linserna i vattnet.</p>';
    const box = '<div class="entry-content">$list$method</div>';
    const named = '<title>Linsgryta - Matbloggen</title>$box';
    const around =
        '<div class="etiketter">Vardagsmat Soppor</div>'
        '<div class="profil">Jag heter Tora och odlar kål</div>'
        '<div class="svar">Så himla gott!</div>';

    String source(String body) =>
        '<html><head><title>Linsgryta - Matbloggen</title></head>'
        '<body>$body</body></html>';

    test('is all that is read, under its title', () {
      final page = _read('<h1>Linsgryta</h1>$box$around');

      expect(page.html, named);
      expect(page.title, 'Linsgryta');
    });

    for (final (what, body) in [
      ('two boxes hold a recipe', '$box$box'),
      ('an ingredient heading stands outside', '$box<h3>Ingredienser</h3>'),
      (
        'a row stands outside with no heading',
        '$box<div class="topping"><p>Topping</p><p>1 dl jordnötssmör</p></div>',
      ),
      (
        'another list heading stands outside',
        '$box<h3>Du behöver även</h3><p>Dadelsirap från Iran</p>',
      ),
      (
        'food with no amount stands outside',
        '$box<h3>Topping</h3><ul><li>Jordnötssmör</li></ul>',
      ),
      ('a counted row stands outside', '$box<ul><li>2 ägg</li></ul>'),
      (
        'a row with a linked food stands outside',
        '$box<ul><li>2 dl <a href="/j">jordnötssmör</a></li></ul>',
      ),
      (
        'a linked row stands outside',
        '$box<ul><li><a href="/agg">2 ägg</a></li></ul>',
      ),
      (
        'the box has no method',
        '<div class="entry-content">$list</div>$method',
      ),
    ]) {
      test('is not trusted when $what', () {
        final html = '<h1>Linsgryta</h1>$body$around';

        expect(_read(html).html, isNull);
        expect(recipePostHtml(source(html)), isNull);
      });
    }

    test('counts a method that starts on the heading line', () {
      const oneLine =
          '<div class="post-body">$list'
          '<p>Gör så här: Blanda allt i en gryta.</p></div>';

      expect(
        _read('<h1>Linsgryta</h1>$oneLine$around').html,
        '<title>Linsgryta - Matbloggen</title>$oneLine',
      );
    });

    test('is trusted when only a comment has a row', () {
      const comment =
          '<div class="comments"><p>Jag tog 2 dl grädde</p>'
          '<p>2 dl grädde</p></div>';

      expect(_read('<h1>Linsgryta</h1>$box$comment').html, named);
    });

    test('is trusted beside a link to a post that counts a food', () {
      const link = '<ul><li><a href="/p">6 sätt att koka potatis</a></li></ul>';

      expect(_read('<h1>Linsgryta</h1>$box$link').html, named);
    });

    test('is trusted beside linked labels that are foods', () {
      const labels =
          '<ul><li><a href="/e/choklad">Choklad</a></li>'
          '<li><a href="/e/lax">Lax</a></li></ul>'
          '<p>Etiketter: <a href="/e/kyckling">Kyckling</a>, '
          '<a href="/e/fisk">Fisk</a></p>';

      expect(_read('<h1>Linsgryta</h1>$box$labels').html, named);
    });

    test('is given with the title over it', () {
      expect(
        recipePostHtml(source('<h1>Linsgryta</h1>$box$around')),
        '<h1>Linsgryta</h1>$box',
      );
    });

    test('is not given when no heading names the dish', () {
      expect(_read('<h1>Välkommen</h1>$box$around').html, isNull);
      expect(recipePostHtml(source('<h1>Välkommen</h1>$box$around')), isNull);
    });

    test('the theme post title is the title when the name ends on it', () {
      final page = _read(
        '<h2 class="post-title">Linsgryta</h2><h3>Meny</h3>$list',
        name: 'Matbloggen: Linsgryta',
      );

      expect(page.title, 'Linsgryta');
    });
  });

  group('what a theme puts round the recipe', () {
    const list =
        '<h1>Linsgryta</h1><h3>Ingredienser</h3><ul><li>2 dl linser</li></ul>'
        '<h3>Gör så här</h3><p>Koka linserna.</p>';

    test('share buttons and category links go', () {
      final html = _read(
        '$list<div class="sharedaddy"><ul><li>Dela på Pinterest</li></ul></div>'
        '<span class="cat-links">i <a href="/c">Okategoriserade</a></span>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('Pinterest')));
      expect(html, isNot(contains('Okategoriserade')));
      expect(html, contains('2 dl linser'));
    });

    test('a window of cookies goes with its table of years', () {
      final html = _read(
        '$list<div class="cli-modal"><table><tr><td>_ga</td><td>2 years</td>'
        '</tr><tr><td>x</td><td>30 minutes</td></tr></table></div>',
      ).html;

      expect(html, isNotNull);
      expect(html, isNot(contains('_ga')));
    });

    test('a box under that name with a row in it stays', () {
      final html = _read(
        '<nav>Meny</nav>$list<div class="sharedaddy"><p>1 dl räkor</p></div>',
      ).html;

      expect(html, isNotNull);
      expect(html, contains('1 dl räkor'));
    });
  });

  group('a site whose menu and labels say "Ingredienser"', () {
    const menu =
        '<div class="overlay"><p>Sök på bloggen</p>'
        '<ul><li><a href="/i/">Ingredienser</a></li></ul></div>';
    const post =
        '<div class="top"><h1>Linsgryta</h1></div>'
        '<div class="entry-content"><h3>Ingredienser</h3>'
        '<ul><li>2 dl linser</li><li>1 gul lök</li><li>1 dl grädde</li></ul>'
        '<h3>Gör så här</h3><p>Koka linserna.</p></div>';
    String labels(String rel) =>
        '<footer><span>Ingredienser: <a href="/1/" $rel>Smör</a> • '
        '<a href="/2/" $rel>Lök</a></span></footer>';

    test('is read without the menu', () {
      final html = _read('$menu$post${labels('rel="tag"')}').html;

      expect(html, contains('2 dl linser'));
      expect(html, isNot(contains('Sök på bloggen')));
      expect(html, isNot(contains('Smör')));
    });

    test('loses the menu above a recipe in no box of its own', () {
      final html = _read(
        '$menu${post.replaceFirst('entry-content', 'text')}',
      ).html;

      expect(html, contains('2 dl linser'));
      expect(html, isNot(contains('Sök på bloggen')));
    });

    for (final row in [
      '2 dl <a href="/j/" rel="tag">jordnötssmör</a>',
      '½ dl <a href="/j/" rel="tag">jordnötssmör</a>',
      'en halv dl <a href="/j/" rel="tag">jordnötssmör</a>',
      'Lite <a href="/j/">jordnötssmör</a>',
      'Jordnötter <a href="/k/">Köp här</a>',
    ]) {
      test('keeps the row "$row" under and over the post', () {
        for (final page in [
          '$post<ul><li>$row</li></ul>',
          '<ul><li>$row</li></ul>$menu$post',
        ]) {
          expect(
            _read(page).html.toString(),
            anyOf('null', contains(RegExp('jordnöt', caseSensitive: false))),
          );
        }
      });
    }

    test('keeps foods outside the post that are no labels', () {
      expect(
        _read('$post${labels('')}').html.toString(),
        anyOf('null', contains('Smör')),
      );
      expect(
        _read('$post<footer>Ingredienser: Smör • Lök</footer>').html.toString(),
        anyOf('null', contains('Smör')),
      );
    });
  });
}
