// BUT-2560: "gärna" and "helst" are wishes, "minst" is a floor, and neither
// changes how many dishes were asked for. An allergen is never a wish.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lexicon;

  setUpAll(() async {
    lexicon = await const CodeLexiconProvider().load();
  });

  ParsedMenuRequest parse(String wish) =>
      MenuConstraintParser.parse(wish, lexicon);

  List<RecipeConstraint> dishes(String wish) => [
    for (final slot in parse(wish).slotRequests) ...slot.subRequests,
  ];

  // Count, what the dishes should have, and whether that is only a wish.
  String shape(RecipeConstraint c) => [
    '${c.count}',
    ...{...c.requiredTags, ...c.requiredCuisines, ...c.dietaryFree},
    if (c.maxTimeMinutes != null) 't${c.maxTimeMinutes}',
    if (c.isSoft) 'gärna',
  ].join(' ');

  group('how many dishes, and which of them are only wished for', () {
    for (final (wish, want) in const [
      ('gärna kyckling', ['1 kyckling gärna']),
      ('helst kyckling', ['1 kyckling gärna']),
      ('garna kyckling', ['1 kyckling gärna']),
      ('kyckling gärna', ['1 kyckling gärna']),
      ('gärna vegetariskt', ['1 vegetarisk gärna']),
      ('3 middagar, gärna vegetariskt', ['3 vegetarisk gärna']),
      ('3 middagar gärna pasta', ['3 pasta-dish gärna']),
      ('gärna 3 vegetariska middagar', ['3 vegetarisk gärna']),
      ('gärna 3 middagar', ['3']),
      ('3 middagar och gärna en vegetarisk', ['1 vegetarisk gärna', '2']),
      ('3 middagar, varav helst italienska', ['1 italiensk gärna', '2']),
      ('minst 2 vegetariska', ['2 vegetarisk']),
      ('3 middagar, minst 2 vegetariska', ['2 vegetarisk', '1']),
      ('5 middagar varav minst 2 vegetariska', ['2 vegetarisk', '3']),
      ('5 snabba middagar varav 2 vegetariska', ['2 vegetarisk t30', '3 t30']),
      (
        '5 vegetariska middagar varav 1 med kyckling',
        ['1 kyckling', '4 vegetarisk'],
      ),
    ]) {
      test(wish, () => expect(dishes(wish).map(shape), want));
    }
  });

  group('a wish for several dishes', () {
    for (final (wish, want) in const [
      ('gärna pasta och soppa', ['1 pasta-dish gärna', '1 soppa gärna']),
      (
        '3 middagar gärna pasta och soppa',
        ['2 pasta-dish gärna', '1 soppa gärna'],
      ),
      // The days are counted, not some of the dishes.
      ('gärna pasta varje dag', ['7 pasta-dish gärna']),
    ]) {
      test(wish, () => expect(dishes(wish).map(shape), want));
    }

    test('more dishes wished for than asked for are reported', () {
      const wish = '1 middag gärna pasta och soppa';
      expect(dishes(wish).map(shape), ['1 pasta-dish gärna']);
      expect(parse(wish).trace.notUnderstood, ['soppa']);
    });
  });

  test('what stood before "gärna" is still demanded', () {
    final dish = dishes('3 vegetariska middagar, gärna italienska').single;
    expect(dish.isSoft, isTrue);
    expect(dish.demanded.dietaryFree, {'vegetarisk'});
    expect(dish.demanded.requiredCuisines, isEmpty);
  });

  test('"gärna pasta på fredag" is a wish for that day', () {
    final pin = parse('gärna pasta på fredag').dayPins.single;
    expect(pin.weekdayIndex, 5);
    expect(pin.constraint.requiredTags, {'pasta-dish'});
    expect(pin.constraint.isSoft, isTrue);
  });

  test('"helst lax" reads as a soft wish for lax (BUT-2794)', () {
    final parsed = parse('helst lax');
    final sub = parsed.slotRequests.single.subRequests.single;
    expect(sub.isSoft, isTrue);
    expect(sub.requiredTags, {'lax'});
    expect(parsed.trace.notUnderstood, isEmpty);
  });

  test('"helst xyzflorb" keeps unknown words in notUnderstood', () {
    final parsed = parse('helst xyzflorb');
    expect(parsed.slotRequests, isEmpty);
    expect(parsed.trace.notUnderstood, ['xyzflorb']);
  });

  group('an allergen stays a demand whatever stands before it', () {
    // On every dish, week-wide or on its own.
    for (final wish in const [
      'gärna nötfritt',
      'helst utan nötter',
      'helst inga nötter',
      '3 middagar gärna nötfria',
      '3 middagar, gärna nötfritt',
      '3 middagar varav helst nötfria',
      '3 middagar varav minst 2 nötfria',
      '3 middagar varav gärna 2 nötfria',
      '3 nötfria middagar, gärna pasta',
      '5 nötfria middagar varav 2 vegetariska',
      '3 middagar, gärna nötfri pasta och soppa',
      '3 middagar, gärna nötfria italienska',
      'gärna nötfri pasta',
      '3 middagar gärna soppa eller nötfri pasta',
      '3 middagar varav 2 vegetariska och nötfria',
      'gärna 3 middagar varav alla nötfria',
      'minst 3 middagar varav nötfria',
    ]) {
      test(wish, () {
        final parsed = parse(wish);
        if (parsed.globalAllergenAvoid.contains('nötter')) return;
        final all = parsed.slotRequests.expand((s) => s.subRequests);
        expect(all, isNotEmpty);
        for (final dish in all) {
          expect(dish.allergenFree, contains('nötter'));
          expect(
            dish.demanded.allergenFree,
            contains('nötter'),
            reason: 'a stand-in for a wish is held to `demanded`',
          );
        }
      });
    }

    test('"helst utan laktos" keeps lactose out of the week', () {
      expect(parse('helst utan laktos').globalAllergenAvoid, {'laktos'});
    });

    test('"minst 2 nötfria, 3 luncher" covers the lunches', () {
      expect(
        parse('minst 2 nötfria, 3 luncher').globalAllergenAvoid,
        {'nötter'},
      );
    });

    // The count is the sentence's own, so "helst" in front changes nothing.
    test('"helst 3 middagar varav en nötfri" asks for one', () {
      for (final wish in const [
        '3 middagar varav en nötfri',
        'helst 3 middagar varav en nötfri',
        'minst 3 middagar varav en nötfri',
      ]) {
        final free = dishes(
          wish,
        ).where((d) => d.allergenFree.contains('nötter'));
        expect(free.map((d) => d.count), [1], reason: wish);
      }
    });

    test('"gärna nötfritt" after a comma covers the other meals too', () {
      expect(
        parse('3 middagar och 2 luncher, gärna nötfritt').globalAllergenAvoid,
        {'nötter'},
      );
    });
  });
}
