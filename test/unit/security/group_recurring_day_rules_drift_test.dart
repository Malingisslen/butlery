/// BUT-2490: fixed days are checked in three places that must agree: the app
/// (`RecurringDayRules`, `FixedDayText`, `FixedDayReader`), the
/// `setGroupRecurringDayRules` callable
/// (`functions/src/groups/recurring-day-rules.ts`) for a group, and
/// `firestore.rules` for a user's own settings. This reads the TypeScript and
/// the rules as text and fails when a copy disagrees with the app: a cell the
/// app writes that a server refuses makes every save of it fail, and one a
/// server accepts that the app drops makes a stored cell invisible.
///
/// It also pins the stored cell's keys, so a cell never gains an author, a
/// uid or a timestamp without this file going red.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_text.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

import 'rules_source.dart';

const _tsPath = 'functions/src/groups/recurring-day-rules.ts';
const _rulesPath = 'firestore.rules';

/// The quoted strings in the `[...] as const` array named [name].
List<String> _tsStringArray(String ts, String name) {
  final match = RegExp(
    r'export\s+const\s+' + name + r'\s*=\s*\[([\s\S]*?)\]\s*as\s+const',
  ).firstMatch(ts);
  expect(match, isNotNull, reason: '$name is gone from $_tsPath');
  return RegExp(
    r'"([^"]*)"',
  ).allMatches(match!.group(1)!).map((m) => m.group(1)!).toList();
}

int _tsInt(String ts, String name) {
  final match = RegExp(
    r'export\s+const\s+' + name + r'\s*=\s*(\d+)\s*;',
  ).firstMatch(ts);
  expect(match, isNotNull, reason: '$name is gone from $_tsPath');
  return int.parse(match!.group(1)!);
}

/// The source of the regex literal `export const [name] = /.../;`.
String _tsRegex(String ts, String name) {
  final match = RegExp(
    r'export\s+const\s+' + name + r'\s*=\s*/(.+)/[a-z]*\s*;',
  ).firstMatch(ts);
  expect(match, isNotNull, reason: '$name is gone from $_tsPath');
  return match!.group(1)!;
}

String _rulesFunction(String rules, String name) {
  final start = rules.indexOf(RegExp(r'function\s+' + name + r'\s*\('));
  expect(start, isNot(-1), reason: '$name is gone from $_rulesPath');
  final end = rules.indexOf(RegExp(r'\n\s*}\s*\n'), start);
  return rules.substring(start, end);
}

/// A rules string literal for [source]: one backslash is written as two.
String _rulesLiteral(String source) => source.replaceAll(r'\', r'\\');

List<String> get _appKeys => [
  for (final day in DayOfWeek.values)
    for (final meal in MealSlot.values) RecurringDayRule.idFor(day, meal),
];

void main() {
  final ts = withoutCStyleComments(File(_tsPath).readAsStringSync());
  final rules = withoutCStyleComments(File(_rulesPath).readAsStringSync());

  group('stored cell', () {
    test('a personal cell is exactly text and paused', () {
      const rule = RecurringDayRule(
        day: DayOfWeek.fri,
        meal: MealSlot.middag,
        text: 'Tacos',
      );
      expect(rule.toFirestore().keys.toSet(), {'text', 'paused'});
    });

    test('a group cell with a demand adds only need: no author, uid or '
        'timestamp', () {
      const rule = RecurringDayRule(
        day: DayOfWeek.fri,
        meal: MealSlot.middag,
        text: 'Tacos, anpassad kost',
        need: ['gluten'],
      );
      expect(rule.toFirestore().keys.toSet(), {'text', 'paused', 'need'});
    });
  });

  group('callable (TypeScript)', () {
    test('MAX_FIXED_DAYS equals RecurringDayRules.maxRules', () {
      expect(_tsInt(ts, 'MAX_FIXED_DAYS'), RecurringDayRules.maxRules);
    });

    test('FIXED_DAY_TEXT_MAX equals FixedDayText.maxLength', () {
      expect(_tsInt(ts, 'FIXED_DAY_TEXT_MAX'), FixedDayText.maxLength);
    });

    test('FIXED_DAY_TEXT_PATTERN equals FixedDayText.allowedPattern', () {
      expect(
        _tsRegex(ts, 'FIXED_DAY_TEXT_PATTERN'),
        FixedDayText.allowedPattern.pattern,
      );
    });

    test('FIXED_DAY_URL_GUARD refuses what the app refuses', () {
      expect(_tsRegex(ts, 'FIXED_DAY_URL_GUARD'), r'[A-Za-z0-9]\.[A-Za-z]');
      expect(FixedDayText.isValid('www.x.se'), isFalse);
      expect(FixedDayText.isValid('pasta 1.5 dl'), isTrue);
    });

    test('FIXED_DAY_KEYS equals DayOfWeek x MealSlot', () {
      final keys = _tsStringArray(ts, 'FIXED_DAY_KEYS');
      expect(keys, hasLength(RecurringDayRules.maxRules));
      expect(keys.toSet(), _appKeys.toSet());
    });

    test('ALLERGEN_KEYS equals AllergenPreferenceOptions.allergens', () {
      final keys = _tsStringArray(ts, 'ALLERGEN_KEYS');
      expect(keys, hasLength(AllergenPreferenceOptions.allergens.length));
      expect(keys.toSet(), AllergenPreferenceOptions.allergens.keys.toSet());
    });

    test(
      'GROUP_ALLERGEN_WORDS equals the code lexicon allergen-free stems',
      () async {
        final lexicon = await const CodeLexiconProvider().load();
        final words = _tsStringArray(ts, 'GROUP_ALLERGEN_WORDS');
        final stems = lexicon
            .of(LexiconCategory.allergenFreeStems)
            .keys
            .toSet();
        expect(words, hasLength(stems.length));
        expect(words.toSet(), stems);
      },
    );

    test('GROUP_NEED_PHRASE equals FixedDayReader.groupPhrase', () {
      final match = RegExp(
        r'export\s+const\s+GROUP_NEED_PHRASE\s*=\s*"([^"]*)"\s*;',
      ).firstMatch(ts);
      expect(match, isNotNull, reason: 'GROUP_NEED_PHRASE is gone');
      expect(match!.group(1), FixedDayReader.groupPhrase);
      expect(
        ts,
        contains('anpassad +kost'),
        reason: 'the phrase test must spell the same phrase',
      );
    });

    test('a group cell may carry text, paused and need; a personal cell '
        'text and paused', () {
      final match = RegExp(
        r'const\s+allowed\s*=\s*mode\.group\s*\?\s*\[([^\]]*)\]\s*:\s*\[([^\]]*)\]',
      ).firstMatch(ts);
      expect(match, isNotNull, reason: 'the cell key lists are gone');
      Set<String> quoted(String s) =>
          RegExp(r'"([^"]*)"').allMatches(s).map((m) => m.group(1)!).toSet();
      expect(quoted(match!.group(1)!), {'text', 'paused', 'need'});
      expect(quoted(match.group(2)!), {'text', 'paused'});
    });

    // The v1 check stays while older apps can call it; every row it accepts
    // must still be translated by this app.
    test(
      'every v1 food the server accepts is translated by fromLegacyList',
      () {
        final block = RegExp(
          r'export\s+const\s+RECURRING_FOODS\s*=\s*\[([\s\S]*?)\]\s*as\s+const',
        ).firstMatch(ts);
        expect(
          block,
          isNotNull,
          reason: 'RECURRING_FOODS is gone from $_tsPath',
        );
        final foods = RegExp(
          r'\{\s*kind:\s*"(\w+)",\s*value:\s*"([^"]*)"\s*\}',
        ).allMatches(block!.group(1)!).toList();
        expect(foods, isNotEmpty);
        for (final f in foods) {
          final rules = RecurringDayRules.fromLegacyList([
            {
              'id': '1-middag',
              'weekday': 1,
              'meal': 'middag',
              'kind': f.group(1),
              'value': f.group(2),
              'quick': false,
              'paused': false,
            },
          ]);
          expect(rules, hasLength(1), reason: '${f.group(1)}/${f.group(2)}');
        }
        final quick = RecurringDayRules.fromLegacyList([
          {
            'id': '1-lunch',
            'weekday': 1,
            'meal': 'lunch',
            'kind': 'quick',
            'value': '',
            'quick': true,
            'paused': false,
          },
        ]);
        expect(quick, hasLength(1), reason: 'a v1 quick row');
      },
    );
  });

  group('firestore.rules (a user\'s own settings)', () {
    test('the map allows exactly DayOfWeek x MealSlot', () {
      final body = _rulesFunction(rules, 'fixedDaysMapOk');
      final list = RegExp(
        r'm\.keys\(\)\.hasOnly\(\[([\s\S]*?)\]\)',
      ).firstMatch(body);
      expect(list, isNotNull, reason: 'the key list is gone');
      final keys = RegExp(
        r"'([^']*)'",
      ).allMatches(list!.group(1)!).map((m) => m.group(1)!).toList();
      expect(keys, hasLength(RecurringDayRules.maxRules));
      expect(keys.toSet(), _appKeys.toSet());
    });

    test('every key is checked by fixedDayOk', () {
      final body = _rulesFunction(rules, 'fixedDaysMapOk');
      for (final key in _appKeys) {
        expect(
          body,
          contains("fixedDayOk(m.get('$key',"),
          reason: '$key is not checked',
        );
      }
    });

    test('a cell is text and paused, text bounded as FixedDayText', () {
      final body = _rulesFunction(rules, 'fixedDayOk');
      expect(body, contains("c.keys().hasOnly(['text', 'paused'])"));
      final pattern = FixedDayText.allowedPattern.pattern;
      expect(
        pattern.endsWith(r']+$'),
        isTrue,
        reason: 'the rules pattern bounds the length in the quantifier',
      );
      final bounded =
          '${pattern.substring(0, pattern.length - 2)}'
          '{1,${FixedDayText.maxLength}}\$';
      expect(body, contains("c.text.matches('${_rulesLiteral(bounded)}')"));
      expect(body, contains("!c.text.matches('.*[A-Za-z0-9][.][A-Za-z].*')"));
      expect(body, contains("c.get('paused', false) is bool"));
    });

    test('create and a changing update both check the map', () {
      final block = rulesBlock(rules, 'match /settings/{settingId}');
      expect(block, isNotNull, reason: 'the settings block is gone');
      final create = RegExp(
        r'allow create:[\s\S]*?;',
      ).firstMatch(block!)!.group(0)!;
      final update = RegExp(
        r'allow update:[\s\S]*?;',
      ).firstMatch(block)!.group(0)!;
      expect(create, contains('fixedDaysBounded()'));
      expect(
        update,
        contains("(!settingsChanged(['fixedDays']) || fixedDaysBounded())"),
      );
    });
  });
}
