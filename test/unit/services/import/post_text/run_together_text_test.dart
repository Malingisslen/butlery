/// BUT-2609: a caption without line breaks is written out row by row, or left
/// to the AI. A lost row could hide an allergen. The captions are invented.
library;

import 'package:butlery/services/import/post_text/run_together_doubt.dart';
import 'package:butlery/services/import/post_text/run_together_splitter.dart';
import 'package:butlery/services/import/post_text/run_together_text.dart';
import 'package:flutter_test/flutter_test.dart';

const _list =
    'Ingredienser: 500 g köttfärs 1 gul lök 2 dl grädde 2 msk tomatpuré '
    '1 tsk salt';
const _steps =
    'Gör så här: Hacka löken fint. Bryn färsen i en stor panna. Häll i '
    'grädden och låt puttra.';
const _caption = 'Krämig färsgryta $_list $_steps';

void main() {
  test('every row is written on its own, under the list, before the steps', () {
    final split = RunTogetherText.of(_caption)!;

    expect(split.rows, 5);
    final lines = split.text.split('\n');
    expect(lines.first, 'Krämig färsgryta');
    expect(
      lines.sublist(
        lines.indexOf('Ingredienser:') + 1,
        lines.indexOf('Gör så här:') - 1,
      ),
      [
        '500 g köttfärs',
        '1 gul lök',
        '2 dl grädde',
        '2 msk tomatpuré',
        '1 tsk salt',
      ],
    );
    expect(lines.last, startsWith('Häll i grädden'));
  });

  for (final (name, caption, doubt) in [
    (
      'a second list',
      '$_caption Ingredienser: 3 dl ris 6 dl vatten 1 tsk salt',
      'second-list',
    ),
    ('no list', 'Krämig färsgryta för en regnig kväll. $_steps', 'no-start'),
    ('two rows', 'Gryta Ingredienser: 500 g färs 1 lök $_steps', 'few-rows'),
    ('a text that is too long', '$_caption ${'Rör om. ' * 700}', 'too-long'),
  ]) {
    test('$name is left to the AI', () {
      expect(RunTogetherSplitter.split(caption).doubt, doubt);
      expect(RunTogetherText.of(caption), isNull);
    });
  }

  const clean = ['500 g köttfärs', '1 gul lök', '2 dl grädde'];

  test('rows with one food each are trusted', () {
    expect(RunTogetherDoubt.of(clean, false), isNull);
  });

  for (final (doubt, row) in [
    ('two-foods', '2 dl grädde zorbino basilika'),
    ('two-amounts', '2 dl grädde 3 msk smör'),
    ('two-amounts', '2 dl grädde 1,5 dl smör'),
    ('two-amounts', '2 dl grädde 100 g smör'),
    ('more-after-prepared', '1 gul lök, hackad vitlök'),
    ('sentence', 'grädden. Koka'),
    ('no-food', 'zorbino'),
    ('amount-only', '2 dl'),
    ('servings', '4 små bullar som i filmen ( 2pers )'),
    ('long', '2 dl en to tre fyra fem sex sju åtta nio tio'),
  ]) {
    test('"$row" shows a wrong cut and is doubted as $doubt', () {
      expect(RunTogetherDoubt.of([...clean, row], false), doubt);
    });
  }

  test('a food alone before an amount never disappears', () {
    const caption =
        'Snabb wok Ingredienser: 2 st morötter 200 g nudlar 1 röd paprika '
        'Sojasås 2 msk honung 1 msk sesamolja Gör så här: Skär allt. Stek i '
        'wok.';
    final split = RunTogetherText.of(caption);
    // A group's name is never read for allergens, so it may not become one.
    expect(split?.text.split('\n'), anyOf(isNull, contains('Sojasås')));
  });

  test('a reason for doubt never carries the caption', () {
    for (final caption in [
      'Zebragryta Ingredienser: 500 g zebrafärs 1 zebralök $_steps',
      'Zebragryta Ingredienser: 1 dl 2 dl 3 dl zebra',
      'Zebra zebra zebra',
    ]) {
      final doubt = RunTogetherSplitter.split(caption).doubt;
      expect(doubt, matches(r'^[a-z-]+$'), reason: 'a fixed code');
      expect(doubt, isNot(contains('zebra')));
    }
  });

  test('more numbers than any recipe has are not tried as rows', () {
    final text = '$_caption ${'1 ' * 250}';
    expect(text.length, lessThan(5000));
    expect(RunTogetherSplitter.split(text).doubt, 'too-long');
  });

  test('long repeated input is answered fast', () {
    for (final unit in [
      '1 ',
      '1 dl mjöl ',
      'Ingredienser: ',
      'Aaaa ',
      '( ',
      '- ',
      '1/',
      // A row that never ends was read again for every word: 8 s.
      'mix ',
      'A ',
      '½  ',
      '1/2 ',
    ]) {
      final text =
          'Ingredienser: 1 dl a 2 dl b ${unit * (4800 ~/ unit.length)}';
      expect(text.length, lessThan(5000));
      final watch = Stopwatch()..start();
      RunTogetherText.of(text);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)), reason: unit);
    }
  });
}
