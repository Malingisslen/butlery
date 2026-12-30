/// Unit tests for IngredientParser - Swedish ingredient parsing and formatting
///
/// Tests comprehensive Swedish ingredient parsing including:
/// - Swedish fraction parsing (½, ¼, ¾)
/// - Mixed fraction formats
/// - Unit detection and extraction
/// - American to Swedish unit conversion
/// - Ingredient scaling with smart unit conversion
/// - Edge cases and error handling
library;

import 'package:flutter_test/flutter_test.dart';

// Production imports
import 'package:butlery/utils/text/ingredient_parser.dart';

// Test infrastructure
import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';

void main() {
  group('IngredientParser', () {
    setUpAll(() async {
      // Initialize test infrastructure once for all tests
      await BaseUnitTest.setupUnit();
    });

    setUp(() async {
      // Initialize service locator for each test
      await TestServiceLocator.initialize();
    });

    tearDown(() async {
      // Reset mocks and service locator after each test
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      // Final cleanup after all tests
      await BaseUnitTest.teardownUnit();
    });

    group('Quantity Parsing', () {
      test('should parse Swedish unicode fractions', () {
        expect(IngredientParser.parseQuantity('½'), equals(0.5));
        expect(IngredientParser.parseQuantity('¼'), equals(0.25));
        expect(IngredientParser.parseQuantity('¾'), equals(0.75));
      });

      test('should parse mixed fractions with Swedish notation', () {
        expect(IngredientParser.parseQuantity('2 ½'), equals(2.5));
        expect(IngredientParser.parseQuantity('1 ¼'), equals(1.25));
        expect(IngredientParser.parseQuantity('3 ¾'), equals(3.75));
        expect(IngredientParser.parseQuantity('10 ½'), equals(10.5));
      });

      test('should parse decimal numbers with comma', () {
        expect(IngredientParser.parseQuantity('2,5'), equals(2.5));
        expect(IngredientParser.parseQuantity('3,14'), equals(3.14));
        expect(IngredientParser.parseQuantity('0,5'), equals(0.5));
        expect(IngredientParser.parseQuantity('100,25'), equals(100.25));
      });

      test('should parse decimal numbers with period', () {
        expect(IngredientParser.parseQuantity('2.5'), equals(2.5));
        expect(IngredientParser.parseQuantity('3.14'), equals(3.14));
        expect(IngredientParser.parseQuantity('0.5'), equals(0.5));
      });

      test('should parse whole numbers', () {
        expect(IngredientParser.parseQuantity('400'), equals(400.0));
        expect(IngredientParser.parseQuantity('1'), equals(1.0));
        expect(IngredientParser.parseQuantity('1000'), equals(1000.0));
      });

      test('should handle edge cases', () {
        expect(IngredientParser.parseQuantity(''), equals(1.0));
        expect(IngredientParser.parseQuantity(' '), equals(1.0));
        expect(IngredientParser.parseQuantity('abc'), equals(1.0));
        expect(IngredientParser.parseQuantity(' ½ '), equals(0.5));
      });
    });

    group('Ingredient Parsing - Swedish Format', () {
      test('should parse traditional Swedish ingredients', () {
        var result = IngredientParser.parseIngredient('2 dl mjölk');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('dl'));
        expect(result.name, equals('mjölk'));

        result = IngredientParser.parseIngredient('½ msk salt');
        expect(result.quantity, equals(0.5));
        expect(result.unit, equals('msk'));
        expect(result.name, equals('salt'));

        result = IngredientParser.parseIngredient('3 tsk vaniljsocker');
        expect(result.quantity, equals(3.0));
        expect(result.unit, equals('tsk'));
        expect(result.name, equals('vaniljsocker'));
      });

      test('should parse weight measurements', () {
        var result = IngredientParser.parseIngredient('400g mjöl');
        expect(result.quantity, equals(400.0));
        expect(result.unit, equals('g'));
        expect(result.name, equals('mjöl'));

        result = IngredientParser.parseIngredient('1 kg potatis');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('kg'));
        expect(result.name, equals('potatis'));

        result = IngredientParser.parseIngredient('250 g smör');
        expect(result.quantity, equals(250.0));
        expect(result.unit, equals('g'));
        expect(result.name, equals('smör'));
      });

      test('should parse mixed fractions in ingredients', () {
        var result = IngredientParser.parseIngredient('1 ½ dl grädde');
        expect(result.quantity, equals(1.5));
        expect(result.unit, equals('dl'));
        expect(result.name, equals('grädde'));

        result = IngredientParser.parseIngredient('2 ¼ msk socker');
        expect(result.quantity, equals(2.25));
        expect(result.unit, equals('msk'));
        expect(result.name, equals('socker'));
      });

      test('parses a mixed fraction without a unit', () {
        // A scaled "1 citron" at 1.5x is written "1 ½ citroner"; the recipe
        // page re-parses that line and showed "1" beside "½ citroner".
        var result = IngredientParser.parseIngredient('1 ½ citroner');
        expect(result.quantity, equals(1.5));
        expect(result.unit, isEmpty);
        expect(result.name, equals('citroner'));

        result = IngredientParser.parseIngredient('2½ ägg');
        expect(result.quantity, equals(2.5));
        expect(result.name, equals('ägg'));
      });

      test('should parse packaging units', () {
        var result = IngredientParser.parseIngredient(
          '1 burk krossade tomater',
        );
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('burk'));
        expect(result.name, equals('krossade tomater'));

        result = IngredientParser.parseIngredient('2 pkt jäst');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('pkt'));
        expect(result.name, equals('jäst'));

        result = IngredientParser.parseIngredient('1 påse vaniljsocker');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('påse'));
        expect(result.name, equals('vaniljsocker'));
      });

      test('should parse counting units', () {
        var result = IngredientParser.parseIngredient('3 st ägg');
        expect(result.quantity, equals(3.0));
        expect(result.unit, equals('st'));
        expect(result.name, equals('ägg'));

        result = IngredientParser.parseIngredient('4 klyfta vitlök');
        expect(result.quantity, equals(4.0));
        expect(result.unit, equals('klyfta'));
        expect(result.name, equals('vitlök'));

        result = IngredientParser.parseIngredient('5 skiva bröd');
        expect(result.quantity, equals(5.0));
        expect(result.unit, equals('skiva'));
        expect(result.name, equals('bröd'));
      });

      test('should parse ingredients with compound names', () {
        var result = IngredientParser.parseIngredient(
          '400 g finhackad gul lök',
        );
        expect(result.quantity, equals(400.0));
        expect(result.unit, equals('g'));
        expect(result.name, equals('finhackad gul lök'));

        result = IngredientParser.parseIngredient('2 dl vispgrädde 40%');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('dl'));
        expect(result.name, equals('vispgrädde 40%'));
      });
    });

    group('Ingredient Parsing - American Format', () {
      test('should parse cup measurements', () {
        var result = IngredientParser.parseIngredient('1 cup flour');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('cup'));
        expect(result.name, equals('flour'));

        result = IngredientParser.parseIngredient('2 cups water');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('cups'));
        expect(result.name, equals('water'));
      });

      test('should parse tablespoon and teaspoon', () {
        var result = IngredientParser.parseIngredient('2 tbsp butter');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('tbsp'));
        expect(result.name, equals('butter'));

        result = IngredientParser.parseIngredient('1 tablespoon oil');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('tablespoon'));
        expect(result.name, equals('oil'));

        result = IngredientParser.parseIngredient('½ tsp salt');
        expect(result.quantity, equals(0.5));
        expect(result.unit, equals('tsp'));
        expect(result.name, equals('salt'));
      });

      test('should parse ounces and pounds', () {
        var result = IngredientParser.parseIngredient('8 oz cheese');
        expect(result.quantity, equals(8.0));
        expect(result.unit, equals('oz'));
        expect(result.name, equals('cheese'));

        result = IngredientParser.parseIngredient('2 lb meat');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('lb'));
        expect(result.name, equals('meat'));

        result = IngredientParser.parseIngredient('3 pounds potatoes');
        expect(result.quantity, equals(3.0));
        expect(result.unit, equals('pounds'));
        expect(result.name, equals('potatoes'));
      });
    });

    group('Edge Cases and Special Formats', () {
      test('should handle ingredients without units', () {
        var result = IngredientParser.parseIngredient('1 stor gul lök');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals(''));
        expect(result.name, equals('stor gul lök'));

        result = IngredientParser.parseIngredient('3 ägg');
        expect(result.quantity, equals(3.0));
        expect(result.unit, equals(''));
        expect(result.name, equals('ägg'));
      });

      test('should handle ingredients without quantities', () {
        var result = IngredientParser.parseIngredient('salt');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals(''));
        expect(result.name, equals('salt'));

        result = IngredientParser.parseIngredient('peppar efter smak');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals(''));
        expect(result.name, equals('peppar efter smak'));
      });

      test('should handle attached units', () {
        var result = IngredientParser.parseIngredient('400g kött');
        expect(result.quantity, equals(400.0));
        expect(result.unit, equals('g'));
        expect(result.name, equals('kött'));

        result = IngredientParser.parseIngredient('2dl vatten');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('dl'));
        expect(result.name, equals('vatten'));

        result = IngredientParser.parseIngredient('½dl olja');
        expect(result.quantity, equals(0.5));
        expect(result.unit, equals('dl'));
        expect(result.name, equals('olja'));
      });

      test('should handle special Swedish units', () {
        var result = IngredientParser.parseIngredient('1 krm salt');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('krm'));
        expect(result.name, equals('salt'));

        result = IngredientParser.parseIngredient('1 nypa socker');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('nypa'));
        expect(result.name, equals('socker'));

        result = IngredientParser.parseIngredient('1 skvätt vinäger');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals('skvätt'));
        expect(result.name, equals('vinäger'));
      });

      test('should handle empty and invalid input', () {
        var result = IngredientParser.parseIngredient('');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals(''));
        expect(result.name, equals(''));

        result = IngredientParser.parseIngredient('   ');
        expect(result.quantity, equals(1.0));
        expect(result.unit, equals(''));
        expect(result.name, equals(''));
      });

      test('should handle Swedish characters in names', () {
        var result = IngredientParser.parseIngredient('2 dl mjölk från Skåne');
        expect(result.quantity, equals(2.0));
        expect(result.unit, equals('dl'));
        expect(
          result.name,
          equals('mjölk från skåne'),
        ); // Parser lowercases the input

        result = IngredientParser.parseIngredient('100 g räkor från Smögen');
        expect(result.quantity, equals(100.0));
        expect(result.unit, equals('g'));
        expect(
          result.name,
          equals('räkor från smögen'),
        ); // Parser lowercases the input

        result = IngredientParser.parseIngredient('3 st ägg från höns');
        expect(result.quantity, equals(3.0));
        expect(result.unit, equals('st'));
        expect(result.name, equals('ägg från höns'));
      });
    });

    group('Ingredient Scaling and Formatting', () {
      test('should scale simple ingredients', () {
        var result = IngredientParser.scaleAndFormatIngredient(
          '2 dl mjölk',
          2.0,
        );
        expect(result, contains('4'));
        expect(result, contains('dl'));
        expect(result, contains('mjölk'));

        result = IngredientParser.scaleAndFormatIngredient('400 g mjöl', 0.5);
        expect(result, contains('200'));
        expect(result, contains('g'));
        expect(result, contains('mjöl'));
      });

      test('should scale with fraction formatting', () {
        var result = IngredientParser.scaleAndFormatIngredient(
          '1 dl mjölk',
          0.5,
        );
        expect(result, contains('½'));
        expect(result, contains('dl'));
        expect(result, contains('mjölk'));

        result = IngredientParser.scaleAndFormatIngredient(
          '1 msk socker',
          0.25,
        );
        expect(result, contains('¼'));
        expect(result, contains('msk'));
        expect(result, contains('socker'));
      });

      test('should handle scaling edge cases', () {
        // Empty ingredient
        expect(IngredientParser.scaleAndFormatIngredient('', 2.0), equals(''));

        // Zero scale factor
        expect(
          IngredientParser.scaleAndFormatIngredient('2 dl mjölk', 0),
          equals('2 dl mjölk'),
        );

        // Negative scale factor
        expect(
          IngredientParser.scaleAndFormatIngredient('2 dl mjölk', -1),
          equals('2 dl mjölk'),
        );
      });

      test('should preserve original for ingredients without quantities', () {
        var result = IngredientParser.scaleAndFormatIngredient('salt', 2.0);
        expect(result, equals('salt'));

        result = IngredientParser.scaleAndFormatIngredient(
          'peppar efter smak',
          0.5,
        );
        expect(result, equals('peppar efter smak'));
      });
    });

    // Resa 11: dictation writes amounts as words, and "tre deciliter" was
    // stored as amount 1 while "tre ägg" got no amount at all.
    group('Swedish number words as amounts', () {
      for (final (line, quantity, unit, name) in [
        ('tre deciliter vetemjöl', 3.0, 'deciliter', 'vetemjöl'),
        ('tre ägg', 3.0, '', 'ägg'),
        ('Två dl mjölk', 2.0, 'dl', 'mjölk'),
        ('en gul lök', 1.0, '', 'gul lök'),
        ('ett par ägg', 2.0, '', 'ägg'),
        ('en halv citron', 0.5, '', 'citron'),
        ('halva citronen', 0.5, '', 'citronen'),
        ('åtta skivor bacon', 8.0, 'skivor', 'bacon'),
        ('tolv dl vatten', 12.0, 'dl', 'vatten'),
      ]) {
        test('"$line" → $quantity $unit $name', () {
          final r = IngredientParser.parseIngredient(line);
          expect(r.quantity, quantity);
          expect(r.unit, unit);
          expect(r.name, name);
        });
      }

      for (final (line, name) in [
        ('gul lök en stor', 'gul lök en stor'),
        ('salt', 'salt'),
        ('halvfet ost', 'halvfet ost'),
        ('tretton ägg', 'tretton ägg'),
        ('sexton nötter', 'sexton nötter'),
      ]) {
        test('"$line" is not read as a spoken amount', () {
          final r = IngredientParser.parseIngredient(line);
          expect(r.quantity, 1.0);
          expect(r.name, name);
        });
      }

      // Review of resa 11: a line that is only the phrase must not be cut
      // into an amount and the rest of the phrase.
      for (final line in ['en halv', 'ett halvt', 'ett par', 'Ett par']) {
        test('"$line" alone is left as it was', () {
          final r = IngredientParser.parseIngredient(line);
          expect(r.quantity, 1.0);
          expect(r.name, line.toLowerCase());
        });
      }

      for (final (line, quantity, unit, name) in [
        ('en och en halv dl mjölk', 1.5, 'dl', 'mjölk'),
        ('två och en halv dl grädde', 2.5, 'dl', 'grädde'),
        ('2 och en halv dl grädde', 2.5, 'dl', 'grädde'),
        ('halvannan liter vatten', 1.5, 'liter', 'vatten'),
      ]) {
        test('"$line" → $quantity $unit $name', () {
          final r = IngredientParser.parseIngredient(line);
          expect(r.quantity, quantity);
          expect(r.unit, unit);
          expect(r.name, name);
        });
      }

      test('"en och en halv" is one amount, not two ingredients', () {
        final parts = IngredientParser.parseCompoundIngredient(
          'en och en halv dl mjölk',
        );
        expect(parts.map((p) => (p.quantity, p.unit, p.name)), [
          (1.5, 'dl', 'mjölk'),
        ]);
      });

      test('a spoken amount after och is its own, not inherited', () {
        final parts = IngredientParser.parseCompoundIngredient(
          'tre ägg och en gul lök',
        );
        expect(parts.map((p) => (p.quantity, p.name)), [
          (3.0, 'ägg'),
          (1.0, 'gul lök'),
        ]);
      });
    });

    group('BUG-10: compound och with explicit quantity', () {
      test('should keep explicit quantity for second part after och', () {
        // "2 ägg och 1 smör" - second part has explicit "1"
        final results = IngredientParser.parseCompoundIngredient(
          '2 ägg och 1 smör',
        );

        expect(results, hasLength(2));
        expect(results[0].quantity, equals(2.0));
        expect(results[0].name, equals('ägg'));
        expect(results[1].quantity, equals(1.0));
        expect(results[1].name, equals('smör'));
      });

      test('should inherit quantity when second part has no explicit qty', () {
        // "2 dl mjölk och grädde" - second part has no number
        final results = IngredientParser.parseCompoundIngredient(
          '2 dl mjölk och grädde',
        );

        expect(results, hasLength(2));
        expect(results[0].quantity, equals(2.0));
        expect(results[0].unit, equals('dl'));
        expect(results[0].name, equals('mjölk'));
        expect(results[1].quantity, equals(2.0));
        expect(results[1].unit, equals('dl'));
        expect(results[1].name, equals('grädde'));
      });

      test('should inherit unit but keep explicit quantity', () {
        // "2 dl mjölk och 3 grädde" - second part has explicit number
        final results = IngredientParser.parseCompoundIngredient(
          '2 dl mjölk och 3 grädde',
        );

        expect(results, hasLength(2));
        expect(results[0].quantity, equals(2.0));
        expect(results[0].unit, equals('dl'));
        expect(results[0].name, equals('mjölk'));
        expect(results[1].quantity, equals(3.0));
        // Unit inherited from first part when second has no unit
        expect(results[1].unit, equals('dl'));
        expect(results[1].name, equals('grädde'));
      });

      test('should not split ingredient without och', () {
        final results = IngredientParser.parseCompoundIngredient('2 dl mjölk');

        expect(results, hasLength(1));
        expect(results[0].quantity, equals(2.0));
        expect(results[0].unit, equals('dl'));
        expect(results[0].name, equals('mjölk'));
      });

      test('should handle empty input', () {
        final results = IngredientParser.parseCompoundIngredient('');

        expect(results, hasLength(1));
        expect(results[0].quantity, equals(1.0));
        expect(results[0].name, equals(''));
      });

      test('BUT-1576: caps och-split fan-out at maxCompoundParts', () {
        // A pathological many-"och" line must not fan out unbounded — each
        // part walks the full Firestore lookup ladder downstream.
        final line = List.generate(20, (i) => 'x$i').join(' och ');
        final results = IngredientParser.parseCompoundIngredient(line);

        expect(results, hasLength(IngredientParser.maxCompoundParts));
        // The cap keeps the FIRST parts (drops the tail).
        expect(results.first.name, equals('x0'));
        expect(
          results.last.name,
          equals('x${IngredientParser.maxCompoundParts - 1}'),
        );
      });

      test('BUT-1576: a normal short och-line is unaffected by the cap', () {
        final results = IngredientParser.parseCompoundIngredient(
          'salt och peppar',
        );

        expect(results, hasLength(2));
        expect(results[0].name, equals('salt'));
        expect(results[1].name, equals('peppar'));
      });
    });

    group('potted herbs (felkartan punkt 3)', () {
      // "1 kruka koriander" used to parse as the name "kruka koriander",
      // which no registry row matches, so one herb row turned every
      // allergen verdict on the recipe to UNKNOWN.
      test('1 kruka koriander → koriander, unit kruka', () {
        final parsed = IngredientParser.parseIngredient('1 kruka koriander');
        expect(parsed.name, 'koriander');
        expect(parsed.unit, 'kruka');
        expect(parsed.quantity, 1.0);
      });

      test('2 krukor basilika and 1 bunt persilja', () {
        expect(
          IngredientParser.parseIngredient('2 krukor basilika').name,
          'basilika',
        );
        expect(
          IngredientParser.parseIngredient('1 bunt persilja').name,
          'persilja',
        );
      });
    });

    group('RegexParseResult model', () {
      test('should create parsed ingredient correctly', () {
        const parsed = RegexParseResult(
          quantity: 2.5,
          unit: 'dl',
          name: 'mjölk',
        );

        expect(parsed.quantity, equals(2.5));
        expect(parsed.unit, equals('dl'));
        expect(parsed.name, equals('mjölk'));
      });

      test('should generate correct key for grouping', () {
        const parsed1 = RegexParseResult(
          quantity: 2.0,
          unit: 'dl',
          name: 'mjölk',
        );
        expect(parsed1.key, equals('dl mjölk'));

        const parsed2 = RegexParseResult(
          quantity: 1.0,
          unit: '',
          name: 'stor lök',
        );
        expect(parsed2.key, equals('stor lök'));
      });

      test('should format toString correctly', () {
        const parsed1 = RegexParseResult(
          quantity: 2.5,
          unit: 'dl',
          name: 'mjölk',
        );
        expect(parsed1.toString(), equals('2.5 dl mjölk'));

        const parsed2 = RegexParseResult(
          quantity: 3.0,
          unit: '',
          name: 'ägg',
        );
        expect(parsed2.toString(), equals('3.0 ägg'));
      });

      test('should implement equality correctly', () {
        const parsed1 = RegexParseResult(
          quantity: 2.0,
          unit: 'dl',
          name: 'mjölk',
        );

        const parsed2 = RegexParseResult(
          quantity: 2.0,
          unit: 'dl',
          name: 'mjölk',
        );

        const parsed3 = RegexParseResult(
          quantity: 3.0,
          unit: 'dl',
          name: 'mjölk',
        );

        expect(parsed1, equals(parsed2));
        expect(parsed1, isNot(equals(parsed3)));
      });

      test('should generate consistent hash codes', () {
        const parsed1 = RegexParseResult(
          quantity: 2.0,
          unit: 'dl',
          name: 'mjölk',
        );

        const parsed2 = RegexParseResult(
          quantity: 2.0,
          unit: 'dl',
          name: 'mjölk',
        );

        expect(parsed1.hashCode, equals(parsed2.hashCode));
      });
    });
  });

  group('IngredientParser.statedQuantity', () {
    String? stated(String line) => IngredientParser.statedQuantity(
      line,
      IngredientParser.parseIngredient(line).quantity,
    );

    test('a line without an amount states none', () {
      expect(stated('salt och peppar'), isNull);
      expect(stated('creme fraiche naturell'), isNull);
    });

    test('written and spoken amounts are kept, whole ones without .0', () {
      expect(stated('2 dl mjölk'), '2');
      expect(stated('1 msk smör'), '1');
      expect(stated('1,5 dl grädde'), '1.5');
      expect(stated('½ tsk salt'), '0.5');
      expect(stated('en lök'), '1');
      expect(stated('tre ägg'), '3');
    });

    test('a strength, a temperature or half a fruit is not "1"', () {
      expect(stated('crème fraiche 17%'), isNull);
      expect(stated('saft av ½ lime'), isNull);
      expect(stated('5-minuterssill'), isNull);
      expect(stated('mjölk 1,5%'), isNull);
      expect(stated('mjölk 1%'), isNull);
      expect(stated('1-minuterssill'), isNull);
    });
  });

  group('amounts written after the name or with a prefix', () {
    RegexParseResult parse(String line) =>
        IngredientParser.parseIngredient(line);

    test('an amount that closes the line belongs to the name before it', () {
      final creme = parse('creme fraiche naturell, 2 dl');
      expect(creme.quantity, 2.0);
      expect(creme.unit, 'dl');
      expect(creme.name, 'creme fraiche naturell');

      expect(parse('potatis 1 kg').name, 'potatis');
      expect(parse('smör, 1,5 msk').quantity, 1.5);
      expect(parse('mjöl, ½ dl').quantity, 0.5);
      expect(parse('socker 1/2 dl').quantity, 0.5);
    });

    test('a line that is only an amount keeps an empty name', () {
      final bare = parse('2 dl');
      expect(bare.quantity, 2.0);
      expect(bare.name, isEmpty);
    });

    test('"ca" before the amount is read past', () {
      expect(parse('ca 2 dl mjölk').quantity, 2.0);
      expect(parse('ca. 3 msk olja').quantity, 3.0);
      expect(parse('cirka 1 1/2 dl grädde').quantity, 1.5);
      expect(parse('ca 20 körsbärstomater').quantity, 20.0);
      expect(parse('ev 2 tsk sambal oelek').quantity, 2.0);
    });

    test('a range is read from its midpoint', () {
      final tomatoes = parse('2-3 tomater');
      expect(tomatoes.quantity, 2.5);
      expect(tomatoes.name, 'tomater');

      final trailing = parse('tomater 2-3 st');
      expect(trailing.quantity, 2.5);
      expect(trailing.name, 'tomater');
    });

    test('a line that starts with an amount keeps it, '
        'whatever closes the line', () {
      expect(parse('½ zucchini, ca 100 g').quantity, 0.5);
      expect(parse('4 bakpotatis, 800 g').quantity, 4.0);
    });

    test('a size word between amount and unit stays in the name', () {
      final salmon = parse('6 tunna skivor rökt lax');
      expect(salmon.quantity, 6.0);
      expect(salmon.unit, 'skivor');
      expect(salmon.name, 'tunna rökt lax');
    });
  });

  group('IngredientParser.writtenAmount', () {
    test('keeps a range or an approximation as written', () {
      expect(IngredientParser.writtenAmount('2-3 tomater'), '2-3');
      expect(IngredientParser.writtenAmount('ca 2 dl mjölk'), 'ca 2');
      expect(IngredientParser.writtenAmount('ca 2-3 dl mjölk'), 'ca 2-3');
      expect(IngredientParser.writtenAmount('ev. 1 1/2 tsk salt'), 'ev. 1 1/2');
      expect(IngredientParser.writtenAmount('0,5-1dl chilisås'), '0,5-1');
    });

    test('a plain amount or none has nothing more to show', () {
      expect(IngredientParser.writtenAmount('2 dl mjölk'), isNull);
      expect(IngredientParser.writtenAmount('1 1/2 dl grädde'), isNull);
      expect(IngredientParser.writtenAmount('salt'), isNull);
      expect(IngredientParser.writtenAmount('5-minuterssill'), isNull);
      expect(IngredientParser.writtenAmount('1msk mjöl'), isNull);
    });
  });

  group('a unit in the description is not the measure', () {
    RegexParseResult parse(String line) =>
        IngredientParser.parseIngredient(line);

    test('after a comma or inside a parenthesis', () {
      final avocado = parse('2 avokador, i bitar');
      expect(avocado.quantity, 2.0);
      expect(avocado.unit, isEmpty);
      expect(avocado.name, contains('avokador'));

      expect(parse('7 gula lökar (ca 900 g)').quantity, 7.0);
    });

    test('the fish keeps its name, so its allergen is highlighted', () {
      final salmon = parse('4 laxfiléer ( ca 500 g )');
      expect(salmon.quantity, 4.0);
      expect(salmon.unit, isEmpty);
      expect(salmon.name, contains('laxfiléer'));
    });

    test('a unit word after the name is no unit', () {
      expect(parse('rödlök i skivor').unit, isEmpty);
    });

    test('a hyphenated word starting with a digit keeps its name', () {
      final herring = parse('5-minuterssill');
      expect(herring.quantity, 1.0);
      expect(herring.name, '5-minuterssill');
    });

    test('a unit right after a spoken amount still counts', () {
      expect(parse('Ett stort knippe bladpersilja').unit, 'knippe');
    });
  });

  test('English metric units are read as the Swedish ones', () {
    for (final (row, quantity, unit, name) in [
      (
        '500 milliliters vegetable stock',
        500.0,
        'milliliter',
        'vegetable stock',
      ),
      ('250 millilitres double cream', 250.0, 'milliliter', 'double cream'),
      ('1/2 litre milk', 0.5, 'liter', 'milk'),
      ('500grams flour', 500.0, 'gram', 'flour'),
      ('2 Kilograms potatoes', 2.0, 'kg', 'potatoes'),
    ]) {
      final parsed = IngredientParser.parseIngredient(row);
      expect(
        (parsed.quantity, parsed.unit, parsed.name),
        (quantity, unit, name),
        reason: row,
      );
    }
  });
}
