import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/utils/recipe_scraper.dart';

/// A page whose JSON-LD says [data] and whose visible text is [body].
String _page(Map<String, Object?> data, [String body = '']) =>
    '<html><head><script type="application/ld+json">'
    '${jsonEncode({'@type': 'Recipe', 'name': 'Linsgryta', ...data})}'
    '</script></head><body>$body</body></html>';

Map<String, dynamic> _read(String html) => extractRecipeFromHtml(html)!;

List<String> _steps(Object? instructions, [String body = '']) => _texts(
  _read(_page({'recipeInstructions': instructions}, body)),
);

/// One step alone stays a string, several are a list.
List<String> _texts(Map<String, dynamic> data) {
  final value = data['recipeInstructions'];
  return value is String ? [value] : recipeInstructionTexts(value);
}

String _row(String written, String body) =>
    (_read(
                  _page({
                    'recipeIngredient': [written],
                  }, body),
                )['recipeIngredient']
                as List)
            .single
        as String;

void main() {
  test('unescaped quotes in a tag inside a string do not cost the recipe', () {
    const html =
        '<html><head><script type="application/ld+json">'
        '{"@type": "Recipe", "name": "Linsgryta", '
        '"recipeIngredient": ["2 dl röda linser"], '
        '"recipeInstructions": "Koka <a href="/linser">linserna</a> mjuka."}'
        '</script></head><body></body></html>';

    final data = _read(html);

    expect(data['name'], 'Linsgryta');
    expect(data['recipeIngredient'], ['2 dl röda linser']);
    expect(_texts(data), ['Koka linserna mjuka.']);
  });

  group('rows that lost their amounts', () {
    const names = ['mjölk', 'ägg', 'salt', 'socker', 'socker'];
    String box(String amount, String name) =>
        '<div class="row"><div>$amount</div> <div>$name</div></div>';
    List<Object?> rows(List<String> written, String body) =>
        _read(_page({'recipeIngredient': written}, body))['recipeIngredient']
            as List;

    test('get them from their own boxes on the page', () {
      final body = [
        box('1 ½ dl', 'mjölk'),
        box('2', 'ägg'),
        box('', 'salt'),
        box('2-3 msk', 'socker'),
        '<h3>Glasyr</h3>',
        '<ul><li><b>1</b><i>dl</i><span>socker</span></li></ul>',
      ].join();

      expect(rows(names, body), [
        '1 ½ dl mjölk',
        '2 ägg',
        'salt',
        '2-3 msk socker',
        '1 dl socker',
      ]);
    });

    test('stay as they are when one row is not found', () {
      final body = [
        box('1 dl', 'mjölk'),
        box('2', 'ägg'),
        box('1 dl', 'socker'),
        box('2 dl', 'socker'),
      ].join();

      expect(rows(names, body), names);
    });

    test('stay as they are when the words beside one are no amount', () {
      final body = [
        box('1 dl', 'mjölk'),
        box('Byt ut', 'ägg'),
        box('2 dl', 'socker'),
      ].join();

      expect(rows(['mjölk', 'ägg', 'socker'], body), [
        'mjölk',
        'ägg',
        'socker',
      ]);
    });

    test('do not get the numbers of the list', () {
      final body = [
        for (final (i, name) in ['mjölk', 'ägg', 'socker'].indexed)
          '<li><span>${i + 1}</span><span>$name</span></li>',
      ].join();

      expect(rows(['mjölk', 'ägg', 'socker'], body), [
        'mjölk',
        'ägg',
        'socker',
      ]);
    });

    test('get them one by one when the same food stands twice in a row', () {
      String nested(String amount) =>
          '<div><b>$amount</b>'
          '<div><div><div></div><div>socker</div></div></div></div>';
      final body = '${nested('1 dl')}${nested('2 msk')}${box('1', 'ägg')}';

      expect(rows(['socker', 'socker', 'ägg'], body), [
        '1 dl socker',
        '2 msk socker',
        '1 ägg',
      ]);
    });

    test('are not touched when some row already has its amount', () {
      final body = [
        box('4 dl', '2 dl mjölk'),
        box('2', 'ägg'),
        box('1 dl', 'socker'),
      ].join();

      expect(rows(['2 dl mjölk', 'ägg', 'socker'], body), [
        '2 dl mjölk',
        'ägg',
        'socker',
      ]);
    });
  });

  group('rows that end on their part', () {
    List<Object?> rows(List<String> written) =>
        _read(_page({'recipeIngredient': written}))['recipeIngredient'] as List;

    test('get the part over them, and one name for each unit', () {
      expect(
        rows([
          '1.5 deciliter (dl) socker - (Kaka)',
          '2 ägg - (Kaka)',
          '150 gram (g) smör - och mer till formen, (Kaka)',
          '2 deciliter (dl) grädde - (Vaniljsås)',
          '3 äggulor - (Vaniljsås)',
        ]),
        [
          'Kaka:',
          '1.5 dl socker',
          '2 ägg',
          '150 g smör - och mer till formen',
          'Vaniljsås:',
          '2 dl grädde',
          '3 äggulor',
        ],
      );
    });

    test('are left alone when one row names no part', () {
      const written = ['1 dl socker - (Kaka)', '2 ägg - (Kaka)', 'salt'];
      expect(rows(written), written);
    });

    test('are left alone when all say the same of the food', () {
      const written = [
        '2 dl mjölk - (Laktosfri)',
        '1 dl grädde - (Laktosfri)',
        '1 msk smör - (Laktosfri)',
      ];
      expect(rows(written), written);
    });

    test('are left alone when the words are a remark on each row', () {
      const written = [
        '2 ägg - (Ekologiska)',
        '1 dl mjölk - (Laktosfri)',
        '1 msk smör - (Osaltat)',
      ];
      expect(rows(written), written);
    });

    test('a unit in brackets that says something else stays', () {
      expect(rows(['1 liter (kall) mjölk']), ['1 liter (kall) mjölk']);
    });
  });

  group('a method written with stars', () {
    test('loses the stars and the headings', () {
      expect(
        _steps([
          {'@type': 'HowToStep', 'text': 'Gör så här:  '},
          {'@type': 'HowToStep', 'text': '**Såsen**'},
          {'@type': 'HowToStep', 'text': 'Vispa **länge** på låg värme.'},
          {'@type': 'HowToStep', 'text': '*Servera genast.*'},
          {'@type': 'HowToStep', 'text': '**Rör hela tiden.**'},
          {'@type': 'HowToStep', 'text': '**Tillsätt jordnötterna**'},
        ]),
        [
          'Vispa länge på låg värme.',
          'Servera genast.',
          'Rör hela tiden.',
          'Tillsätt jordnötterna',
        ],
      );
    });

    test('a lone star is text', () {
      expect(_steps(['Smöra en form på 20*30*5 cm.', 'Servera*.']), [
        'Smöra en form på 20*30*5 cm.',
        'Servera*.',
      ]);
    });
  });

  group('markup in the method', () {
    test('a list becomes one step per item, without heading and links', () {
      expect(
        _steps(
          '<ol><li>Hacka <b>löken</b>.</li><li>Fräs den mjuk.</li></ol>'
          '<h3>Fler grytor</h3>'
          '<p><a href="/bongryta">Böngryta med chili</a></p>',
        ),
        ['Hacka löken.', 'Fräs den mjuk.'],
      );
    });

    test('a paragraph after the list that is no link is kept', () {
      expect(
        _steps(
          '<ol><li>Fräs löken.</li></ol><p>Servera grytan med bröd.</p>',
        ),
        ['Fräs löken.', 'Servera grytan med bröd.'],
      );
    });

    test('line breaks written <br/> part the steps', () {
      expect(_steps('Hacka löken.<br/>Fräs den mjuk.'), [
        'Hacka löken.',
        'Fräs den mjuk.',
      ]);
    });

    test('a heading that is a sentence or long is kept as a step', () {
      expect(
        _steps(
          '<h2>Koka riset mjukt.</h2>'
          '<h2>Rör sedan ner alla linserna i den stora grytan</h2>'
          '<p>Servera.</p>',
        ),
        [
          'Koka riset mjukt.',
          'Rör sedan ner alla linserna i den stora grytan',
          'Servera.',
        ],
      );
    });

    test('the steps inside a HowToSection lose their tags', () {
      expect(
        _steps([
          {
            '@type': 'HowToSection',
            'name': 'Sås',
            'itemListElement': [
              {'@type': 'HowToStep', 'text': 'Vispa <b>grädden</b>.'},
              {'@type': 'HowToStep', 'text': 'Rör ner löken.'},
            ],
          },
        ]),
        ['Vispa grädden.', 'Rör ner löken.'],
      );
    });

    test('a row loses its tags but not the space they stood for', () {
      expect(_row('<b>2 dl</b> mjölk', ''), '2 dl mjölk');
      expect(_row('<div>2 dl</div><div>mjölk</div>', ''), '2 dl mjölk');
      expect(_row('2 dl mjölk<br/>1 dl nötter', ''), '2 dl mjölk 1 dl nötter');
    });

    test('a HowToStep with inline tags reads as plain text', () {
      expect(
        _steps([
          {
            '@type': 'HowToStep',
            'text': 'Vispa <strong>grädden</strong> hårt.',
          },
          {'@type': 'HowToStep', 'text': 'Vänd ner bären.'},
        ]),
        ['Vispa grädden hårt.', 'Vänd ner bären.'],
      );
    });

    test('entity-encoded tags are read as tags', () {
      expect(
        _steps(
          '&lt;ol&gt;&lt;li&gt;Koka riset.&lt;/li&gt;'
          '&lt;li&gt;Stek tofun.&lt;/li&gt;&lt;/ol&gt;',
        ),
        ['Koka riset.', 'Stek tofun.'],
      );
    });
  });

  group('words written together', () {
    test('take their space from the page\'s visible text', () {
      expect(
        _row('1 rödpaprika', '<ul><li>1 röd paprika</li></ul>'),
        '1 röd paprika',
      );
      expect(
        _row(
          '1 citrontill servering',
          '<ul><li><span>1 citron</span> till servering</li></ul>',
        ),
        '1 citron till servering',
      );
    });

    test('take their space in the steps too', () {
      expect(
        _steps(
          'Hacka den rödapaprikan.',
          '<p>Hacka den röda paprikan.</p>',
        ),
        ['Hacka den röda paprikan.'],
      );
    });

    test('stay when the page also shows them as written', () {
      expect(
        _row(
          '1 rödpaprika',
          '<ul><li>1 rödpaprika</li></ul><p>1 röd paprika</p>',
        ),
        '1 rödpaprika',
      );
    });

    test('stay when the page spells them two ways', () {
      expect(
        _row('2 rödapaprikor', '<p>2 röda paprikor</p><p>2 röd apaprikor</p>'),
        '2 rödapaprikor',
      );
    });

    test('stay when the page only has fewer spaces', () {
      expect(_row('1 röd paprika', '<li>1 rödpaprika</li>'), '1 röd paprika');
    });

    test('stay when the characters differ', () {
      expect(_row('1 rödpaprika', '<li>1 gul paprika</li>'), '1 rödpaprika');
    });

    test('never add or drop an ingredient row', () {
      const rows = ['1 rödpaprika', '2 dl grädde', '1 krm salt'];
      final data = _read(
        _page(
          {'recipeIngredient': rows},
          '<ul><li>1 röd paprika</li><li>3 ägg</li></ul>',
        ),
      );

      expect(data['recipeIngredient'], [
        '1 röd paprika',
        '2 dl grädde',
        '1 krm salt',
      ]);
    });
  });

  group('a cut-off method', () {
    const first = 'Skala och hacka löken fint på en skärbräda.';
    const second = 'Fräs den mjuk i smör i en stor gryta.';
    const third = 'Häll på buljongen och koka i tjugo minuter.';
    const cut = 'Skala och hacka löken fint på en skärbräda. Fräs den...';

    test('is replaced by the page\'s paragraphs and those after them', () {
      expect(
        _steps(cut, '<div><p>$first</p><p>$second</p><p>$third</p></div>'),
        [first, second, third],
      );
    });

    test('is replaced by the page\'s list', () {
      expect(
        _steps(
          cut,
          '<ol><li>$first</li><li>$second</li><li>$third</li></ol>',
        ),
        [first, second, third],
      );
    });

    test('does not take in what the page says after the method', () {
      expect(
        _steps(
          cut,
          '<div><p>$first</p><p>$second</p><p>$third</p>'
          '<p>Följ mig på Instagram!</p></div>',
        ),
        [first, second, third],
      );
    });

    test('keeps a step with a link in it or an exclamation mark', () {
      expect(
        _steps(
          cut,
          '<p>$first</p><p>$second</p><p>Häll i <a href="/b">buljongen</a>.</p>'
          '<p>Rör så att det inte bränns!</p><p><a href="/m">Fler rätter</a></p>'
          '<p>Servera med bröd.</p>',
        ),
        [
          first,
          second,
          'Häll i buljongen.',
          'Rör så att det inte bränns!',
          'Servera med bröd.',
        ],
      );
    });

    test('keeps steps that do not open on what to do', () {
      const later = 'När löken mjuknat är det dags för buljongen.';
      const last = 'Under tiden kokar riset.';

      expect(
        _steps(cut, '<p>$first</p><p>$second</p><p>$later</p><p>$last</p>'),
        [first, second, later, last],
      );
    });

    test('goes on by the page\'s own numbers', () {
      expect(
        _steps(
          cut,
          '<p>1. $first</p><p>2. $second</p><p>3. Under tiden vilar degen.</p>'
          '<p>Tack för att du läser!</p>',
        ),
        ['1. $first', '2. $second', '3. Under tiden vilar degen.'],
      );
    });

    test('stays when the page\'s own text is cut the same way', () {
      expect(_steps(cut, '<div><p>$cut</p></div>'), [cut]);
    });

    test('stays when nothing on the page begins that way', () {
      expect(_steps(cut, '<div><p>$third</p></div>'), [cut]);
    });
  });

  test('a description the template never filled in is none', () {
    Object? said(String text) =>
        _read(_page({'@type': 'Recipe', 'description': text}))['description'];

    expect(said('recipe_description'), isNull);
    expect(said('Gott'), 'Gott');
  });

  group('rows the data leaves without amounts', () {
    const names = 'gresk yoghurt, hvitløk, kikerter, vann';
    const table =
        '<h3>Ingredienser</h3><table>'
        '<tr><td><span>5</span></td><td>kyllingfileter</td></tr>'
        '<tr><td>3 fedd</td><td>hvitløk</td></tr>'
        '<tr><td></td><td>salt</td></tr>'
        '<tr><td>1 dl</td><td>vann</td></tr></table>';
    const method = '<h3>Slik gjør du</h3><p>Stek kyllingen.</p>';
    Object? rows(Object own, [String body = '']) => _read(
      _page({'@type': 'Recipe', 'recipeIngredient': own}, body),
    )['recipeIngredient'];

    test('are read from the page', () {
      const inTable = 'kyllingfileter, hvitløk, salt, vann';
      expect(rows(inTable, '$table$method'), [
        '5 kyllingfileter',
        '3 fedd hvitløk',
        'salt',
        '1 dl vann',
      ]);
      expect(rows([inTable], '$table$method'), hasLength(4));
    });

    test('keep what only the data names', () {
      expect(
        rows(
          'kyllingfileter, hvitløk, egg, sesamolje',
          '${table.replaceFirst('salt', 'eggplant')}$method',
        ),
        containsAllInOrder(['5 kyllingfileter', 'egg', 'sesamolje']),
      );
    });

    test('keep the lines of a cell apart', () {
      expect(
        rows(names, '${table.replaceFirst('salt', 'melk<br>egg')}$method'),
        contains('melk egg'),
      );
    });

    test('are one per name when the page shows none, or more than a table', () {
      const apart = ['gresk yoghurt', 'hvitløk', 'kikerter', 'vann'];
      expect(rows(names), apart);
      expect(rows(names, '$table<p>2 dl grädde</p>$method'), apart);
      expect(rows(names, '$table<p>Jordnötter</p>$method'), apart);
    });

    test('are not read from a table that is no list of amounts', () {
      const apart = ['gresk yoghurt', 'hvitløk', 'kikerter', 'vann'];
      const few =
          '<h3>Ingredienser</h3><table>'
          '<tr><td>1 dl</td><td>vann</td></tr>'
          '<tr><td>2</td><td>egg</td></tr></table>';
      const mostlyText =
          '<h3>Ingredienser</h3><table>'
          '<tr><td>1 dl</td><td>vann</td></tr>'
          '<tr><td>2</td><td>egg</td></tr><tr><td>3</td><td>løk</td></tr>'
          '<tr><td>Til</td></tr><tr><td>hele</td></tr>'
          '<tr><td>familien</td></tr><tr><td>God middag</td></tr></table>';

      expect(rows(names, '$few$method'), apart);
      expect(rows(names, '$mostlyText$method'), apart);
    });

    test('stay one per line where the text has lines', () {
      const own = 'lök, hackad, rå\nsalt, peppar, chili';
      expect(rows(own, '$table$method'), own);
    });

    test('stay as they are with an amount or as one food', () {
      for (final own in [
        '2 dl vann, salt, lök, kikerter',
        'lök, hackad, rå',
        'lök (gul, röd, vit), salt, peppar',
      ]) {
        expect(rows(own, '$table$method'), own);
      }
    });
  });

  test('"– 4-6 porsjoner" over the list states the servings', () {
    Object? servings(String line) => _read(
      _page({
        '@type': 'Recipe',
        'recipeIngredient': ['1 kg kyllinglår'],
      }, '<h2>$line</h2><ul><li>1 kg kyllinglår</li></ul>'),
    )['recipeYield'];

    expect(servings('Kyllinggryte – 4-6 porsjoner'), contains('4-6'));
    expect(servings('Slik lagde jeg 4 porsjoner i går'), isNull);
  });
}
