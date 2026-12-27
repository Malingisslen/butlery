/// A line an OCR reader broke mid-sentence is rejoined; a line that is a row
/// of its own is not (BUT-2455).
library;

import 'dart:io';

import 'package:butlery/services/import/layout/line_reflow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('reflowWrappedLines', () {
    test('a numbered step naming ingredients is still rejoined', () {
      expect(
        reflowWrappedLines(
          '2. Hetta upp en panna med smör och olja och stek\n'
          'kycklingen tills den tar färg.',
        ),
        '2. Hetta upp en panna med smör och olja och stek '
        'kycklingen tills den tar färg.',
      );
    });

    group('a title after a step that read as numbered', () {
      // OCR made "Tid: ca 1 timme" into "1: ca 1 timme", which opens a step.
      test('stays on its own line when a new sentence follows it', () {
        const text =
            '1: ca 1 timme\n'
            'a och finriv potatisen. • Röt\n'
            'd sockret och äggen.\n'
            'Potatisefterrätter\n'
            'Blanda i saltet, citronskalet och keson.';
        expect(
          reflowWrappedLines(text).split('\n'),
          [
            '1: ca 1 timme a och finriv potatisen. • Röt d sockret och äggen.',
            'Potatisefterrätter',
            'Blanda i saltet, citronskalet och keson.',
          ],
        );
      });

      test('short finished sentences in one step stay one step', () {
        expect(
          reflowWrappedLines('1. Blanda allt.\nServera varmt.\nTa av värmen.'),
          '1. Blanda allt. Servera varmt. Ta av värmen.',
        );
      });

      test('a short capitalised last line of a step joins it', () {
        expect(
          reflowWrappedLines('1. Smält smöret.\nSmaklig måltid'),
          '1. Smält smöret. Smaklig måltid',
        );
      });

      test('a title of three words splits, one of four words joins', () {
        expect(
          reflowWrappedLines(
            '1. Smält smöret.\nGrön örtsås special\nBlanda allt väl.',
          ).split('\n'),
          ['1. Smält smöret.', 'Grön örtsås special', 'Blanda allt väl.'],
        );
        expect(
          reflowWrappedLines(
            '1. Smält smöret.\nTillsätt mjölet och rör\nBlanda allt väl.',
          ),
          '1. Smält smöret. Tillsätt mjölet och rör Blanda allt väl.',
        );
      });

      test('a capital that only opens a wrapped sentence still joins', () {
        const text =
            '1. Smält smöret.\n'
            'Tillsätt mjölet\n'
            'och rör om.';
        expect(
          reflowWrappedLines(text),
          '1. Smält smöret. Tillsätt mjölet och rör om.',
        );
      });
    });

    group('inside a numbered step', () {
      const method = [
        'Gör såhär',
        '1. Skär kycklingen i tärningar och krydda med de',
        'angivna kryddorna. Finhacka schalottenlök och',
        'vitlök och riv parmesan. Smält ner',
        'buljongtärningarna i hett vatten.',
        '',
        '2. Hetta upp en panna med smör och olja och stek',
        'kycklingen tills den tar färg. Tillsätt schalottenlök',
        'och vitlök och stek ihop i ca 1min. Häll i',
        'buljongvattnet och koka upp.',
        '',
        '3. Blanda i creme fraiche och tillsätt resterande',
        'ingredienser. Låt småkoka på svag värme i ca 2min.',
        'Om det behövs kan du smaka av med kryddorna',
        'som du använde till kycklingen. Servera med ris,',
        'potatis eller pasta! mindre',
        'För 6 dagar sedan',
      ];

      test('a capital after a full stop keeps the step whole', () {
        final out = reflowWrappedLines(method.join('\n')).split('\n');
        expect(
          out,
          contains(
            '3. Blanda i creme fraiche och tillsätt resterande ingredienser. '
            'Låt småkoka på svag värme i ca 2min. Om det behövs kan du smaka av '
            'med kryddorna som du använde till kycklingen. Servera med ris, '
            'potatis eller pasta! mindre',
          ),
        );
        expect(out.where((l) => l.startsWith('1. ')), hasLength(1));
        expect(out.where((l) => l.startsWith('2. ')), hasLength(1));
        expect(out.last, 'För 6 dagar sedan');
      });

      test('the next number, a blank line and a heading end the step', () {
        final out = reflowWrappedLines(
          '1. Blanda allt.\n2. Grädda i ugnen.\nServera varmt.\n\nTips\n'
          '3. Vila.\nIngredienser\n2 dl mjölk',
        ).split('\n');
        expect(out.first, '1. Blanda allt.');
        expect(out[1], '2. Grädda i ugnen. Servera varmt.');
        expect(out, contains('Ingredienser'));
        expect(out, contains('2 dl mjölk'));
      });

      test('prose without a number keeps its sentences apart', () {
        const prose = 'Blanda allt.\nGrädda i ugnen.\nServera varmt.';
        expect(reflowWrappedLines(prose), prose);
      });

      test('a second pass changes nothing', () {
        final once = reflowWrappedLines(method.join('\n'));
        expect(reflowWrappedLines(once), once);
      });
    });

    // BUT-2455: a step that names ingredients still reads as a step.
    test('a step naming ingredients is rejoined across its wrap', () {
      expect(
        reflowWrappedLines(
          'Blanda ingredienserna till biffarna, hacka de\n'
          'soltorkade tomaterna väl.',
        ),
        'Blanda ingredienserna till biffarna, hacka de soltorkade tomaterna väl.',
      );
      expect(
        reflowWrappedLines(
          'Gratinera på 225 grader i ca 20 min. Efter ca 10 min\n'
          'lägg på mozzarella, tomat och basilika.',
        ),
        'Gratinera på 225 grader i ca 20 min. Efter ca 10 min '
        'lägg på mozzarella, tomat och basilika.',
      );
    });

    test('a post date is never joined onto a step', () {
      expect(
        reflowWrappedLines('1. Servera med ris och\n26 juli'),
        '1. Servera med ris och\n26 juli',
      );
    });

    test('a decimal quantity is not a step number', () {
      expect(reflowWrappedLines('1.5 dl grädde\nsalt'), '1.5 dl grädde\nsalt');
    });

    test('a step broken after a dangling word is rejoined', () {
      expect(
        reflowWrappedLines(
          '1. Smält smöret och häll i\nmjölken. Värm till 37 grader.',
        ),
        '1. Smält smöret och häll i mjölken. Värm till 37 grader.',
      );
    });

    test('a short line ending on a dangling word is rejoined', () {
      expect(
        reflowWrappedLines('häll i\nmjölken och rör om.'),
        'häll i mjölken och rör om.',
      );
    });

    test('a step broken mid-prose is rejoined', () {
      expect(
        reflowWrappedLines(
          '2. Smula jästen i en bunke\noch häll över degvätskan.',
        ),
        '2. Smula jästen i en bunke och häll över degvätskan.',
      );
    });

    test('a hyphenated word is mended', () {
      expect(
        reflowWrappedLines('2 tsk stött kar-\ndamumma'),
        '2 tsk stött kardamumma',
      );
      expect(
        reflowWrappedLines(
          '3. Tillsätt resten av ingre-\ndienserna och knåda degen\ni 10 minuter.',
        ),
        '3. Tillsätt resten av ingredienserna och knåda degen i 10 minuter.',
      );
    });

    test('a hyphen before och, eller or samt stays', () {
      expect(
        reflowWrappedLines('Potatis-\noch purjolökssoppa'),
        'Potatis- och purjolökssoppa',
      );
    });

    test('a two-word step opening joins its prose continuation', () {
      expect(
        reflowWrappedLines('Smält ner\nsmöret i en kastrull på medelvärme.'),
        'Smält ner smöret i en kastrull på medelvärme.',
      );
    });

    test('a spice row that ends in a comma takes its last item', () {
      expect(
        reflowWrappedLines('Salt, peppar, paprika,\nkycklingkrydda'),
        'Salt, peppar, paprika, kycklingkrydda',
      );
    });

    test('a quantity row never takes the row after it', () {
      const text = '1 tsk salt\nvatten';
      expect(reflowWrappedLines(text), text);
    });

    test('a one-word heading never takes a bare ingredient', () {
      const text = 'Deg\nsalt\n50 g jäst';
      expect(reflowWrappedLines(text), text);
    });

    test('nothing joins into a numbered step, a bullet or a heading', () {
      const text =
          'Rör om och låt sjuda\n2. Häll i grädden\n- en nypa salt\nFyllning\nServera med\ningredienser:\nRör om och låt sjuda\n2 dl grädde';
      expect(reflowWrappedLines(text), text);
    });

    test('a lowercase step number or quantity row is a line of its own', () {
      const text =
          'Rör om och låt sjuda\nsteg 2 koka upp\n\nRör om och låt sjuda\nca 2 dl grädde';
      expect(reflowWrappedLines(text), text);
    });

    test('a heading never takes the prose under it', () {
      const text = 'Gör så här\nsmält smöret i en kastrull';
      expect(reflowWrappedLines(text), text);
    });

    test('a lowercase prose line takes a short continuation', () {
      expect(
        reflowWrappedLines('värm mjölken till fingervarmt\noch häll över.'),
        'värm mjölken till fingervarmt och häll över.',
      );
    });

    test('nothing joins across a blank line', () {
      const text = 'Servera med\n\nris';
      expect(reflowWrappedLines(text), text);
    });

    test('a sentence that ended stays ended', () {
      const text = 'Låt jäsa 30 minuter.\nkavla ut degen';
      expect(reflowWrappedLines(text), text);
    });

    test('a reader capitalising a wrapped line does not end the sentence', () {
      expect(
        reflowWrappedLines(
          'Blanda ingredienserna till biffarna, hacka de\n'
          'Soltorkade tomaterna väl. Forma till biffar.',
        ),
        'Blanda ingredienserna till biffarna, hacka de '
        'Soltorkade tomaterna väl. Forma till biffar.',
      );
    });

    test(
      'a heading, a row or a post date after a dangling word stays apart',
      () {
        const heading = 'Biffar med\nSå gör du:';
        expect(reflowWrappedLines(heading), heading);
        const row = '2 dl grädde och\nSalt och peppar efter smak';
        expect(reflowWrappedLines(row), row);
        const footer = 'Servera med ris och\nFör 6 dagar sedan';
        expect(reflowWrappedLines(footer), footer);
      },
    );

    test('a continuation that opens with a capital is a line of its own', () {
      const text = 'Purjolök innehåller mycket\nC-vitamin och fibrer.';
      expect(reflowWrappedLines(text), text);
    });

    test('a two-word numbered step joins its prose continuation', () {
      expect(
        reflowWrappedLines('2. Vänta\ntills degen har jäst klart.'),
        '2. Vänta tills degen har jäst klart.',
      );
      expect(
        reflowWrappedLines('3) Grädda\ni ugnen tills den är gyllene.'),
        '3) Grädda i ugnen tills den är gyllene.',
      );
    });

    test('is idempotent over every gold text in the import gate', () {
      final files = [
        for (final dir in ['test/import_gate/text', 'test/import_gate/stokig'])
          ...Directory(dir).listSync().whereType<File>().where(
            (f) => f.path.endsWith('.txt'),
          ),
      ];
      expect(files, isNotEmpty);
      for (final file in files) {
        final once = reflowWrappedLines(file.readAsStringSync());
        expect(reflowWrappedLines(once), once, reason: file.path);
      }
    });

    test('CRLF and lone CR line breaks reflow like LF', () {
      const lf =
          '2. Hetta upp en panna med smör och olja och stek\n'
          'kycklingen tills den tar färg.\n'
          '50 g jäst';
      final expected = reflowWrappedLines(lf);
      expect(expected, contains('stek kycklingen'));
      expect(reflowWrappedLines(lf.replaceAll('\n', '\r\n')), expected);
      expect(reflowWrappedLines(lf.replaceAll('\n', '\r')), expected);
    });

    test('every gold text reflows the same with CRLF as with LF', () {
      final files = [
        for (final dir in ['test/import_gate/text', 'test/import_gate/stokig'])
          ...Directory(dir).listSync().whereType<File>().where(
            (f) => f.path.endsWith('.txt'),
          ),
      ];
      for (final file in files) {
        final lf = file.readAsStringSync().replaceAll('\r\n', '\n');
        expect(
          reflowWrappedLines(lf.replaceAll('\n', '\r\n')),
          reflowWrappedLines(lf),
          reason: file.path,
        );
      }
    });

    test(
      'the kanelbullar page keeps its ingredient rows and joins its steps',
      () {
        final text = File(
          Directory('test/import_gate/stokig')
              .listSync()
              .map((f) => f.path)
              .firstWhere((p) => p.contains('03') && p.endsWith('.txt')),
        ).readAsStringSync();
        final out = reflowWrappedLines(text).split('\n');
        expect(out, contains('2 tsk stött kardamumma'));
        expect(out, contains('50 g jäst'));
        expect(out, contains('1 dl socker'));
        expect(out, contains('Fyllning'));
        expect(
          out,
          contains('1. Smält smöret och häll i mjölken. Värm till 37 grader.'),
        );
        expect(
          out,
          contains(
            '4. Låt jäsa 30 minuter. Kavla ut och bred på fyllningen. '
            'Grädda i 250 grader 5-6 min.',
          ),
        );
        expect(out, contains('FOTO: ANNA SVENSSON'));
      },
    );
  });

  test('a bulleted tip that stops on "eller" takes its last words', () {
    const page =
        '• testa topping som honungsrostade nötter eller\n'
        'riven choklad';
    expect(
      reflowWrappedLines(page),
      '• testa topping som honungsrostade nötter eller riven choklad',
    );
  });

  group('a wrapped ingredient row is put together', () {
    for (final (a, b) in [
      ('4 stora tortillas av vete eller', 'majs'),
      ('2 msk ströbröd av', 'vete'),
      ('1 dl fil med', 'hög fetthalt'),
      ('2 dl bär samt', 'lite socker'),
      ('1 msk olja från', 'rapsfrön'),
      ('2 dl buljong utan', 'tillsatt salt'),
      ('2 dl vegetabilisk olja', 'till fritering'),
      ('1 msk hackad persilja', 'till servering'),
      ('4 dl buljong (tärning', 'och vatten)'),
      ('2 dl grädde', 'eller havregrädde'),
    ]) {
      test('"$a" takes "$b"', () {
        expect(reflowWrappedLines('$a\n$b'), '$a $b');
      });
    }

    test('a second choice with its own amount stays a row', () {
      const rows = '2 dl grädde\neller 2 dl crème fraiche';
      expect(reflowWrappedLines(rows), rows);
    });
  });

  group('joinBrokenSteps', () {
    test('joins a step broken in the middle of a sentence', () {
      expect(
        joinBrokenSteps('Smält smöret. Blanda ner\nsockret och rör om.'),
        'Smält smöret. Blanda ner sockret och rör om.',
      );
    });

    for (final (what, text) in [
      ('ingredient rows', '2 dl röda linser\nsalt och peppar'),
      ('a finished sentence', 'Koka upp mjölken i grytan.\nsedan vilar den.'),
      ('an amount row', 'Rör ner mjölet och\nca 2 dl vatten'),
    ]) {
      test('leaves $what alone', () {
        expect(joinBrokenSteps(text), text);
      });
    }
  });

  group('a sentence cut before a time or its last words', () {
    test('a time that ends the sentence joins it', () {
      expect(
        reflowWrappedLines('Vispa smeten i\n3 minuter och låt den vila.'),
        'Vispa smeten i 3 minuter och låt den vila.',
      );
    });

    test('a time on a line of its own is left', () {
      const text = 'Vispa smeten ordentligt\n30 min';
      expect(reflowWrappedLines(text), text);
    });

    test('the last words join in lower case', () {
      expect(
        reflowWrappedLines(
          'Smula jästen. Värm mjölken till 37 grader och häll den\n'
          'Över jästen.',
        ),
        'Smula jästen. Värm mjölken till 37 grader och häll den över jästen.',
      );
    });

    test('a second reading changes nothing', () {
      for (final text in [
        'Vispa smeten i\n3 minuter och låt den vila.',
        'Vispa smeten ordentligt\n30 min',
        'Smula jästen. Värm mjölken till 37 grader och häll den\nÖver jästen.',
      ]) {
        final once = reflowWrappedLines(text);
        expect(reflowWrappedLines(once), once);
      }
    });
  });

  test('a verb the step rules do not score still runs on into its time', () {
    const text = 'Knåda degen i\n10 minuter och låt den jäsa.';
    expect(
      reflowWrappedLines(text),
      'Knåda degen i 10 minuter och låt den jäsa.',
    );
  });

  test('letters a reader glued or misread are put right', () {
    for (final (read, meant) in [
      ('Knåda degeni 10 minuter.', 'Knåda degen i 10 minuter.'),
      ('Lägg fiskeni en form.', 'Lägg fisken i en form.'),
      ('Baka fiskeni\n20 minuter.', 'Baka fisken i 20 minuter.'),
      ('Servera sâsen till.', 'Servera såsen till.'),
    ]) {
      expect(reflowWrappedLines(read), meant);
    }
  });

  test('real words that end on i or have a circumflex stay', () {
    for (final text in [
      'Koka spaghetti 8 minuter.',
      '100 g pâté',
      '1 gâteau',
      '1 påse mâche',
      'Hacka zucchini en stund.',
    ]) {
      expect(reflowWrappedLines(text), text);
    }
  });
}
