// BUT-2602: a line crossed out on the page is pointed out, never removed.
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/ocr/text_layout.dart';
import 'package:butlery/services/ocr_extraction_service.dart';

import '../../../fixtures/struck_page.dart';

const _before = ['Citronris med persilja', 'Ingredienser', '3 dl ris'];
const _after = [
  '1 citron',
  '2 msk persilja',
  'Instruktioner',
  '1. Koka riset i 20 minuter.',
  '2. Blanda riset med citron och persilja.',
];
const _at = 3;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  DrawnPage page(
    Stroke? stroke, {
    String row = '1 tsk paprikapulver',
    String? readAs,
    bool dark = false,
  }) => DrawnPage(
    [..._before, row, ..._after],
    texts: [..._before, readAs ?? row, ..._after],
    strokes: {_at: ?stroke},
    dark: dark,
  );

  Future<OCRResult> read(
    DrawnPage page, {
    PageLayout? layout,
    String? providerText,
    bool layoutFlag = true,
  }) async {
    final service = OCRExtractionService.createForTesting(
      testOnDeviceEnabled: () => true,
      testLayoutEnabled: () => layoutFlag,
      testDeviceRecognizer: PageReader(
        layout ?? page.layout,
        providerText: providerText,
      ),
    );
    addTearDown(service.dispose);
    final result = await service.extractText(page.bytes);
    // A failed reading has no struck lines either.
    expect(result.isSuccessful, isTrue);
    return result;
  }

  test('a crossed-out amount is pointed out and stays in the text', () async {
    final drawn = page(Stroke.across);
    final result = await read(drawn);

    expect(result.struckLines, {_at});
    expect(result.text, drawn.text);
    expect(result.text, (await read(page(null))).text);
  });

  test('a slightly slanted stroke counts too', () async {
    expect((await read(page(Stroke.slanted))).struckLines, {_at});
  });

  test('a stroke the reader took for letters is still seen', () async {
    final result = await read(
      page(Stroke.across, readAs: '4tot paprikapuhver-'),
    );
    expect(result.struckLines, {_at});
  });

  test('halves and decimals are amounts', () async {
    for (final readAs in ['½ tsk paprikapulver', '1.5 tsk paprikapulver']) {
      final result = await read(page(Stroke.across, readAs: readAs));
      expect(result.struckLines, {_at}, reason: readAs);
    }
  });

  test('a clean page has no crossed-out line', () async {
    expect((await read(page(null))).struckLines, isEmpty);
  });

  test('an underline, a thick band and a dark page are no strike', () async {
    expect((await read(page(Stroke.under))).struckLines, isEmpty);
    expect((await read(page(Stroke.thick))).struckLines, isEmpty);
    expect((await read(page(null, dark: true))).struckLines, isEmpty);
  });

  test('a numbered step is no amount', () async {
    for (final step in ['1. Vispa ihop allting.', '1) Vispa ihop allting.']) {
      final result = await read(page(Stroke.across, row: step));
      expect(result.struckLines, isEmpty, reason: step);
    }
  });

  test('a bulleted row is an amount row too', () async {
    final drawn = page(Stroke.across, row: '- 1 tsk paprikapulver');
    expect((await read(drawn)).struckLines, {_at});
  });

  test('a crossed-out line without an amount is left alone', () async {
    final drawn = page(Stroke.across, row: 'Salt och peppar efter smak');
    expect((await read(drawn)).struckLines, isEmpty);
  });

  test('a lone word is no ingredient row, however it begins', () async {
    final drawn = page(Stroke.across, row: '2paprikapulver');
    expect((await read(drawn)).struckLines, isEmpty);
  });

  test('of two equal rows the crossed-out one is counted', () async {
    final drawn = DrawnPage(
      const [
        'Kaka med fyllning',
        'Ingredienser',
        '1 dl socker',
        '1 dl socker',
        '2 dl mjol',
        'Instruktioner',
        '1. Vispa socker och mjol i 5 minuter.',
        '2. Gradda kakan i ugnen i 20 minuter.',
      ],
      strokes: {3: Stroke.across},
    );
    expect((await read(drawn)).struckLines, {3});
  });

  test('a photo that is scaled down first is measured as scaled', () async {
    final drawn = page(Stroke.across);
    final large = img.encodePng(
      img.copyResize(img.decodePng(drawn.bytes)!, width: 2600),
    );
    // The reader sees the 2048 px wide page, so its boxes are on that one.
    const scale = 2048 / 1300;
    final layout = PageLayout(
      lines: [
        for (final line in drawn.layout.lines)
          OcrLine(
            text: line.text,
            box: LayoutBox(
              left: line.box.left * scale,
              top: line.box.top * scale,
              width: line.box.width * scale,
              height: line.box.height * scale,
            ),
          ),
      ],
    );
    final service = OCRExtractionService.createForTesting(
      testOnDeviceEnabled: () => true,
      testLayoutEnabled: () => true,
      testDeviceRecognizer: PageReader(layout),
    );
    addTearDown(service.dispose);

    expect((await service.extractText(large)).struckLines, {_at});
  });

  test('with the layout flag off the index fits the text that ships', () async {
    // Blank rows between blocks, and a row the edge crop left out.
    final drawn = page(Stroke.across);
    final shipped = ['na intill', ..._before, '', drawn.texts[_at], ..._after];
    final result = await read(
      drawn,
      layoutFlag: false,
      providerText: shipped.join('\n'),
    );

    expect(result.layout, isNull);
    expect(result.struckLines, {5});
    expect(result.text.split('\n')[5], drawn.texts[_at]);
  });

  test('no guess when the two readings differ', () async {
    final result = await read(
      page(Stroke.across),
      layoutFlag: false,
      providerText: [..._before, '1 tsk salt', ..._after].join('\n'),
    );
    expect(result.struckLines, isEmpty);
    expect(result.text, contains('1 tsk salt'));
  });

  test('a line without a usable measurement is left alone', () async {
    final drawn = page(Stroke.across);
    for (final box in const [
      LayoutBox(left: 0, top: 0, width: 0, height: 0),
      LayoutBox(left: -40, top: 330, width: 455, height: 43),
      LayoutBox(left: 90, top: 330, width: 1400, height: 43),
      LayoutBox(left: double.nan, top: 330, width: 400, height: 43),
    ]) {
      final lines = [...drawn.layout.lines];
      lines[_at] = OcrLine(text: lines[_at].text, box: box);
      final result = await read(drawn, layout: PageLayout(lines: lines));
      expect(result.struckLines, isEmpty);
      expect(result.text, drawn.text);
    }
  });

  test('a fault in the detector never costs the reading', () async {
    final drawn = page(Stroke.across);
    final lines = [...drawn.layout.lines];
    lines[_at] = _BrokenLine(lines[_at].text);
    final result = await read(drawn, layout: PageLayout(lines: lines));

    expect(result.isSuccessful, isTrue);
    expect(result.text, drawn.text);
    expect(result.struckLines, isEmpty);
  });

  test('a second reading of the same photo keeps the mark', () async {
    final drawn = page(Stroke.across);
    final service = OCRExtractionService.createForTesting(
      testOnDeviceEnabled: () => true,
      testLayoutEnabled: () => true,
      testDeviceRecognizer: PageReader(drawn.layout),
    );
    addTearDown(service.dispose);
    final first = await service.extractText(drawn.bytes);
    final second = await service.extractText(drawn.bytes);

    expect(identical(first, second), isTrue);
    expect(second.struckLines, {_at});
  });
}

class _BrokenLine extends OcrLine {
  _BrokenLine(String text)
    : super(
        text: text,
        box: const LayoutBox(left: 0, top: 0, width: 0, height: 0),
      );

  @override
  LayoutBox get box => throw StateError('no box');
}
