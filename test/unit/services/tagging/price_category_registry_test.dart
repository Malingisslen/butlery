// What the registry says food costs decides which dishes are "budgetvänlig"
// (BUT-2559, BUT-2495).
import 'dart:io';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/config/tagging_thresholds.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../import_gate/tag_gate.dart';

typedef _Row = ({String id, String group, String priceClass, String price});

List<_Row> _registry() {
  final rows = csv.decode(
    File(
      'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv',
    ).readAsStringSync(),
  );
  final header = rows.first.map((c) => '$c').toList();
  String cell(List<dynamic> row, String column) =>
      row[header.indexOf(column)].toString().trim();
  return [
    for (final row in rows.skip(1))
      if (row.length == header.length)
        (
          id: cell(row, 'id'),
          group: cell(row, 'group'),
          priceClass: cell(row, 'price_category'),
          price: cell(row, 'avg_price_sek'),
        ),
  ];
}

bool _inGroup(_Row row, String group) =>
    row.group == group || row.group.startsWith('$group/');

bool _leftOut(_Row row) =>
    TaggingThresholds.groupsWithoutPrice.any((g) => _inGroup(row, g));

void main() {
  final rows = _registry();

  test('premium is what costs more than 180 kr per kilo', () {
    final wrong = [
      for (final row in rows)
        if (!row.group.startsWith('spice'))
          if (double.tryParse(row.price) case final price?)
            if ((price > 180) != (row.priceClass == 'premium'))
              '${row.id} ($price kr, ${row.priceClass})',
    ];

    expect(rows.length, greaterThan(2000));
    expect(wrong, isEmpty);
  });

  test('every food whose price is weighed has one', () {
    final unpriced = [
      for (final row in rows)
        if (!_leftOut(row) && (double.tryParse(row.price) ?? 0) <= 0)
          '${row.id} (${row.group})',
    ];

    expect(
      unpriced,
      isEmpty,
      reason: 'A dish on such a food is never "budgetvänlig".',
    );
  });

  test('only seasoning, fat, sauces, baking goods and drinks are left out', () {
    expect(TaggingThresholds.groupsWithoutPrice, {
      'spice',
      'fat',
      'other/condiment',
      'other/baking',
      'other/sweetener',
      'other/beverage',
    });
    for (final group in TaggingThresholds.groupsWithoutPrice) {
      expect(rows.where((r) => _inGroup(r, group)), isNotEmpty, reason: group);
    }
  });

  group('a dish through the real lookup and the registry prices', () {
    late TaggingService tagger;
    late IngredientLookupService lookup;

    setUpAll(() async {
      final gate = await buildTagger(
        pricePerKilo: {
          for (final row in rows) row.id: ?double.tryParse(row.price),
        },
      );
      tagger = gate.tagger;
      lookup = gate.lookup;
    });

    Future<bool> cheap(List<String> lines) async {
      final result = await tagger.generateTags(
        Recipe(
          core: RecipeCore(
            id: 'r',
            title: 'Middag',
            description: '',
            ingredients: lines,
            instructions: const ['Laga.'],
            mealType: 'Middag',
            portions: 4,
          ),
          type: RecipeType.personal,
        ),
      );
      return result!.tags.contains('budgetvänlig');
    }

    // Malin 2026-12-24, "Bara det billigaste".
    const cheapFood = [
      '400 g röda linser',
      '400 g ägg',
      '500 g falukorv',
      '500 g blandfärs',
      '1 kg hel kyckling',
      '800 g kycklinglår',
      '400 g krossade tomater',
    ];
    const dearFood = [
      '500 g nötfärs',
      '500 g köttfärs',
      '400 g bacon',
      '500 g kycklingfilé',
      '500 g lax',
      '500 g laxfilé',
      '500 g torsk',
      '500 g ankbröst',
      '300 g parmesan',
      '300 g cashewsmör',
    ];

    for (final line in cheapFood) {
      test('$line with potatoes is cheap', () async {
        expect(await cheap([line, '500 g potatis']), isTrue);
      });
    }
    for (final line in dearFood) {
      test('$line with potatoes is not', () async {
        expect(await cheap([line, '500 g potatis']), isFalse);
      });
    }

    test('a line with a cheap and a dear alternative is not', () async {
      for (final line in [
        '500 g falukorv eller kycklingfilé',
        '500 g kycklingfilé eller falukorv',
      ]) {
        final read = await lookup.lookupFromRaw([line]);
        expect(read.lines.single.known, isTrue, reason: line);
        expect(read.lines.single.ingredients, hasLength(2), reason: line);
        expect(await cheap([line, '500 g potatis']), isFalse, reason: line);
      }
    });

    test('the dear ones fail on their price, not on being unread', () async {
      final read = await lookup.lookupFromRaw(dearFood);
      for (final line in read.lines) {
        expect(line.known, isTrue, reason: '${line.names}');
        expect(
          line.ingredients.map((i) => i.avgPriceSek ?? 0),
          everyElement(greaterThan(TaggingThresholds.cheapPricePerKilo)),
          reason: '${line.names}',
        );
      }
    });
  });
}
