import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async => lex = await const CodeLexiconProvider().load());

  test('id is weekday-meal and the map round-trips', () {
    const rule = RecurringDayRule(
      day: DayOfWeek.mon,
      meal: MealSlot.middag,
      text: 'Fisk',
    );
    expect(rule.id, '1-middag');
    final map = RecurringDayRules.toFirestoreMap([rule]);
    expect(map, {
      '1-middag': {'text': 'Fisk', 'paused': false},
    });
    expect(RecurringDayRules.fromFirestoreMap(map), [rule]);
  });

  test('need is written only when set, sorted and unique', () {
    final read = RecurringDayRules.fromFirestoreMap({
      '2-lunch': {
        'text': 'Fisk, anpassad kost',
        'need': ['nuts', 'gluten', 'nuts'],
      },
    });
    expect(read.single.need, ['gluten', 'nuts']);
    expect(read.single.toFirestore()['need'], ['gluten', 'nuts']);
  });

  test('a bad cell is skipped without hiding the others', () {
    final read = RecurringDayRules.fromFirestoreMap({
      '1-middag': {'text': 'Fisk'},
      '9-middag': {'text': 'Fisk'},
      '2-frukost': {'text': 'Fisk'},
      '3-lunch': 'nope',
      '4-lunch': {'text': ''},
      'x': {'text': 'Fisk'},
    });
    expect(read.map((r) => r.id), ['1-middag']);
  });

  test('fixedDays wins over the legacy list, even when empty', () {
    final legacy = [
      {'weekday': 1, 'meal': 'middag', 'kind': 'quick', 'value': ''},
    ];
    expect(
      RecurringDayRules.fromDocument({
        'fixedDays': <String, dynamic>{},
        'recurringDayRules': legacy,
      }),
      isEmpty,
    );
    expect(
      RecurringDayRules.fromDocument({'recurringDayRules': legacy}),
      hasLength(1),
    );
  });

  test('every v1 translation reads ok', () {
    Map<String, dynamic> row(String kind, String value, {bool quick = false}) =>
        {
          'weekday': 1,
          'meal': 'middag',
          'kind': kind,
          'value': value,
          'quick': quick,
          'paused': true,
        };
    final rows = {
      'Fisk': row('proteinCategory', 'fish'),
      'Tacos': row('tag', 'taco'),
      'Vegetariskt': row('dietary', 'vegetarisk'),
      'Pasta': row('tag', 'pasta-dish'),
      'Soppa': row('tag', 'soppa'),
      'Kyckling': row('proteinCategory', 'poultry'),
      'Snabbt': row('quick', ''),
      'Fisk, snabbt': row('proteinCategory', 'fish', quick: true),
    };
    for (final e in rows.entries) {
      final rule = RecurringDayRules.fromLegacyList([e.value]).single;
      expect(rule.text, e.key);
      expect(rule.paused, isTrue);
      final reading = FixedDayReader.read(rule.text, rule.meal, lex);
      expect(reading.isOk, isTrue, reason: e.key);
    }
  });

  test('all 21 cells read', () {
    final map = {
      for (final d in DayOfWeek.values)
        for (final m in MealSlot.values)
          '${d.isoWeekday}-${m.name}': {
            'text': 'Fisk',
          },
    };
    expect(RecurringDayRules.fromFirestoreMap(map), hasLength(21));
  });

  test('a key that is not its own cell id is skipped', () {
    final read = RecurringDayRules.fromFirestoreMap({
      '01-middag': {'text': 'Fisk'},
      '+1-lunch': {'text': 'Fisk'},
      '2-middag': {'text': 'Soppa'},
    });
    expect(read.map((r) => r.id), ['2-middag']);
  });

  test('an unreadable v1 row is skipped and the others stay', () {
    Map<String, dynamic> row(int weekday, String meal, String kind, String v) =>
        {'weekday': weekday, 'meal': meal, 'kind': kind, 'value': v};
    final read = RecurringDayRules.fromLegacyList([
      row(1, 'middag', 'proteinCategory', 'fish'),
      row(1, 'middag', 'tag', 'taco'),
      row(8, 'middag', 'tag', 'taco'),
      row(2, 'ovrigt', 'tag', 'taco'),
      row(3, 'lunch', 'tag', 'unknown-food'),
      'junk',
      row(4, 'lunch', 'dietary', 'vegetarisk'),
    ]);
    expect(read.map((r) => '${r.id}:${r.text}'), [
      '1-middag:Fisk',
      '4-lunch:Vegetariskt',
    ]);
  });
}
