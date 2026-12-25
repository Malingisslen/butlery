/// A phone screenshot's own lines stay out of the recipe, and two
/// screenshots of one scrolled post become one text without the lines they
/// share (BUT-2455).
library;

import 'package:butlery/services/import/layout/page_reflow.dart';
import 'package:butlery/services/ocr/text_layout.dart';
import 'package:flutter_test/flutter_test.dart';

OcrLine line(String text) => OcrLine(
  text: text,
  box: LayoutBox(left: 0, top: 0, width: text.length * 18, height: 20),
);

PageLayout layoutOf(String text) =>
    PageLayout(lines: text.split('\n').map(line).toList());

const post = '''
matglad.anna
Krämig kycklinggryta med timjan
Ingredienser
500 g kycklingfilé
2 dl grädde
Gör så här
Skär kycklingen i bitar och stek den gyllene i smör.
Häll i grädden och låt sjuda i tio minuter.
Smaka av med salt och peppar innan servering.
Servera med ris och en sallad.''';

void main() {
  final lines = post.split('\n');

  group('stripScreenChrome', () {
    // BUT-2455: an Instagram screenshot's status bar reads as the clock and
    // a warning triangle ("20:43 A"), and its handle sits in front of a
    // caption that opens with a capital.
    test('a clock with its icons and the handle before a caption go', () {
      final page = stripScreenChrome(
        PageText(
          '20:43 A\nGillas av mammansmat och andra\n'
          'matmodig Medelhavsbiffar med soltorkade\n'
          '${lines.skip(2).join('\n')}',
        ),
      );
      expect(page.text, startsWith('Medelhavsbiffar med soltorkade'));
    });

    test('a dot-decimal row with a bare unit is not the clock', () {
      final page = stripScreenChrome(PageText('2.25 kg\npotatis\n$post'));
      expect(page.text, startsWith('2.25 kg'));
    });

    test('a dated post closes the caption like a post age', () {
      final page = stripScreenChrome(PageText('10:55\n$post\n26 juli'));
      expect(page.text, endsWith('Servera med ris och en sallad.'));
    });

    test('the clock and its icon row go', () {
      final page = stripScreenChrome(PageText('10:55\nd 5 g ll 66\n$post'));
      expect(page.text, startsWith('Krämig kycklinggryta'));
    });

    test('an icon row only goes beside a clock', () {
      final page = stripScreenChrome(PageText('d 5 g ll 66\n$post'));
      expect(page.text, startsWith('d 5 g ll 66'));
    });

    test('a quantity row at the top stays', () {
      final page = stripScreenChrome(PageText('10:55\n2 st ägg\n$post'));
      expect(page.lines.first, '2 st ägg');
    });

    test('a clock on line five is the recipe', () {
      final page = stripScreenChrome(
        PageText('Deg\n1 dl vatten\n2 dl mjöl\nSalt\n1:30\nJäs.'),
      );
      expect(page.lines, contains('1:30'));
    });

    test('social lines at the edges go, the handle only at the top', () {
      final page = stripScreenChrome(
        PageText(
          '$post\n… mer\nGillas av anna_k och 12 andra\nFör 6 dagar sedan\nFöljer',
        ),
      );
      expect(page.text, startsWith('Krämig kycklinggryta'));
      expect(page.text, endsWith('Servera med ris och en sallad.'));
    });

    test('a social line in the middle of the page stays', () {
      const text =
          'Deg\n1 dl vatten\n2 dl mjöl\nSalt\nFör 6 dagar sedan\nJäs i en timme.\nKnåda.\nBaka.\nServera.';
      expect(stripScreenChrome(PageText(text)).text, text);
    });

    test('a bare lowercase ingredient at the top of a cookbook page stays', () {
      const text = 'Pannkakor\n3 dl mjöl\nsalt\nvatten\nVispa ihop allt.';
      expect(stripScreenChrome(PageText(text)).text, text);
    });

    test('the handle goes when the page also shows social chrome', () {
      final page = stripScreenChrome(PageText('$post\nFör 6 dagar sedan'));
      expect(page.text, startsWith('Krämig kycklinggryta'));
    });

    test('social chrome in the first lines goes', () {
      final page = stripScreenChrome(
        PageText('matglad.anna\nFöljer\n${lines.skip(1).join('\n')}'),
      );
      expect(page.text, startsWith('Krämig kycklinggryta'));
    });

    test('a handle-shaped word at the bottom stays even with evidence', () {
      final page = stripScreenChrome(
        PageText('$post\nGillas av anna_k\nsalt'),
      );
      expect(page.lines.last, 'salt');
      expect(page.text, startsWith('Krämig kycklinggryta'));
    });

    test('an icon row mid-page goes on a screenshot', () {
      final withIcons = [...lines.take(4), '5Gtll 66', ...lines.skip(4)];
      final page = stripScreenChrome(
        PageText('10:55\n${withIcons.join('\n')}'),
      );
      expect(page.text, isNot(contains('5Gtll')));
      expect(page.lines, contains('2 dl grädde'));
    });

    test('a unit glued to its number mid-page stays', () {
      final rows = [...lines.take(4), '1tsk', '2 st', ...lines.skip(4)];
      final page = stripScreenChrome(PageText('10:55\n${rows.join('\n')}'));
      expect(page.lines, containsAll(['1tsk', '2 st']));
    });

    test('a spaced status-bar row mid-page goes on a screenshot', () {
      final withIcons = [...lines.take(4), 'd 5 g ll 66', ...lines.skip(4)];
      final page = stripScreenChrome(
        PageText('10:55\n${withIcons.join('\n')}'),
      );
      expect(page.text, isNot(contains('d 5 g ll')));
    });

    test('spaced quantity rows mid-page stay', () {
      final rows = [...lines.take(4), '2 dl', '1 st', '5 g', ...lines.skip(4)];
      final page = stripScreenChrome(PageText('10:55\n${rows.join('\n')}'));
      expect(page.lines, containsAll(['2 dl', '1 st', '5 g']));
    });

    test('an icon row mid-page stays without a clock', () {
      final withIcons = [...lines.take(4), '5Gtll 66', ...lines.skip(4)];
      final page = stripScreenChrome(PageText(withIcons.join('\n')));
      expect(page.lines, contains('5Gtll 66'));
    });

    // BUT-2609: a recipe site's page, as the phone read it. The clock proves a
    // screenshot, never a post.
    const shopPage =
        '22:46\nMeny\nICA Kvantum Kungsholmen\nICA\nIngredienser\n'
        '2 1/2 dl vetemjöl\n1/2 tsk salt\n6 dl mjölk\n3 ägg\n'
        'smör (till stekning)\n26 maj 2026\n'
        'sylt, bär eller frukt till servering\n"O (5G l 994\n'
        'Läs mer om ICA-appen\n'
        '9 Spara\nHa med dig inköpslistan överallt med\nICA-appen\n'
        '8 Logga in\nL Handla online\n4 portioner\nLägg i inköpslista';

    test('a date on a recipe site does not cut the rows below it', () {
      expect(stripScreenChrome(const PageText(shopPage)).lines, [
        'Ingredienser',
        '2 1/2 dl vetemjöl',
        '1/2 tsk salt',
        '6 dl mjölk',
        '3 ägg',
        'smör (till stekning)',
        'sylt, bär eller frukt till servering',
        '4 portioner',
      ]);
    });

    test('without the clock the shop and the date go, every row stays', () {
      final lines = stripScreenChrome(
        PageText(shopPage.substring(shopPage.indexOf('\n') + 1)),
      ).lines;
      expect(lines.first, 'Ingredienser');
      expect(lines, contains('sylt, bär eller frukt till servering'));
      expect(lines, contains('4 portioner'));
      expect(lines, isNot(contains('26 maj 2026')));
    });

    test('a date still closes a caption opened by its account name', () {
      final page = stripScreenChrome(
        const PageText('10:55\n$post\n26 juli\nmat\nLETA\nMOZZARELI'),
      );
      expect(page.lines.last, 'Servera med ris och en sallad.');
    });

    test('a browser address and "Visa mer" do not make a site a post', () {
      final page = stripScreenChrome(
        const PageText(
          '22:46\nica.se\nsök\nPannkakor\n3 ägg\n26 maj 2026\n'
          '100 g smör\nVisa mer',
        ),
      );
      expect(page.lines, containsAll(['3 ägg', '100 g smör']));
    });

    test('"3 mars" is an ingredient row, with and without a clock', () {
      const rows =
          'Marsrutor\nca. 20 bitar\nev. citron\nIngredienser\n100 g smör\n'
          '3 mars\n5 Mars\n6 dl rice krispies';
      expect(stripScreenChrome(const PageText(rows)).text, rows);
      expect(stripScreenChrome(const PageText('22:46\n$rows')).text, rows);
    });

    test('a scrolled post is known by its comments', () {
      final page = stripScreenChrome(
        const PageText(
          '10:55\nMumsig kaka\n2 dl mjöl\n1 ägg\nGrädda den.\n'
          'Visa alla 12 kommentarer\n26 juli\nNästa inlägg\n200 g räkor\n'
          '3 dl ris\nKoka riset.\nServera.\nNjut.',
        ),
      );
      expect(page.lines, isNot(contains('200 g räkor')));
    });

    // BUT-2609: the same page as an emulator read it, without the clock.
    for (final (address, servings) in [
      ('% ica.se/recept/pannkakor', '4 portioner'),
      ('t % ica.se/recept/pannkakor', '4 portioner +'),
    ]) {
      const rows = [
        '2 1/2 dl vetemjöl',
        '1/2 tsk salt',
        '6 dl mjölk',
        '3 ägg',
        'smör (till stekning)',
        'sylt, bär eller frukt till servering',
      ];
      final shopText =
          '$address\nVilken är din butik?\nIngredienser\nIA\n'
          '${rows.join('\n')}\nVälj butik\nByt butik\nVälj din butik\n$servings';

      test('the address and the shop picker go ("$address")', () {
        expect(stripScreenChrome(PageText(shopText)).lines, [
          'Ingredienser',
          'IA',
          ...rows,
          servings,
        ]);
      });
    }

    test('a food with a full stop inside is no address', () {
      const rows =
          'salt.peppar\ngrädde.se\nsmör ev. olja\n2 dl ris.\nägg.mjölk.se till att vispa\n'
          'Butik och kök\nVälj en god ost';
      expect(stripScreenChrome(const PageText(rows)).text, rows);
    });

    test('rows that only resemble shop chrome stay', () {
      const rows =
          'Pannkakor från ICA\n3 ägg\nl mjölk\nHandla färsk fisk\n'
          'Lidls ost\nCoop-kyckling med ris\nSpara spadet\nMenyn för veckan\n'
          '100 g jordnötter (skriv upp på inköpslistan)\n'
          'Inköpslista: 3 dl mjöl, 100 g jordnötter\n2 dl grädde (ICA-appen)';
      expect(stripScreenChrome(const PageText(rows)).text, rows);
    });

    test('everything below the post age is the next post', () {
      final page = stripScreenChrome(
        PageText('10:55\n$post\nFör 6 dagar sedan\nmat\nLETA\nMOZZARELI'),
      );
      expect(page.lines.last, 'Servera med ris och en sallad.');
    });

    test('the caption toggle glued to its last line goes', () {
      final page = stripScreenChrome(PageText('10:55\n$post mindre'));
      expect(page.lines.last, 'Servera med ris och en sallad.');
    });

    test('an account name before a capitals title goes', () {
      final page = stripScreenChrome(
        PageText(
          '10:55\nmatglad.anna KRÄMIG KYCKLINGGRYTA\nMED TIMJAN\nRECEPT',
        ),
      );
      expect(page.lines, ['Krämig kycklinggryta med timjan', 'RECEPT']);
    });

    test('a capitals title is left alone on a page without evidence', () {
      final page = stripScreenChrome(
        PageText('KRÄMIG KYCKLINGGRYTA\nMED TIMJAN\nRECEPT'),
      );
      expect(page.lines, ['KRÄMIG KYCKLINGGRYTA', 'MED TIMJAN', 'RECEPT']);
    });

    test('an icon row before the clock goes', () {
      final page = stripScreenChrome(PageText('d 5 g ll 66\n10:55\n$post'));
      expect(page.text, startsWith('Krämig kycklinggryta'));
    });

    test('a clock on the second line is the status bar, on the third not', () {
      expect(
        stripScreenChrome(PageText('Hej\n10:55\n$post')).lines,
        isNot(contains('10:55')),
      );
      const deg = 'Deg\n1 dl vatten\n1:30\nJäs.';
      expect(stripScreenChrome(PageText(deg)).text, deg);
    });

    test('a bare lowercase word at the bottom stays', () {
      final page = stripScreenChrome(PageText('$post\nsalt'));
      expect(page.lines.last, 'salt');
    });

    test('the layout is filtered on the same indices', () {
      const text = '10:55\nd 5 g ll 66\n$post';
      final page = stripScreenChrome(PageText(text, layout: layoutOf(text)));
      expect(page.layout!.lines.map((l) => l.text).join('\n'), page.text);
    });

    test('a layout out of step with the text is dropped', () {
      const text = '10:55\n$post';
      final page = stripScreenChrome(
        PageText(text, layout: layoutOf('one\ntwo')),
      );
      expect(page.layout, isNull);
    });

    test('isIconRow', () {
      expect(isIconRow('d 5 g ll 66'), isTrue);
      expect(isIconRow('4G 66'), isTrue);
      expect(isIconRow('2 st ägg'), isFalse);
      expect(isIconRow('1 dl mjöl'), isFalse);
      expect(isIconRow('66'), isFalse);
    });
  });

  group('dropPageOverlap', () {
    test('a long shared run tolerates an unreadable cut last line', () {
      final first = '${lines.take(10).join('\n')}\n2 DIondoi oramo frairha';
      final second = '${lines.skip(4).join('\n')}\nNytt steg här.';
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isTrue);
      expect(result.pages[0].text, lines.take(10).join('\n'));
      expect(result.pages[1].text, 'Nytt steg här.');
    });

    test('a short shared run still needs its cut line to match', () {
      final first = '${lines.take(7).join('\n')}\n2 DIondoi oramo frairha';
      final second = lines.skip(4).join('\n');
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isFalse);
    });

    test('three shared lines are dropped from the second page', () {
      final first = lines.take(7).join('\n');
      final second = lines.skip(4).join('\n');
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious, [false, true]);
      expect(result.pages[0].text, first);
      expect(result.pages[1].text, lines.skip(7).join('\n'));
    });

    test('a half-visible edge line is tolerated', () {
      final first = '${lines.take(7).join('\n')}\nHäll i gräd';
      final second = lines.skip(4).join('\n');
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isTrue);
      expect(result.pages[0].text, lines.take(7).join('\n'));
      expect(result.pages[1].text, lines.skip(7).join('\n'));
    });

    test('a title above near-identical bodies is not an edge line', () {
      // Two recipes on a spread can share most of their prose; the second
      // page's title must not be skipped to make them overlap.
      final steps = lines.skip(5).join('\n');
      final first = 'Italiensk frittata\n$steps';
      final second = 'Fransk omelett\n${steps.replaceFirst('tio', 'tolv')}';
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isFalse);
      expect(result.pages[1].text, second);
    });

    test('a cut-off first line on the later page is tolerated', () {
      // The later screenshot starts on the tail of the line before the
      // shared run — the cut half of "500 g kycklingfilé".
      final first = lines.take(7).join('\n');
      final second =
          'g kycklingfilé\n${lines.skip(4).take(3).join('\n')}\nNytt steg.';
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isTrue);
      expect(result.pages[1].text, 'Nytt steg.');
    });

    test('a trailing line that is no fragment is not skipped', () {
      final first = '${lines.take(7).join('\n')}\nSidan 3';
      final second = lines.skip(4).join('\n');
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isFalse);
      expect(result.pages[1].text, second);
    });

    test('OCR variants of one line still match', () {
      final first = lines.take(7).join('\n');
      final second = lines
          .skip(4)
          .join('\n')
          .replaceFirst('kycklingen', 'kyckIingen')
          .replaceFirst('grädde', 'gradde');
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isTrue);
    });

    test('a repeated quantity row is not an overlap', () {
      const first = 'Deg\n2 dl mjöl\n1 dl socker\n1 ägg';
      const second = 'Fyllning\n1 dl socker\n1 ägg\n50 g smör';
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isFalse);
      expect(result.pages[1].text, second);
    });

    test('two shared short lines are not an overlap', () {
      const first = 'Deg\n2 dl mjöl\n1 dl socker\n1 ägg';
      const second = '1 dl socker\n1 ägg\n50 g smör';
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isFalse);
      expect(result.pages[1].text, second);
    });

    test('two shared long lines suffice', () {
      final first = lines.take(8).join('\n');
      final second = lines.skip(6).join('\n');
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isTrue);
      expect(result.pages[1].text, lines.skip(8).join('\n'));
    });

    test('a repeat elsewhere in the page is not an overlap', () {
      final first = lines.take(7).join('\n');
      final second = '${lines.skip(2).take(3).join('\n')}\nNågot annat helt.';
      final result = dropPageOverlap([PageText(first), PageText(second)]);
      expect(result.continuesPrevious[1], isFalse);
    });

    test('no overlap leaves both pages whole', () {
      final result = dropPageOverlap([
        PageText(lines.take(5).join('\n')),
        PageText(lines.skip(5).join('\n')),
      ]);
      expect(result.continuesPrevious, [false, false]);
      expect(result.pages.map((p) => p.text).join('\n'), post);
    });
  });

  group('joinPages', () {
    test('a continuation joins with one newline without layout', () {
      expect(
        joinPages(
          [const PageText('a'), const PageText('b'), const PageText('c')],
          [false, true, false],
          layoutComplete: false,
        ),
        'a\nb\n\nc',
      );
    });

    test('with a complete layout every boundary is a blank line', () {
      expect(
        joinPages(
          [const PageText('a'), const PageText('b')],
          [false, true],
          layoutComplete: true,
        ),
        'a\n\nb',
      );
    });
  });

  group('prepareScreenPages', () {
    test('two overlapping screenshots become one cleaned text', () {
      final first = '10:55\nd 5 g ll 66\n${lines.take(7).join('\n')}';
      final second =
          '10:56\nd 5 g ll 66\n${lines.skip(4).join('\n')}\nFör 6 dagar sedan';
      final doc = prepareScreenPages([PageText(first), PageText(second)]);
      expect(doc.text, lines.skip(1).join('\n'));
      expect(doc.layouts, [null, null]);
    });

    test('with layouts on every page an overlap boundary stays blank', () {
      final first = lines.take(7).join('\n');
      final second = lines.skip(4).join('\n');
      final doc = prepareScreenPages([
        PageText(first, layout: layoutOf(first)),
        PageText(second, layout: layoutOf(second)),
      ]);
      final rows = doc.layouts.fold<int>(0, (n, l) => n + l!.lines.length);
      // Text rows = layout rows + the blank line `DocumentLayout` joins with.
      expect(doc.text.split('\n'), hasLength(rows + 1));
      expect(doc.text, '$first\n\n${lines.skip(7).join('\n')}');

      final mixed = prepareScreenPages([
        PageText(first, layout: layoutOf(first)),
        PageText(second),
      ]);
      expect(mixed.text, '$first\n${lines.skip(7).join('\n')}');
    });

    test('a spaced status-bar row inside the overlap does not hide it', () {
      final first = [
        '10:55',
        ...lines.take(5),
        'd 5 g ll 66',
        ...lines.skip(5).take(3),
      ].join('\n');
      final second = lines.skip(3).join('\n');
      final doc = prepareScreenPages([PageText(first), PageText(second)]);
      expect(doc.text, lines.skip(1).join('\n'));
      expect(doc.text, isNot(contains('d 5 g ll')));
    });

    test('a page emptied by the overlap is dropped', () {
      final first = lines.take(7).join('\n');
      final second = lines.skip(4).take(3).join('\n');
      final doc = prepareScreenPages([PageText(first), PageText(second)]);
      // No clock and no social line on either page, so the handle stays.
      expect(doc.text, first);
      expect(doc.layouts, hasLength(1));
    });
  });
}
