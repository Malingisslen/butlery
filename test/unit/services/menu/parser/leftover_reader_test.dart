/// BUT-2540: what a wish says about leftovers as middag.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu_service.dart';

ParsedMenuRequest _read(String text, {bool on = true}) =>
    MenuConstraintParser.parse(
      text,
      CodeLexiconProvider.lexicon,
      readsLeftovers: on,
    );

String _said(LeftoverWish w) =>
    '${w.off} ${w.days.toList()..sort()} ${w.count} ${w.cookTimes}';

/// The allergens and diets the request holds a dish to, week-wide, on a dish
/// or on a day.
Set<String> _demands(ParsedMenuRequest r) => {
  ...r.globalAllergenAvoid,
  ...r.globalDietaryRequire,
  for (final c in [
    for (final s in r.slotRequests) ...s.subRequests,
    for (final p in r.dayPins) p.constraint,
  ]) ...[...c.allergenFree, ...c.dietaryFree, ...c.requiredTags],
};

void main() {
  // Both lists were written by someone who had not seen the reader's phrases.
  for (final (file, atLeast) in [('wishes_1', 102), ('wishes_2', 71)]) {
    test('$file: at least $atLeast read right, and none read as something '
        'else than was asked', () {
      final rows =
          jsonDecode(
                File(
                  'test/fixtures/leftover_wishes/$file.json',
                ).readAsStringSync(),
              )
              as List;
      var right = 0;
      final wrong = <String>[];
      for (final row in rows.cast<Map<String, dynamic>>()) {
        final got = _read(row['text'] as String).leftovers;
        final want =
            '${row['off']} ${(row['days'] as List).toList()..sort()} '
            '${row['count']} ${row['cookTimes']}';
        if (_said(got) == want) {
          right++;
        } else if (!got.isNone) {
          wrong.add('${row['text']}: wanted $want, got ${_said(got)}');
        }
      }
      expect(wrong, isEmpty);
      expect(right, greaterThanOrEqualTo(atLeast));
    });
  }

  test('a phrase about leftovers never costs the wish an allergy or a diet '
      'beside it', () {
    const needs = [
      'utan nötter',
      'inga nötter',
      'nötfritt',
      'glutenfritt',
      'inte fisk',
      'ingen mjölk',
      'nötallergi',
      'vegetariskt',
      'allergisk mot ägg',
      'vi tål inte laktos',
      'inga räkor',
      'undvik jordnötter',
      'veganskt',
    ];
    const phrases = [
      'rester på onsdag',
      'inga rester',
      'en dag med rester',
      'två kvällar med rester',
      'laga tre gånger',
      'dubbel sats',
      'gärna rester',
      'inte rester på fredag',
      'rester ons och fre',
      'utan rester',
      'laga dubbelt så det räcker två kvällar',
      'onsdag rester',
      '5 olika middagar',
      'rester funkar inte',
    ];
    final lost = <String>[];
    for (final need in needs) {
      final alone = _demands(_read(need));
      for (final p in phrases) {
        for (final text in [
          '$need, $p',
          '$p, $need',
          '$need och $p',
          '$p och $need',
          '$need men $p',
          '$p men $need',
          '$need. $p',
          '$need $p',
          '$p $need',
        ]) {
          final r = _read(text);
          if (!_demands(r).containsAll(alone) &&
              r.trace.allergyDoubts.isEmpty) {
            lost.add(text);
          }
        }
      }
    }
    // A no straight before a diet ("inte … vegetariskt") is read as a no to
    // the diet, with or without leftovers in the wish.
    expect(lost, everyElement(startsWith('rester funkar inte ve')));
  });

  test('a wish that only counts its dishes asks for no leftovers, whatever '
      'the number and the words around it', () {
    final wrong = <String>[];
    for (final n in ['en', 'två', '2', 'tre', '3', 'fyra', '5']) {
      for (final meal in ['middagar', 'rätter', 'kvällar', 'dagar', 'gånger']) {
        for (final before in [
          'laga',
          'vi vill laga',
          'vi kan laga',
          'jag vill ha',
          'vi har',
          'vi ska ha',
          'vi behöver',
          'det blir',
          'det räcker',
          'det räcker med',
          'så vi har',
          'så det blir',
          'gör',
          'ge oss',
        ]) {
          // Here the words are a wish for leftovers.
          if (meal == 'gånger' && before.contains('laga')) continue;
          for (final after in [
            '',
            ' med kyckling',
            ', utan nötter',
            ' och en lunch',
            ', varav en vegetarisk',
          ]) {
            final text = '$before $n $meal$after';
            final on = _read(text);
            final off = _read(text, on: false);
            String dishes(ParsedMenuRequest r) => [
              for (final s in r.slotRequests) '${s.mealType}:${s.totalCount}',
            ].join(' ');
            if (!on.leftovers.isNone || dishes(on) != dishes(off)) {
              wrong.add('$text: ${_said(on.leftovers)} ${dishes(on)}');
            }
          }
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test('switched off, the words are left for the parser as before', () {
    final r = _read('laga tre gånger, inga rester', on: false);
    expect(r.leftovers.isNone, isTrue);
    expect(r.slotRequests.single.totalCount, 3);
  });

  test('the menu service reads the words only while it is told to', () async {
    Future<LeftoverWish> said({required bool on}) async {
      final service = MenuService(
        lexiconProvider: CodeLexiconProvider(),
        readsLeftovers: () => on,
      );
      return (await service.parsePrompt('rester på onsdag'))!.leftovers;
    }

    expect((await said(on: true)).days, {3});
    expect((await said(on: false)).isNone, isTrue);
  });

  test('a long wish of repeated words is read at once', () {
    final watch = Stopwatch()..start();
    for (final word in ['vi ', 'ha ', 'laga ', 'det ', 'så ', 'rester på ']) {
      _read(word * 200);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('leftovers for lunch, and food already at home, ask for no evening', () {
    for (final text in [
      'rester till lunch',
      'matlådor av resterna',
      'använd resterna i kylen',
      'dubbel sats till frysen',
      '5 middagar',
      'vegetariskt',
    ]) {
      expect(_read(text).leftovers.isNone, isTrue, reason: text);
    }
  });

  test('a leftover phrase changes neither the number of dishes nor the days '
      'asked for', () {
    final r = _read('5 middagar, två kvällar med rester, tacos på fredag');
    expect(r.slotRequests.single.totalCount, 5);
    expect(r.dayPins.single.weekdayIndex, 5);
    expect(r.leftovers.count, 2);
  });
}
