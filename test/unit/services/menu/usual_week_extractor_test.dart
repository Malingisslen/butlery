// meny-inkop 3d: how one week's wish changes the usual week, read with
// fixed rules before the rest of the wish.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';

late Lexicon _lex;

ParsedMenuRequest _parse(String prompt) =>
    MenuConstraintParser.parse(prompt, _lex);

int _middagar(ParsedMenuRequest p) => p.slotRequests
    .where((s) => s.mealType == 'middag')
    .fold(0, (a, s) => a + s.totalCount);

void main() {
  setUpAll(() async {
    _lex = await const CodeLexiconProvider().load();
  });

  group('middag days off', () {
    test('"ingen middag på fredag" takes Friday off and asks for no dish', () {
      final p = _parse('5 middagar, ingen middag på fredag');

      expect(p.dinnerDaysOff, {5});
      expect(_middagar(p), 5);
      expect(p.trace.notUnderstood, isEmpty);
    });

    test('several days, without "på", and the -en form', () {
      expect(_parse('inte middag lördag och söndag').dinnerDaysOff, {6, 7});
      expect(_parse('utan middag fredagen').dinnerDaysOff, {5});
      expect(_parse('ingen middag tisdag, torsdag').dinnerDaysOff, {2, 4});
    });

    test('"vardagar" and "helgen" name their days', () {
      expect(_parse('ingen middag på vardagar').dinnerDaysOff, {
        1,
        2,
        3,
        4,
        5,
      });
      expect(_parse('ingen middag i helgen').dinnerDaysOff, {6, 7});
    });

    test('a phrase with no day changes nothing', () {
      final p = _parse('3 middagar ingen middag');

      expect(p.dinnerDaysOff, isEmpty);
    });
  });

  group('lunchbox days', () {
    test('"matlåda bara måndag" replaces the usual days', () {
      final change = _parse('matlåda bara måndag').lunchboxDayChange!;

      expect(change.only, isTrue);
      expect(change.applyTo({2, 3}), {1});
    });

    test('"matlådor vardagar" means Monday to Friday', () {
      final change = _parse(
        '5 middagar och matlådor vardagar',
      ).lunchboxDayChange!;

      expect(change.applyTo(const {}), {1, 2, 3, 4, 5});
    });

    test('"ingen matlåda på torsdag" takes only Thursday out', () {
      final change = _parse('ingen matlåda på torsdag').lunchboxDayChange!;

      expect(change.applyTo({1, 4, 5}), {1, 5});
    });

    test('"inga matlådor" with no day takes them all out this week', () {
      final change = _parse('5 middagar, inga matlådor').lunchboxDayChange!;

      expect(change.applyTo({1, 2}), isEmpty);
    });

    test('the phrase is not read as a dish', () {
      final p = _parse('4 middagar, matlåda bara måndag');

      expect(_middagar(p), 4);
      expect(p.trace.notUnderstood, isEmpty);
    });
  });

  group('left as it was', () {
    test('"varav två matlådor" is still the meal-prep tag, not a day', () {
      final p = _parse('5 middagar varav två matlådor');

      expect(p.lunchboxDayChange, isNull);
      final prep = p.slotRequests
          .expand((s) => s.subRequests)
          .where((c) => c.requiredTags.contains('meal-prep'));
      expect(prep.fold(0, (a, c) => a + c.count), 2);
    });

    test('a count and an eater count are untouched', () {
      final p = _parse('3 middagar, vi blir 8 på lördag');

      expect(p.dinnerDaysOff, isEmpty);
      expect(p.lunchboxDayChange, isNull);
      expect(_middagar(p), 3);
      expect(p.eaterCounts.single.count, 8);
    });

    test('allergen negations beside the phrase still avoid the allergen', () {
      final p = _parse(
        'ingen middag på fredag, utan gluten, ingen mjölk, inte nötter',
      );

      expect(p.dinnerDaysOff, {5});
      final plain = _parse('utan gluten, ingen mjölk, inte nötter');
      expect(plain.globalAllergenAvoid, isNotEmpty);
      expect(p.globalAllergenAvoid, plain.globalAllergenAvoid);
      expect(p.globalExcludedTags, plain.globalExcludedTags);
    });
  });

  test('a very long wish is read quickly', () {
    final long =
        '${'ingen middag fredag och ' * 400}matlåda måndag ${'x' * 2000}';
    expect(long.length, greaterThan(10000));
    final watch = Stopwatch()..start();

    final p = _parse(long);

    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(p.dinnerDaysOff, {5});
  });
}
