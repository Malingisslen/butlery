/// BUT-2483: which ingredient lines may be answered by the household, and the
/// key an answer is stored under.
library;

import 'package:butlery/models/ingredient_meanings.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/composite_food.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the key is the whole name without amount and unit', () {
    for (final (row, key) in [
      ('zhoug', 'zhoug'),
      ('2 msk zhoug', 'zhoug'),
      ('2-3 msk Zhoug', 'zhoug'),
      ('1 1/2 dl zhoug', 'zhoug'),
      ('½ dl zhoug', 'zhoug'),
      ('ca 200 g zhoug', 'zhoug'),
      ('200g zhoug', 'zhoug'),
      ('zhoug 200 g', 'zhoug'),
      ('1 burk stark zhoug', 'stark_zhoug'),
      ('2 dl röd zhoug', 'röd_zhoug'),
      ('2 dl crème zhoug', 'creme_zhoug'),
      ('1 dl 40 % zhoug', '40_zhoug'),
    ]) {
      test('"$row"', () {
        expect(HouseholdMeaningKey.of(row), key);
        expect(IngredientMeanings.keyShape.hasMatch(key), isTrue);
      });
    }

    test('a percentage at the front is no amount', () {
      final key = HouseholdMeaningKey.of('40 % zhoug');
      expect(key, isNot(HouseholdMeaningKey.of('zhoug')));
    });

    test('lines that differ in a word have different keys', () {
      expect(
        HouseholdMeaningKey.of('2 dl stark zhoug'),
        isNot(HouseholdMeaningKey.of('2 dl zhoug')),
      );
    });
  });

  group('a line that says more than one name has no key', () {
    for (final row in [
      '',
      '2 dl',
      '2 dl zhoug, hackad',
      '2 dl zhoug (stark)',
      'zhoug och salt',
      'zhoug eller pesto',
      'zhoug samt salt',
      'zhoug/pesto',
      'zhoug + salt',
      'zhoug & salt',
      'zhoug - stark',
      'zhoug: stark',
      '1 burk (400 g) zhoug',
      '2 burkar à 400 g zhoug',
      'glutenfri zhoug',
      'mjölkfri zhoug',
      'laktosfri zhoug',
      'zhoug utan nötter',
      'vegansk zhoug',
      'växtbaserad zhoug',
      'nötfri mix',
      'zhoug (valfritt)',
      '1 dl zhoug 2 msk salt',
      'margarin istället för smör',
      'pesto i stället för tomatsås',
      'sås respektive dressing',
      'gojibär o mandel',
      'wokmix med cashewnötter',
      'zhoug m salt',
      'zhoug inkl nötter',
      'zhoug u nötter',
      'zhoug i olja',
      'zhoug på nötter',
      'zhoug av mandel',
      'zhoug typ pesto',
      'zhoug gärna pesto',
      'annan zhoug',
      'zhoug with nuts',
      'zhoug instead of pesto',
      'zhoug in oil',
      'zhoug även mirepoix',
      'zhoug x mirepoix',
    ]) {
      test('"$row"', () => expect(HouseholdMeaningKey.of(row), isNull));
    }

    test('a name whose key would lose letters', () {
      expect(HouseholdMeaningKey.of('2 dl 味噌'), isNull);
      expect(HouseholdMeaningKey.of('2 dl жоуг'), isNull);
    });

    test('a name with a key longer than the rules allow', () {
      expect(HouseholdMeaningKey.of('zhoug' * 12), 'zhoug' * 12);
      expect(HouseholdMeaningKey.of('${'zhoug' * 12}x'), isNull);
    });
  });

  group('a composite food, by the key alone', () {
    const dishes = [
      ...['räksallad', 'räksalladen', 'räksallader', 'skagenröra'],
      ...['skagenröror', 'fisksoppan', 'köttgrytor', 'räkcocktailen'],
      ...['leverpastejer', 'svampstuvningar', 'baconpajen', 'matlåda'],
      ...['potatisgratängen', 'grönsakswokar', 'sojabiffar', 'hamburgare'],
      ...['pokébowl', 'smörgåstårtan', 'currysåser', 'kryddmix'],
      ...['kryddpasta', 'laksapasta', 'soppbas', 'smaktärningar', 'rubpulver'],
    ];
    test('in every inflection, and however the line writes it', () {
      for (final dish in dishes) {
        final keys = {
          for (final row in [
            dish,
            '200 g $dish.',
            '1 burk "$dish"',
            "2 förp '${dish.toUpperCase()}'",
            '$dish!',
            '$dish 200 g',
          ])
            HouseholdMeaningKey.of(row),
        };
        expect(keys, hasLength(1), reason: dish);
        expect(CompositeFood.isNamedIn(keys.single!), isTrue, reason: dish);
      }
    });

    test('a food something was put on or in', () {
      for (final row in [
        'panerad zhoug',
        'kryddat zhoug',
        'fyllda zhouger',
        'blandade zhouger',
        'marinerad zhoug',
        'breaded zhoug',
      ]) {
        expect(
          CompositeFood.isNamedIn(HouseholdMeaningKey.of(row)!),
          isTrue,
          reason: row,
        );
      }
    });

    test('not a plain food', () {
      for (final key in [
        ...['zhoug', 'färsk_zhoug', 'kakao', 'körsbärstomat', 'salladslök'],
        ...['rabarber', 'halloumi', 'kikärtor', 'pandanblad', 'quinoa'],
      ]) {
        expect(CompositeFood.isNamedIn(key), isFalse, reason: key);
      }
    });
  });

  test('the stamp changes with what a verdict reads, and only then', () {
    IngredientData row({
      String group = 'spice/other',
      Set<String> properties = const {'vegan-friendly', 'plant-based'},
    }) => IngredientData(
      id: 'zhoug',
      swedish: 'zhoug',
      english: 'zhoug',
      group: group,
      properties: properties,
    );
    final stamp = HouseholdMeaningKey.stamp(row());
    expect(stamp, matches(RegExp(r'^zhoug#[0-9a-f]{16}$')));
    expect(
      HouseholdMeaningKey.stamp(
        row(properties: {'plant-based', 'vegan-friendly'}),
      ),
      stamp,
    );
    expect(
      HouseholdMeaningKey.stamp(row(properties: {'plant-based'})),
      isNot(stamp),
    );
    expect(
      HouseholdMeaningKey.stamp(row(group: 'other/nut-seed/seed')),
      isNot(stamp),
    );
  });
}
