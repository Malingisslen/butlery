// The admin view's Nutrition tab rests on four promises: a row Malin reviewed
// cannot change without CI stopping it, every row has its own key, the
// committed review data is what the table builds, and Livsmedelsverket's
// volume weights never reach the public repo. The row rules and signatures
// are also pinned to fixtures the TypeScript copy reads.

import 'dart:convert';
import 'dart:io';

import 'package:butlery/services/nutrition/nutrition_row_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tools/nutrition_review_data.dart' as data;
import '../../../tools/nutrition_table_build.dart' as build;

String _read(String path) => File(path).readAsStringSync();

void main() {
  final rows = build.parseCsv(_read(build.nutritionCsvPath));

  group('the shared rules fixture', () {
    final cases =
        jsonDecode(_read('test/fixtures/nutrition/row_rules_cases.json'))
            as Map<String, dynamic>;

    String? enc(Object? v) => v == null ? null : jsonEncode(v);

    test('grams per decilitre', () {
      for (final c in cases['gPerDl'] as List) {
        expect(
          enc(NutritionRowRules.gPerDl(c[0] as String)),
          c[1],
          reason: '$c',
        );
      }
    });

    test('units', () {
      for (final c in cases['units'] as List) {
        expect(
          enc(NutritionRowRules.units(c[0] as String)),
          c[1],
          reason: '$c',
        );
      }
    });

    test('default amount', () {
      for (final c in cases['defaultAmount'] as List) {
        final got = NutritionRowRules.defaultAmount(c[0] as String);
        expect(
          enc(got == null ? null : {'amount': got.amount, 'unit': got.unit}),
          c[1],
          reason: '$c',
        );
      }
    });

    test('whole rows', () {
      for (final c in (cases['rows'] as List).cast<Map<String, dynamic>>()) {
        final row = (c['row'] as Map).cast<String, String>();
        expect(
          NutritionRowRules.check(row).map((i) => i.name).toList(),
          c['issues'],
          reason: '$row',
        );
      }
    });
  });

  test('CSV is read as the shared fixture says', () {
    final fixture =
        jsonDecode(_read('test/fixtures/nutrition/csv_cases.json'))
            as Map<String, dynamic>;
    for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
      expect(build.parseCsv(c['text'] as String), c['rows'], reason: c['text']);
    }
  });

  group('row signature', () {
    const base = {
      'ingredient_id': 'onion',
      'name': 'gul lök',
      'extra_names': 'lök',
      'kind': 'food',
      'lv_food_id': '296',
      'state': 'ra',
      'g_per_dl': '60',
      'units': 'st:110',
      'default_amount': '1 st',
      'to_taste': '',
      'lv_food_name': 'Lök gul rå',
      'weight_source': 'v1',
      'check': 'agent',
      'note': 'a',
    };

    test('every column that changes the row\'s meaning changes it', () {
      for (final c in data.sigColumns) {
        expect(
          data.rowSig({...base, c: '${base[c]}x'}),
          isNot(data.rowSig(base)),
          reason: c,
        );
      }
    });

    test('every table column is either signed or bookkeeping', () {
      final header = build.parseCsv(_read(build.nutritionCsvPath)).first.keys;
      expect(header.toSet(), {
        ...data.sigColumns,
        'lv_food_name',
        'weight_source',
        'check',
        'note',
      });
      expect(build.nutritionHeader.toSet(), header.toSet());
    });

    test('bookkeeping columns do not', () {
      for (final c in ['lv_food_name', 'weight_source', 'check', 'note']) {
        expect(data.rowSig({...base, c: 'changed'}), data.rowSig(base));
      }
    });

    test('moving text between cells changes it', () {
      expect(
        data.rowSig({...base, 'name': 'a|b', 'extra_names': ''}),
        isNot(data.rowSig({...base, 'name': 'a', 'extra_names': 'b'})),
      );
    });

    test('matches the fixture the TypeScript copy reads', () {
      final fixture =
          jsonDecode(_read('test/fixtures/nutrition/row_sig_cases.json'))
              as Map<String, dynamic>;
      for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
        final row = (c['row'] as Map).cast<String, String>();
        expect(data.rowKey(row), c['key']);
        expect(data.rowSig(row), c['sig']);
      }
    });
  });

  group('the review file', () {
    final row = {
      'ingredient_id': 'a',
      'name': 'a',
      'kind': 'food',
      'g_per_dl': '60',
    };
    Map<String, String> entry(String status, String sig, [String c = 'x']) => {
      'key': 'a',
      'sig': sig,
      'status': status,
      'comment': c,
      'at': '2026-12-20',
    };
    final sig = data.rowSig(row);
    final changed = {...row, 'g_per_dl': '70'};

    test('agrees with the table in the repo', () {
      expect(
        data.reviewViolations(rows, build.parseCsv(_read(data.reviewPath))),
        isEmpty,
        reason:
            'a row Malin reviewed as correct has changed: remove its line from '
            '${data.reviewPath} so she looks at it again',
      );
    });

    test('a reviewed-ok row that changes is refused', () {
      expect(data.reviewViolations([row], [entry('ok', sig)]), isEmpty);
      expect(data.reviewViolations([changed], [entry('ok', sig)]), [
        'a: ändrad efter granskningen',
      ]);
    });

    test('a row marked wrong may change: that is the fix', () {
      expect(data.reviewViolations([changed], [entry('fel', sig)]), isEmpty);
    });

    test('a review for a row that is gone is refused', () {
      expect(data.reviewViolations([], [entry('ok', sig)]), [
        'a: granskning för rad som inte finns',
      ]);
    });

    test('status, comment, date and duplicates are checked', () {
      expect(data.reviewViolations([row], [entry('kanske', sig)]), [
        'a: status "kanske" är ogiltig',
      ]);
      expect(data.reviewViolations([row], [entry('fel', sig, ' ')]), [
        'a: "fel" utan kommentar',
      ]);
      expect(data.reviewViolations([row], [entry('ok', sig, 'a\nb')]), [
        'a: kommentaren har styrtecken',
      ]);
      expect(
        data.reviewViolations(
          [row],
          [
            {...entry('ok', sig), 'at': ''},
          ],
        ),
        ['a: datum saknas'],
      );
      expect(
        data.reviewViolations([row], [entry('ok', sig), entry('ok', sig)]),
        ['a: granskad två gånger'],
      );
    });
  });

  test('every row of the table has its own key', () {
    final seen = <String>{};
    final dupes = [
      for (final r in rows)
        if (!seen.add(data.rowKey(r))) data.rowKey(r),
    ];
    expect(dupes, isEmpty);
  });

  group('the committed outputs', () {
    test('naring_granskning.json is what the table builds', () {
      expect(
        _read(data.reviewDataPath),
        data.buildReviewData(
          nutritionCsv: _read(build.nutritionCsvPath),
          ingredientsCsv: _read(build.ingredientsCsvPath),
          refsCsv: _read(data.refsPath),
          reviewCsv: _read(data.reviewPath),
          usesCsv: _read(data.usesPath),
        ),
        reason: 'run dart run tools/nutrition_table_build.dart',
      );
    });

    // A recount must not turn Malin's approvals and queued proposals into
    // "the row has changed": the counts sit beside the signature, not in it.
    test('a row\'s use count is not part of its signature', () {
      String built(String usesCsv) => data.buildReviewData(
        nutritionCsv: _read(build.nutritionCsvPath),
        ingredientsCsv: _read(build.ingredientsCsvPath),
        refsCsv: _read(data.refsPath),
        reviewCsv: _read(data.reviewPath),
        usesCsv: usesCsv,
      );
      List<Map<String, dynamic>> rows(String json) =>
          ((jsonDecode(json) as Map<String, dynamic>)['rows'] as List)
              .cast<Map<String, dynamic>>();
      final counted = rows(built(_read(data.usesPath)));
      final zero = rows(built('key,uses\n'));
      expect(counted.where((r) => r['uses'] != 0), isNotEmpty);
      expect(zero.every((r) => r['uses'] == 0), isTrue);
      expect(
        {for (final r in counted) r['id']: r['sig']},
        {for (final r in zero) r['id']: r['sig']},
      );
    });

    test('naring_matchning.json is what the table builds', () {
      final result = build.buildNutritionTable(
        nutritionCsv: _read(build.nutritionCsvPath),
        ingredientsCsv: _read(build.ingredientsCsvPath),
        foodsJson: _read(build.foodsPath),
      );
      expect(result.errors, isEmpty);
      expect(
        _read(build.outputPath),
        build.encodeTable(result.json),
        reason: 'run dart run tools/nutrition_table_build.dart',
      );
    });

    test('the review data stays small enough to fetch on each open', () {
      expect(File(data.reviewDataPath).lengthSync(), lessThan(1500 * 1024));
    });
  });

  // Livsmedelsverket's PM 2024 has no open licence: its weights are kept in
  // an admin-only Firestore document and must not be committed. The check is
  // on the shape of their rows (source `lv`, ids `lv<n>`), never on the
  // values, which would themselves be a copy.
  test('no Livsmedelsverket volume weight is in the repo data', () {
    final refs = build.parseCsv(_read(data.refsPath));
    expect(refs.where((r) => r['source'] == 'lv'), isEmpty);
    final lvId = RegExp(r'(^|[^A-Za-z0-9])lv\d+([^0-9]|$)');
    final hits = [
      for (final dir in ['docs/tagging/data', 'assets/data', 'test/fixtures'])
        for (final f in Directory(dir).listSync(recursive: true))
          if (f is File &&
              RegExp(r'\.(csv|json)$').hasMatch(f.path) &&
              lvId.hasMatch(f.readAsStringSync()))
            f.path,
    ];
    expect(hits, isEmpty);
  });

  group('the reference check', () {
    Map<String, String> ref(String grams, [String variant = '']) => {
      'grams': grams,
      'source_name': 'Onions, raw',
      'variant': variant,
      'approx': '',
    };

    test('the variant closest to our weight decides the deviation', () {
      final c = data.compareUnit('dl', '66', 'usda', [
        ref('67.6', 'hackad'),
        ref('48.6', 'skivad'),
      ]);
      expect(c['g'], '67.6');
      expect(c['variant'], 'hackad');
      expect(c['flag'], isFalse);
    });

    test('exactly 15 % off is not flagged, just over is', () {
      expect(
        data.compareUnit('dl', '115', 'usda', [ref('100')])['flag'],
        isFalse,
      );
      expect(
        data.compareUnit('dl', '116', 'usda', [ref('100')])['flag'],
        isTrue,
      );
      expect(
        data.compareUnit('dl', '84', 'usda', [ref('100')])['flag'],
        isTrue,
      );
      expect(data.compareUnit('dl', '116', 'usda', [ref('100')])['dev'], 16);
    });

    test(
      'a row is flagged only when every source with the unit agrees it is off',
      () {
        Map<String, Object?> c(String unit, int dev) => {
          'unit': unit,
          'dev': dev,
          'flag': dev.abs() > 15,
        };
        expect(data.rowVerdict([c('st', 30), c('st', 20)]), 'flag');
        expect(data.rowVerdict([c('st', 30), c('st', 5)]), 'mixed');
        expect(data.rowVerdict([c('st', 30), c('st', -30)]), 'mixed');
        expect(data.rowVerdict([c('dl', 5), c('st', 40)]), 'flag');
        expect(data.rowVerdict([c('dl', 5)]), 'ok');
        expect(data.rowVerdict([]), 'ok');
      },
    );

    test('every row the refs file names is still in the nutrition table', () {
      final keys = {for (final r in rows) data.rowKey(r)};
      final refs = build.parseCsv(_read(data.refsPath));
      expect(refs, isNotEmpty);
      final orphans = {
        for (final r in refs)
          if (!keys.contains(r['ingredient_id'])) r['ingredient_id'],
      };
      expect(
        orphans,
        isEmpty,
        reason:
            'regenerate the refs (scripts in project files but-2499/granskning)',
      );
    });
  });
}
