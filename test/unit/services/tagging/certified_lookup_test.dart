import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/certified_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const kex = IngredientData(
    id: 'kex',
    swedish: 'kex',
    english: 'cracker',
    group: 'grain/bread',
    properties: {'gluten'},
  );
  const foods = {'kex', 'choklad'};

  IngredientLineRead row(String raw, List<String> names) => (
    raw: raw,
    names: [for (final n in names) (parsed: raw, normalized: n)],
    choice: null,
  );

  final found = IngredientLookupResult(
    matched: const [kex],
    unmatched: const ['zorka'],
    coverage: 0.5,
    lines: const [
      IngredientLine(names: ['kex'], ingredients: [kex], known: true),
      IngredientLine(names: ['zorka'], ingredients: [], known: false),
    ],
  );

  test('without rows the lookup is handed back as it is', () {
    expect(certifiedLookup(found, const [], foods), same(found));
  });

  test('a row read in full is known and counts as matched', () {
    final result = certifiedLookup(found, [
      row('kex', ['kex']),
    ], foods);
    expect(result.lines.single.known, isTrue);
    expect(result.lines.single.partialName, isNull);
    expect(result.unmatched, isEmpty);
    expect(result.coverage, 1.0);
  });

  test('a row read in part keeps what it contains and is not known', () {
    final result = certifiedLookup(found, [
      row('kexchoklad', ['kex']),
    ], foods);
    expect(result.lines.single.known, isFalse);
    expect(result.lines.single.ingredients, [kex]);
    expect(result.lines.single.partialName, 'kexchoklad');
    expect(result.unmatched, ['kexchoklad']);
    expect(result.coverage, 0.0);
  });

  test('one unread name makes the whole row unknown', () {
    final result = certifiedLookup(found, [
      row('kex', ['kex', 'zorka']),
    ], foods);
    expect(result.lines.single.known, isFalse);
    expect(result.lines.single.parts.map((p) => p.known), [true, false]);
    expect(result.unmatched, ['zorka']);
    expect(result.coverage, 0.5);
  });

  test(
    'a name the lookup never answered, and a row with none, are unknown',
    () {
      final result = certifiedLookup(found, [
        row('blomkarse', ['blomkarse']),
        row('', const []),
      ], foods);
      expect(result.lines.map((l) => l.known), [false, false]);
      expect(result.unmatched, ['blomkarse']);
      expect(result.coverage, 0.0);
    },
  );

  test('rows without any name give no coverage', () {
    final result = certifiedLookup(found, [row('', const [])], foods);
    expect(result.coverage, 0.0);
  });
}
