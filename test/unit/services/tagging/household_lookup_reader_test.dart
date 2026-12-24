/// BUT-2483: what a household's answer may and may not do to a recipe's line.
library;

import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/services/tagging/household_lookup_reader.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:flutter_test/flutter_test.dart';

IngredientData _food(String id) => IngredientData(
  id: id,
  swedish: id,
  english: id,
  group: 'other',
  properties: const {},
);

final _peanuts = _food('jordnötter');
final _chocolate = _food('choklad');

/// One line of one name, as the certified lookup hands it over.
IngredientLine _line(
  String name, {
  List<IngredientData> holds = const [],
  String? partialName,
  bool known = false,
  bool claimed = false,
  List<ChoiceNames>? choice,
}) => IngredientLine(
  names: [name],
  ingredients: holds,
  known: known,
  partialName: partialName,
  claimed: claimed,
  choice: choice,
  parts: [
    IngredientLine(
      names: [name],
      ingredients: holds,
      known: known,
      partialName: partialName,
    ),
  ],
);

List<String> _ids(Iterable<IngredientData> list) => [
  for (final i in list) i.id,
];

void main() {
  HouseholdLookupReader reader(
    Map<String, IngredientData> meanings, {
    Set<String> foods = const {},
  }) => HouseholdLookupReader(meanings, foods);

  /// [raw] read on its own with [answer] given for it.
  ({IngredientLine ordinary, IngredientLine household}) answered(
    String raw,
    IngredientData answer, {
    List<IngredientData> holds = const [],
    String? partialName,
    Set<String> foods = const {},
  }) {
    final r = reader({HouseholdMeaningKey.of(raw)!: answer}, foods: foods);
    final ordinary = r.take(
      raw,
      _line(raw, holds: holds, partialName: partialName),
      merged: false,
    );
    return (
      ordinary: ordinary,
      household: r.result(const [])!.lookup.lines.single,
    );
  }

  group('an answered line', () {
    test('gains what the answer holds and is still not known', () {
      final read = answered('zhoug', _peanuts);

      expect(_ids(read.ordinary.ingredients), ['jordnötter']);
      expect(read.ordinary.known, isFalse);
      expect(read.ordinary.partialName, 'zhoug');
      expect(read.household.known, isTrue);
      expect(read.household.partialName, isNull);
    });

    test('keeps what was found on it beside the answer', () {
      final read = answered(
        'zorkachoklad',
        _peanuts,
        holds: [_chocolate],
        partialName: 'zorkachoklad',
      );

      expect(_ids(read.ordinary.ingredients), ['choklad', 'jordnötter']);
      expect(_ids(read.household.ingredients), ['choklad', 'jordnötter']);
      expect(read.household.known, isTrue);
    });

    test('does not hold the same food twice', () {
      final read = answered(
        'zorkachoklad',
        _chocolate,
        holds: [_chocolate],
        partialName: 'zorkachoklad',
      );

      expect(_ids(read.ordinary.ingredients), ['choklad']);
    });
  });

  group('an answer never makes these known', () {
    test('a dish', () {
      final read = answered('räksallad', _peanuts);

      expect(read.household.known, isFalse);
      expect(_ids(read.household.ingredients), ['jordnötter']);
    });

    test('a line the lookup read as made of what it found', () {
      final read = answered('zorka', _peanuts, holds: [_chocolate]);

      expect(read.household.known, isFalse);
    });

    test('a name holding a registry food the answer leaves out', () {
      final read = answered('zorka kex', _peanuts, foods: {'kex'});

      expect(read.household.known, isFalse);
    });
  });

  group('a line that takes no answer', () {
    for (final (what, line) in <(String, IngredientLine)>[
      ('the registry knows it', _line('zhoug', known: true)),
      ('it claims to be without something', _line('zhoug', claimed: true)),
      (
        'it offers a choice',
        _line(
          'zhoug',
          choice: [
            (label: 'zhoug', names: ['zhoug'], written: ['zhoug']),
          ],
        ),
      ),
      (
        'it names two foods',
        IngredientLine(
          names: const ['zhoug', 'salt'],
          ingredients: const [],
          known: false,
          parts: [_line('zhoug'), _line('salt')],
        ),
      ),
    ]) {
      test('because $what', () {
        final r = reader({'zhoug': _peanuts});

        final taken = r.take('zhoug', line, merged: false);

        expect(taken.answerKey, isNull);
        expect(taken.ingredients, isEmpty);
        expect(r.result(const []), isNull);
      });
    }
  });

  test('a line without an answer is left as it was, open to one', () {
    final r = reader({'annat': _peanuts});

    final taken = r.take('2 msk zhoug', _line('zhoug'), merged: false);

    expect(taken.answerKey, 'zhoug');
    expect(taken.ingredients, isEmpty);
    expect(taken.known, isFalse);
    expect(r.result(const []), isNull);
  });

  group('how much of the recipe is known', () {
    test('counts the answered names and leaves the open ones', () {
      final r = reader({'zhoug': _peanuts})
        ..take('zhoug', _line('zhoug'), merged: false)
        ..take('mirepoix', _line('mirepoix'), merged: false);

      final read = r.result(const [])!;

      expect(read.lookup.coverage, 0.5);
      expect(read.lookup.unmatched, ['mirepoix']);
      expect(read.answers.keys, ['zhoug']);
      expect(_ids(read.given), ['jordnötter']);
    });

    test('is all of it when every name is answered or known', () {
      final r = reader({'zhoug': _peanuts})
        ..take('zhoug', _line('zhoug'), merged: false)
        ..take('lök', _line('lök', known: true), merged: false);

      expect(r.result(const [])!.lookup.coverage, 1.0);
    });

    test('is never all of it with a row that ran together', () {
      const merged = '500 g potatis 200 g morot';
      final r = reader({'zhoug': _peanuts})
        ..take('zhoug', _line('zhoug'), merged: false)
        ..take(merged, _line('potatis', known: true), merged: true);

      final read = r.result(const [])!;

      expect(read.lookup.unmatched, [merged]);
      expect(read.lookup.coverage, lessThan(1));
    });
  });

  test('more answers than a recipe keeps give no household reading', () {
    String name(int i) =>
        'zorka${String.fromCharCodes([97 + i ~/ 26, 97 + i % 26])}';
    HouseholdLookupReader withAnswers(int count) {
      final r = reader({for (var i = 0; i < count; i++) name(i): _peanuts});
      for (var i = 0; i < count; i++) {
        r.take(name(i), _line(name(i)), merged: false);
      }
      return r;
    }

    expect(
      withAnswers(kMaxHouseholdAnswers).result(const [])!.answers,
      hasLength(kMaxHouseholdAnswers),
    );
    expect(withAnswers(kMaxHouseholdAnswers + 1).result(const []), isNull);
  });
}
