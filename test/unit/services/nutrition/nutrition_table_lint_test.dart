/// Lint of the reviewed nutrition table: every row names a real food and
/// holds plausible numbers.
library;

import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

const _kinds = {'food', 'negligible', 'nonfood'};
const _states = {
  'ra',
  'kokt',
  'torkad',
  'burk',
  'pulver',
  'fryst',
  'tillagad',
  '-',
};
const _checks = {'v1', 'utkast', 'agent', 'malin'};

void main() {
  final foods = <int, String>{
    for (final f
        in (jsonDecode(
                  File('assets/data/livsmedel_naring.json').readAsStringSync(),
                )
                as Map<String, dynamic>)['foods']
            as List<dynamic>)
      (f as Map<String, dynamic>)['id'] as int: f['name'] as String,
  };
  final table = csv.decode(
    File(
      'docs/tagging/data/Butlery_Ingredients_NUTRITION.csv',
    ).readAsStringSync(),
  );
  final header = [for (final c in table.first) c.toString()];
  final rows = [
    for (final cells in table.skip(1))
      {for (var i = 0; i < header.length; i++) header[i]: cells[i].toString()},
  ];

  test('header is the agreed one', () {
    expect(
      header.join(','),
      [
        'ingredient_id',
        'name',
        'kind',
        'lv_food_id',
        'lv_food_name',
        'state',
        'g_per_dl',
        'units',
        'default_amount',
        'to_taste',
        'extra_names',
        'weight_source',
        'check',
        'note',
      ].join(','),
    );
  });

  test('every row passes the lint', () {
    final problems = <String>[];
    for (final r in rows) {
      final who = '${r['ingredient_id']}/${r['name']}';
      if (!_kinds.contains(r['kind'])) {
        problems.add('$who: kind ${r['kind']}');
      }
      if (!_states.contains(r['state'])) {
        problems.add('$who: state ${r['state']}');
      }
      if (!_checks.contains(r['check'])) {
        problems.add('$who: check ${r['check']}');
      }
      if (r['kind'] == 'food') {
        final id = int.tryParse(r['lv_food_id']!);
        if (id == null || !foods.containsKey(id)) {
          problems.add('$who: lv_food_id ${r['lv_food_id']} finns inte');
        } else if (foods[id] != r['lv_food_name']) {
          problems.add(
            '$who: lv_food_name ${r['lv_food_name']} != ${foods[id]}',
          );
        }
      }
      final g = r['g_per_dl']!;
      if (g.isNotEmpty) {
        final v = num.tryParse(g);
        if (v == null || v < 5 || v > 150) {
          problems.add('$who: g_per_dl $g');
        }
      }
    }
    expect(problems, isEmpty);
  });
}
