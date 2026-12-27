import 'package:butlery/services/parsing/crf/crf_ingredient_parser.dart';
import 'package:butlery/services/parsing/crf/crf_viterbi_decoder.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a range at the start of the row is one amount', () {
    test('plain, spaced and dashed with an en dash', () {
      expect(CrfIngredientParser.withWrittenRange('6–8 ägg'), '6-8 ägg');
      expect(
        CrfIngredientParser.withWrittenRange('3 – 4 äggvitor'),
        '3-4 äggvitor',
      );
      expect(
        CrfIngredientParser.withWrittenRange('4-6 dl rödvin'),
        '4-6 dl rödvin',
      );
    });

    test('with fractions and mixed numbers at either end', () {
      expect(
        CrfIngredientParser.withWrittenRange('1/2 – 3/4 dl florsocker'),
        '1/2-3/4 dl florsocker',
      );
      expect(
        CrfIngredientParser.withWrittenRange('1 1/2–2 dl vispgrädde'),
        '1 1/2-2 dl vispgrädde',
      );
      expect(
        CrfIngredientParser.withWrittenRange('1–1 ½ msk soja'),
        '1-1 ½ msk soja',
      );
    });

    test('a mixed number with a unicode fraction keeps its half', () {
      expect(
        CrfIngredientParser.withWrittenRange('1 ½-2 dl vispgrädde'),
        '1 1/2-2 dl vispgrädde',
      );
    });

    test('a dash the photo dropped between two whole numbers', () {
      expect(
        CrfIngredientParser.withWrittenRange('4 6 dl rödvin'),
        '4-6 dl rödvin',
      );
      expect(
        CrfIngredientParser.withWrittenRange('4 5 mogna tomater'),
        '4-5 mogna tomater',
      );
    });

    test('two numbers that are not a range are left alone', () {
      expect(
        CrfIngredientParser.withWrittenRange('1 12 dl mjölk'),
        '1 12 dl mjölk',
      );
      expect(
        CrfIngredientParser.withWrittenRange('2 1 dl mjölk'),
        '2 1 dl mjölk',
      );
    });

    test('a row without a leading range is left alone', () {
      expect(CrfIngredientParser.withWrittenRange('2 dl mjölk'), '2 dl mjölk');
      expect(
        CrfIngredientParser.withWrittenRange('salt 1-2 tsk'),
        'salt 1-2 tsk',
      );
    });
  });

  test('a second amount further along the row is not this ingredient\'s', () {
    final parsed = CrfIngredientParser.assembleFromLabels(
      ['2', 'dl', 'mjöl', '+', '4', 'dl', 'vatten'],
      [
        BioLabel.bQty,
        BioLabel.bUnit,
        BioLabel.bName,
        BioLabel.other,
        BioLabel.bQty,
        BioLabel.bUnit,
        BioLabel.bName,
      ],
      '2 dl mjöl + 4 dl vatten',
    );
    expect(parsed.quantity, '2');
    expect(parsed.unit, 'dl');
  });

  test('a known unit straight after the amount is the unit', () {
    final parsed = CrfIngredientParser.assembleFromLabels(
      ['2', 'dl', 'vinbärsgelé'],
      [BioLabel.bQty, BioLabel.bName, BioLabel.iName],
      '2 dl vinbärsgelé',
    );
    expect(parsed.unit, 'dl');
    expect(parsed.name, 'vinbärsgelé');
  });

  test('a fraction with no unit after it is the amount', () {
    final parsed = CrfIngredientParser.assembleFromLabels(
      ['½', 'röd', 'chili'],
      [BioLabel.bUnit, BioLabel.bName, BioLabel.iName],
      '½ röd chili',
    );
    expect(parsed.quantity, '½');
    expect(parsed.unit, isNull);
    expect(parsed.name, 'röd chili');
  });

  test('a bunch is counted as a unit, the herb is the name', () {
    final parsed = CrfIngredientParser.assembleFromLabels(
      ['1', 'knippa', 'persilja'],
      [BioLabel.bQty, BioLabel.bName, BioLabel.iName],
      '1 knippa persilja',
    );
    expect(parsed.unit, 'knippa');
    expect(parsed.name, 'persilja');
  });

  test('a unit after the name, with no amount before the name, is kept', () {
    final parsed = CrfIngredientParser.assembleFromLabels(
      ['salt', '1', 'tsk'],
      [BioLabel.bName, BioLabel.bQty, BioLabel.bUnit],
      'salt 1 tsk',
    );
    expect(parsed.unit, 'tsk');
  });

  group('a bracket read where a fraction stood', () {
    test('is dropped so the amount stays out of the name', () {
      expect(
        CrfIngredientParser.withoutStrayBracket('1}, dl mjölk'),
        '1 dl mjölk',
      );
      expect(
        CrfIngredientParser.withoutStrayBracket('1 dl mjölk'),
        '1 dl mjölk',
      );
    });
  });

  test(
    'a row read with a stray bracket keeps its digit out of the name',
    () async {
      final parsed = await IngredientParsingStrategy().parseLine(
        '1}, dl mjölk',
        ocrCorrection: true,
      );
      expect(parsed.name, 'mjölk');
      expect(parsed.unit, 'dl');
    },
  );

  test('a dropped range dash is read as a range through the parser', () async {
    final parsed = await IngredientParsingStrategy().parseLine(
      '4 6 dl rödvin',
      ocrCorrection: true,
    );
    expect(parsed.quantity, '4-6');
  });

  test('a purpose after a comma leaves no comma on the name', () {
    final parsed = CrfIngredientParser.assembleFromLabels(
      ['neutral', 'olja', ','],
      [BioLabel.other, BioLabel.other, BioLabel.other],
      'neutral olja, till stekning',
    );
    expect(parsed.name, 'neutral olja');
  });

  group('the whole food is the name', () {
    for (final (row, name, unit) in [
      (
        '1,2 dl torkade vita bönor som du själv blötlägger och kokar i förväg',
        'torkade vita bönor',
        'dl',
      ),
      ('200 g röda paprikor som du skär i bitar', 'röda paprikor', 'g'),
      ('4 medelstora morötter, skalade och skurna i skivor', 'morötter', null),
      (
        '3 medelstora gula lökar, skalade och skurna i klyftor',
        'gula lökar',
        null,
      ),
      ('2 medelstora gula bröd, skuret i bitar', 'gula bröd', null),
      ('2 medelstora gula purjolök, skuren i ringar', 'gula purjolök', null),
      ('2 stora gula bröd, skuret i bitar', 'gula bröd', null),
      ('500 milliliters vegetable stock', 'vegetable stock', 'milliliter'),
      ('2 medelstor gul lök', 'gul lök', null),
      ('2 medelstort ägg', 'ägg', null),
    ]) {
      test(row, () async {
        final parsed = await IngredientParsingStrategy().parseLine(row);
        expect((parsed.name, parsed.unit), (name, unit));
        expect(parsed.originalLine, row);
      });
    }

    test('a colour takes no function word after it', () async {
      final parsed = await IngredientParsingStrategy().parseLine(
        '2 dl vita utan salt som du sköljer',
      );
      expect(parsed.name, 'vita');
    });

    test('ham sold sliced keeps the word', () async {
      final parsed = await IngredientParsingStrategy().parseLine(
        '8 skivor tunt skuren skinka',
      );
      expect(parsed.name, 'skuren skinka');
    });

    test('the size is kept as it was written', () async {
      final parsed = await IngredientParsingStrategy().parseLine(
        '4 medelstora morötter, skalade och skurna i skivor',
      );
      expect(parsed.size, 'medelstora');
    });
  });

  // The labels are given, so each row reaches exactly one of the conditions.
  group('a name that is only a colour', () {
    const b = BioLabel.bName;
    const o = BioLabel.other;

    for (final (why, row, labels, name) in [
      ('takes the word after it', 'vita bönor', [b, o], 'vita bönor'),
      ('is left when it is no colour', 'goda bönor', [b, o], 'goda'),
      (
        'is left when the name goes on further along',
        'vita lök med salt',
        [b, o, o, b],
        'vita salt',
      ),
      (
        'takes no word the model read as preparation',
        'vita skalade',
        [b, BioLabel.bPrep],
        'vita',
      ),
    ]) {
      test(why, () {
        final decoder = _Decoder();
        when(() => decoder.decode(any())).thenReturn(List.of(labels));
        expect(CrfIngredientParser(decoder).parseLine(row).name, name);
      });
    }
  });
}

class _Decoder extends Mock implements CrfViterbiDecoder {}
