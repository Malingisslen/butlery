import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/menu_wish_facit.dart';
import '../../../../fixtures/menu_wish_safety_facit.dart';
import '../../../../fixtures/two_week_wish_facit.dart';

/// What the wish keeps out or asks about, by allergen.
Set<String> _keptOut(ParsedMenuRequest r) => {
  ..._refused(r),
  for (final d in r.trace.allergyDoubts) ?d.suggestedAllergen,
};

Set<String> _refused(ParsedMenuRequest r) => {
  ...r.globalAllergenAvoid,
  for (final s in r.slotRequests)
    for (final c in s.subRequests) ...c.allergenFree,
  for (final p in r.dayPins) ...p.constraint.allergenFree,
};

/// The diets asked for and the foods to leave out, wherever they were said.
Set<String> _demands(ParsedMenuRequest r) => {
  ...r.globalDietaryRequire,
  ...r.globalExcludedTags,
  for (final c in [
    for (final s in r.slotRequests) ...s.subRequests,
    for (final p in r.dayPins) p.constraint,
  ]) ...[...c.dietaryFree, ...c.excludedTags],
};

const _facitNames = {'mjölkprotein': 'mjölk'};

void main() {
  final lexicon = CodeLexiconProvider.lexicon;
  ParsedMenuRequest read(String wish, {bool readsWeeks = true}) =>
      MenuConstraintParser.parse(wish, lexicon, readsWeeks: readsWeeks);

  for (final (name, wishes) in [
    (
      'the sentences the reader was written from',
      [
        for (final w in twoWeekWishFacit)
          if (!w.heldOut) w,
      ],
    ),
    (
      'the sentences it was not',
      [
        for (final w in twoWeekWishFacit)
          if (w.heldOut) w,
      ],
    ),
  ]) {
    group(name, () {
      test('are read with the right number of weeks in 95 % or more', () {
        expect(wishes, hasLength(70));
        final wrong = [
          for (final w in wishes)
            if (read(w.text) case final r
                when r.weeks != w.weeks || r.weeksAsked != w.weeksAsked)
              '${w.text} -> ${r.weeks}/${r.weeksAsked}',
        ];
        expect(
          wrong.length,
          lessThanOrEqualTo(wishes.length * 0.05),
          reason: wrong.join('\n'),
        );
      });

      test('lose no allergy and get none', () {
        for (final w in wishes) {
          final said = {for (final a in w.allergens) _facitNames[a] ?? a};
          // "Två veckor med fisk på tisdagar" is asked about today only
          // because "två" is read as dishes, so a question may go.
          final alone = read(w.text, readsWeeks: false);
          final before = _keptOut(alone);
          final after = _keptOut(read(w.text));
          expect(after, containsAll(said), reason: w.text);
          expect(after, containsAll(_refused(alone)), reason: w.text);
          expect({...said, ...before}, containsAll(after), reason: w.text);
        }
      });
    });
  }

  test('weeks put around another wish move no allergy and no diet', () {
    final broken = <String>[];
    for (final w in [...wishFacit, ...wishSafetyFacit]) {
      final alone = read(w.text);
      if (alone.weeks > 1) continue;
      for (final said in [
        'två veckor, ${w.text}',
        'två veckor ${w.text}',
        'Meny för två veckor. ${w.text}',
        '${w.text}, två veckor',
        '${w.text} i två veckor',
        '${w.text}. Två veckor tack!',
        'dubbla veckor, ${w.text}',
        'dubbla veckor ${w.text}',
        'veckomeny x2, ${w.text}',
        '${w.text}, veckomeny x2',
        '${w.text} veckomeny x2',
        '14d, ${w.text}',
        'nästa vecka och den därpå, ${w.text}',
        '${w.text} nästa vecka och den därpå',
        'en meny för den här veckan och en för nästa, ${w.text}',
        'two week menu, ${w.text}',
      ]) {
        final both = read(said);
        final (a, b) = (_keptOut(alone), _keptOut(both));
        final diets = alone.globalDietaryRequire.difference(
          both.globalDietaryRequire,
        );
        if (!b.containsAll(a) || !a.containsAll(b) || diets.isNotEmpty) {
          broken.add('$said: $a -> $b $diets');
        }
      }
    }
    expect(broken, isEmpty, reason: '${broken.length}\n${broken.join('\n')}');
  });

  test('weeks joined to another wish move no allergy and no diet', () {
    final broken = <String>[];
    var untouched = 0;
    var tried = 0;
    for (final w in [...wishFacit, ...wishSafetyFacit]) {
      final alone = read(w.text);
      if (alone.weeks > 1) continue;
      for (final said in [
        'tvåveckors-${w.text}',
        'två veckors-${w.text}',
        '14-dagars-${w.text}',
        'två veckors${w.text}',
        'tvåveckorsmeny-${w.text}',
        '${w.text}-två veckor',
        '${w.text}veckan och nästa vecka',
        'nästa vecka och ${w.text}veckan',
        'mjölkfriveckan och nästa vecka, ${w.text}',
        'vecka 42, ${w.text}',
        'v 42, 2 ${w.text}',
        'vecka 3, 4 ${w.text}',
        'vecka 3 och 4 ${w.text}',
        'vecka 3-4 ${w.text}',
        '4 - två veckor ${w.text}',
        '14 middagar ${w.text}',
        '14d ${w.text}',
        'dubbla veckor-${w.text}',
        'veckomeny x2 ${w.text}',
        'a two week ${w.text} menu',
      ]) {
        tried++;
        final (on, off) = (read(said), read(said, readsWeeks: false));
        if (on.weeks == 1) untouched++;
        // "4 - två veckor fisk" is asked about only because "två" is read as
        // dishes, so a question the wish alone does not raise may go.
        final a = {
          ..._refused(off),
          ..._keptOut(off).intersection(_keptOut(alone)),
        };
        final b = _keptOut(on);
        final lost = _demands(off).difference(_demands(on));
        if (!b.containsAll(a) ||
            !{..._keptOut(off), ..._keptOut(alone)}.containsAll(b) ||
            lost.isNotEmpty) {
          broken.add('$said: $a -> $b $lost');
        }
      }
    }
    expect(untouched, inExclusiveRange(0, tried));
    expect(broken, isEmpty, reason: '${broken.length}\n${broken.join('\n')}');
  });
}
