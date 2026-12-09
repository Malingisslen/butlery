// BUT-2483: a stored `lineChoices` either reads back exactly or not at all.
// Anything outside the bounds `firestore.rules` also holds reads as "no
// choice", which the verdict turns into the recipe's own CONTAINS.

import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:flutter_test/flutter_test.dart';

LineAlternative _alt(String name, {Set<String> allergens = const {}}) =>
    LineAlternative(name: name, allergens: allergens, diets: {}, known: true);

ChoosableLine _line(int index, {int alternatives = 2}) => ChoosableLine(
  index: index,
  hash: LineChoices.hashOf('rad $index'),
  alternatives: [for (var i = 0; i < alternatives; i++) _alt('alt$i')],
);

Map<String, dynamic> _stored(
  int lines, {
  int alternatives = 2,
  int freeKeys = 1,
}) => LineChoices(
  lines: [for (var i = 0; i < lines; i++) _line(i, alternatives: alternatives)],
  freeAllergens: {for (var i = 0; i < freeKeys; i++) 'k$i'},
  freeDiets: const {'vegetarisk'},
).toFirestore();

void main() {
  final choices = LineChoices(
    lines: [
      ChoosableLine(
        index: 3,
        hash: LineChoices.hashOf('50 g smör eller margarin'),
        alternatives: [
          _alt('smör', allergens: {'mjölk', 'laktos'}),
          const LineAlternative(
            name: 'margarin',
            allergens: {},
            diets: {},
            known: true,
            checkPackage: true,
          ),
        ],
      ),
    ],
    freeAllergens: const {'gluten'},
    freeDiets: const {'vegetarisk'},
  );

  test('reads back what it wrote, through Firestore and JSON', () {
    expect(LineChoices.fromFirestore(choices.toFirestore()), choices);
    final result = TagResult(
      tags: const {},
      allergenStatus: const {'mjölk': TriState.contains},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime.utc(2026, 12, 8),
      lineChoices: choices,
    );
    expect(TagResult.fromFirestore(result.toFirestore()).lineChoices, choices);
    expect(TagResult.fromJson(result.toJson()).lineChoices, choices);
  });

  test('a result without choices writes no key and reads back none', () {
    final result = TagResult(
      tags: const {},
      allergenStatus: const {},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime.utc(2026, 12, 8),
    );
    expect(result.toFirestore().containsKey('lineChoices'), isFalse);
    expect(TagResult.fromFirestore(result.toFirestore()).lineChoices, isNull);
  });

  test('the line hash ignores case and spacing, not words', () {
    expect(
      LineChoices.hashOf('50 g Smör  eller margarin '),
      LineChoices.hashOf('50 g smör eller margarin'),
    );
    expect(
      LineChoices.hashOf('50 g smör eller olja'),
      isNot(LineChoices.hashOf('50 g smör eller margarin')),
    );
  });

  group('reads as no choice', () {
    test('more than 10 lines, but 10 read', () {
      expect(LineChoices.fromFirestore(_stored(10)), isNotNull);
      expect(LineChoices.fromFirestore(_stored(11)), isNull);
    });

    test('more than 4 alternatives on a line, but 4 read', () {
      expect(LineChoices.fromFirestore(_stored(1, alternatives: 4)), isNotNull);
      expect(LineChoices.fromFirestore(_stored(1, alternatives: 5)), isNull);
    });

    test('more than 50 free keys, but 50 read', () {
      expect(LineChoices.fromFirestore(_stored(1, freeKeys: 50)), isNotNull);
      expect(LineChoices.fromFirestore(_stored(1, freeKeys: 51)), isNull);
    });

    test('a damaged line or list', () {
      final bad = _stored(1);
      (bad['lines'] as List).first['index'] = 'tre';
      expect(LineChoices.fromFirestore(bad), isNull);
      expect(
        LineChoices.fromFirestore(_stored(1)..remove('freeDiets')),
        isNull,
      );
      expect(LineChoices.fromFirestore('smör eller margarin'), isNull);
      expect(LineChoices.fromFirestore(_stored(0)), isNull);
    });

    test('two entries for the same recipe line, but distinct lines read', () {
      expect(LineChoices.fromFirestore(_stored(2)), isNotNull);
      final twice = _stored(2);
      (twice['lines'] as List)[1]['index'] = 0;
      expect(LineChoices.fromFirestore(twice), isNull);
    });

    test('a line with fewer than 2 alternatives, a negative index or a '
        'hash that is not text', () {
      Map<String, dynamic> line(void Function(Map<String, dynamic>) damage) {
        final stored = _stored(1);
        damage((stored['lines'] as List).first as Map<String, dynamic>);
        return stored;
      }

      expect(LineChoices.fromFirestore(line((_) {})), isNotNull);
      expect(
        LineChoices.fromFirestore(
          line((l) => (l['alternatives'] as List).removeLast()),
        ),
        isNull,
      );
      expect(LineChoices.fromFirestore(line((l) => l['index'] = -1)), isNull);
      expect(LineChoices.fromFirestore(line((l) => l['hash'] = 42)), isNull);
    });
  });

  test('an alternative name is stored cut to 60 characters', () {
    final long = 'a' * 70;
    expect(_alt(long).toFirestore()['name'], 'a' * 60);
    expect(_alt('a' * 60).toFirestore()['name'], 'a' * 60);
  });

  test('a tag result compares, hashes and copies its choices', () {
    TagResult result(LineChoices? lineChoices) => TagResult(
      tags: const {},
      allergenStatus: const {'mjölk': TriState.contains},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime.utc(2026, 12, 8),
      lineChoices: lineChoices,
    );
    final other = LineChoices(
      lines: [_line(5)],
      freeAllergens: const {},
      freeDiets: const {},
    );
    expect(result(choices), result(choices));
    expect(result(choices).hashCode, result(choices).hashCode);
    expect(result(choices), isNot(result(other)));
    expect(result(choices), isNot(result(null)));
    expect(result(choices).copyWith().lineChoices, choices);
    expect(result(choices).copyWith(lineChoices: other).lineChoices, other);
  });

  test('an alternative is known only when stored as known', () {
    final stored = _stored(1);
    ((stored['lines'] as List).first['alternatives'] as List).first['known'] =
        'true';
    expect(
      LineChoices.fromFirestore(stored)!.lines.single.alternatives.first.known,
      isFalse,
    );
  });
}
