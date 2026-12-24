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
const _checks = {'v1', 'utkast', 'agent'};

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

  // A line of a negligible food is left out of the count, so moving a food
  // here makes recipes look better covered without reading any more of them.
  test('the class of left-out foods does not grow unnoticed', () {
    expect(
      rows.where((r) => r['kind'] == 'negligible').length,
      lessThanOrEqualTo(190),
      reason: 'raise the number only for salt, spices and the like',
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

  // A wrong food looks like a confident figure, so a food whose energy is far
  // outside its group's range must carry a note saying why.
  test('energy sits inside the ingredient group range unless noted', () {
    final groups = _ingredientGroups();
    final kcal = _foodKcal();
    final problems = <String>[];
    for (final r in rows) {
      if (r['kind'] != 'food' || r['note']!.isNotEmpty) continue;
      final group = groups[r['ingredient_id']] ?? '';
      final span = _kcalSpan(group);
      if (span == null) continue;
      final k = kcal[int.parse(r['lv_food_id']!)]!;
      if (k < span.$1 || k > span.$2) {
        problems.add('${r['name']} ($group): $k kcal utanför $span');
      }
    }
    expect(problems, isEmpty);
  });

  test('a state the name states is the state of the food, unless noted', () {
    final problems = <String>[];
    for (final r in rows) {
      if (r['kind'] != 'food' || r['note']!.isNotEmpty) continue;
      final name = r['name']!.toLowerCase();
      final food = r['lv_food_name']!.toLowerCase();
      for (final (said, needs) in _stateWords) {
        if (said.hasMatch(name) && !needs.hasMatch(food)) {
          problems.add('${r['name']} -> ${r['lv_food_name']}');
        }
      }
    }
    expect(problems, isEmpty);
  });

  test('piece weights are plausible for their unit', () {
    final problems = <String>[];
    for (final r in rows) {
      for (final part in r['units']!.split(';').where((p) => p.isNotEmpty)) {
        final [unit, grams] = part.split(':');
        final g = num.tryParse(grams);
        // A cube on a ready-to-drink broth row stands for the broth it makes.
        final readyBroth =
            unit == 'tärning' && r['lv_food_name']!.contains('ätf');
        final span = readyBroth ? (300, 1000) : _unitSpans[unit] ?? (0.5, 3000);
        if (g == null || g < span.$1 || g > span.$2) {
          problems.add('${r['name']}: $unit $grams g');
        }
      }
    }
    expect(problems, isEmpty);
  });
}

Map<String, String> _ingredientGroups() {
  final table = csv.decode(
    File(
      'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv',
    ).readAsStringSync(),
  );
  final header = [for (final c in table.first) c.toString()];
  final id = header.indexOf('id');
  final group = header.indexOf('group');
  return {
    for (final cells in table.skip(1))
      if (cells.length > group) cells[id].toString(): cells[group].toString(),
  };
}

Map<int, num> _foodKcal() => {
  for (final f
      in (jsonDecode(
                File('assets/data/livsmedel_naring.json').readAsStringSync(),
              )
              as Map<String, dynamic>)['foods']
          as List<dynamic>)
    (f as Map<String, dynamic>)['id'] as int: f['kcal'] as num,
};

// First matching prefix wins; groups without a span (other/*, '?') are not
// checked because they mix drinks, sauces and baking goods.
(num, num)? _kcalSpan(String group) {
  const spans = <(String, num, num)>[
    ('fat/oil', 800, 910),
    ('fat/', 250, 910),
    ('fruit/dried', 150, 720),
    ('fruit/exotic', 20, 720),
    ('fruit/', 20, 350),
    ('grain/', 70, 700),
    ('vegetable/root', 10, 400),
    ('vegetable/legume', 20, 400),
    ('vegetable/', 5, 200),
    ('protein/meat', 60, 800),
    ('protein/seafood', 25, 450),
    ('protein/dairy', 20, 900),
    ('protein/egg', 40, 700),
    ('protein/plant', 40, 600),
    ('spice', 0, 650),
    ('other/nut-seed', 200, 750),
    ('other/sweetener', 150, 550),
  ];
  for (final (prefix, lo, hi) in spans) {
    if (group.startsWith(prefix)) return (lo, hi);
  }
  return null;
}

final _stateWords = <(RegExp, RegExp)>[
  (
    RegExp(r'\bpå burk\b|\bburk\b|\bkonserv|\bi lag\b|\binlagd'),
    RegExp('konserv|inlagd|glas'),
  ),
  (RegExp(r'\btorkade?\b|\btorkat\b'), RegExp('torkad|torkat|torr')),
  (RegExp('pulver'), RegExp('pulver|tärning')),
  (RegExp(r'(^|[^o])kokt'), RegExp('(^|[^o])kokt')),
  (RegExp(r'\bfryst|\bfrysta\b'), RegExp('frys')),
  (RegExp(r'\brökt'), RegExp('rökt')),
];

const _unitSpans = <String, (num, num)>{
  'klyfta': (2, 15),
  'tärning': (3, 15),
  'blad': (0.5, 10),
  'klick': (5, 30),
  // A served slice of meat (a portion guide's "biff" is 70-90 g) is the top.
  'skiva': (3, 100),
  'nest': (40, 100),
  'näve': (10, 80),
  'kruka': (15, 60),
  'knippe': (15, 600),
  'kaka': (50, 250),
  'stjälk': (20, 80),
  'port': (40, 300),
};
