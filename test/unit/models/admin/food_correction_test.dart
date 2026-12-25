import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/admin/food_correction.dart';

void main() {
  Map<String, dynamic> doc([Map<String, dynamic> over = const {}]) => {
    'name': 'havregryn',
    'kind': 'ingredient',
    'target': 'oats',
    'count': 3,
    'firstSeenDay': '2026-12-01',
    'lastSeenDay': '2026-12-20',
    ...over,
  };

  FoodCorrection? parse([Map<String, dynamic> over = const {}]) =>
      FoodCorrection.tryParse('id1', doc(over));

  test('reads a whole document', () {
    final c = parse()!;
    expect(c.id, 'id1');
    expect(c.name, 'havregryn');
    expect(c.kind, FoodCorrectionKind.ingredient);
    expect(c.target, 'oats');
    expect(c.count, 3);
    expect(c.lastSeenDay, '2026-12-20');
    expect(c.removesAllergen, isFalse);
  });

  test('reads the direction of an allergen answer', () {
    final c = parse({
      'kind': 'allergen',
      'target': 'gluten',
      'direction': 'contains->free',
    })!;
    expect(c.from, FoodCorrectionState.contains);
    expect(c.to, FoodCorrectionState.free);
  });

  test('only taking an allergen or its doubt away counts as removal', () {
    bool removes(String direction, [String kind = 'allergen']) => parse({
      'kind': kind,
      'target': 'gluten',
      'direction': direction,
    })!.removesAllergen;

    expect(removes('contains->free'), isTrue);
    expect(removes('contains->unknown'), isTrue);
    expect(removes('unknown->free'), isTrue);
    expect(removes('free->contains'), isFalse);
    expect(removes('free->unknown'), isFalse);
    expect(removes('unknown->contains'), isFalse);
    expect(removes('contains->free', 'diet'), isFalse);
  });

  test('a malformed document is not a correction', () {
    for (final bad in <Map<String, dynamic>>[
      {'name': ''},
      {'name': null},
      {'target': null},
      {'kind': 'other'},
      {'kind': null},
      {'count': null},
      {'lastSeenDay': 'yesterday'},
      {'kind': 'allergen'},
      {'kind': 'allergen', 'direction': 'contains'},
      {'kind': 'diet', 'direction': 'free->free'},
      {'kind': 'diet', 'direction': 'free->maybe'},
    ]) {
      expect(parse(bad), isNull, reason: '$bad');
    }
  });
}
