// The review page flags a nutrition row when our weight is more than 15 % from
// a reference table. These tests pin how that verdict is reached: the closest
// variant of the reference decides, the limit itself is not a flag, and the
// committed refs file only names rows the nutrition table still has. They also
// pin how the page's marks are brought into Malin's review file.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tools/nutrition_review_apply.dart' as apply;
import '../../../tools/nutrition_review_data.dart' as data;
import '../../../tools/nutrition_review_page.dart' as page;
import '../../../tools/nutrition_table_build.dart'
    show nutritionCsvPath, parseCsv;

page.RefValue _ref(double grams, [String variant = '']) =>
    page.RefValue('usda', '1', 'Onions, raw', false, 'dl', grams, variant);

void main() {
  test('the variant closest to our weight decides the deviation', () {
    final c = page.compareUnit(66, [
      _ref(67.6, 'hackad'),
      _ref(48.6, 'skivad'),
    ]);
    expect(c['g'], 67.6);
    expect(c['variant'], 'hackad');
    expect(c['flag'], isFalse);
  });

  test('exactly 15 % off is not flagged, just over is', () {
    expect(page.compareUnit(115, [_ref(100)])['flag'], isFalse);
    expect(page.compareUnit(116, [_ref(100)])['flag'], isTrue);
    expect(page.compareUnit(84, [_ref(100)])['flag'], isTrue);
    expect(page.compareUnit(116, [_ref(100)])['dev'], 16);
  });

  test(
    'a row is flagged only when every source with the unit agrees it is off',
    () {
      Map<String, Object?> c(String unit, int dev) => {
        'unit': unit,
        'dev': dev,
        'flag': dev.abs() > 15,
      };
      expect(page.rowVerdict([c('st', 30), c('st', 20)]), 'flag');
      expect(page.rowVerdict([c('st', 30), c('st', 5)]), 'mixed');
      expect(page.rowVerdict([c('st', 30), c('st', -30)]), 'mixed');
      expect(page.rowVerdict([c('dl', 5), c('st', 40)]), 'flag');
      expect(page.rowVerdict([c('dl', 5)]), 'ok');
      expect(page.rowVerdict([]), 'ok');
    },
  );

  test('our weights are read from g_per_dl and the units column', () {
    expect(page.ourWeights({'g_per_dl': '60', 'units': 'st:110;klyfta:5'}), {
      'dl': 60.0,
      'st': 110.0,
      'klyfta': 5.0,
    });
    expect(page.ourWeights({'g_per_dl': '', 'units': ''}), isEmpty);
  });

  test('every row the refs file names is still in the nutrition table', () {
    final keys = {
      for (final r in parseCsv(File(nutritionCsvPath).readAsStringSync()))
        data.rowKey(r),
    };
    final refs = parseCsv(File(data.refsPath).readAsStringSync());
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

  group('a page mark becomes a line in the review file', () {
    final row = {
      'ingredient_id': 'a',
      'name': 'a',
      'lv_food_id': '1',
      'state': '-',
      'g_per_dl': '60',
      'units': '',
      'kind': 'food',
    };
    const header = 'key,sig,status,comment,at\n';
    Map<String, dynamic> mark(String s, String t, [String? sig]) => {
      'id': 'a',
      's': s,
      't': t,
      'sig': sig ?? data.legacyRowSig(row),
    };

    test('under the row\'s current signature, dated', () {
      final r = apply.applyMarks([mark('ok', '')], [row], header, '2026-12-20');
      expect(r.ok, 1);
      expect(r.text, '${header}a,${data.rowSig(row)},ok,,2026-12-20\n');
      expect(data.reviewViolations([row], parseCsv(r.text)), isEmpty);
    });

    test('a mark on older values is reported, not written', () {
      final r = apply.applyMarks(
        [mark('ok', '', 'old')],
        [row],
        header,
        '2026-12-20',
      );
      expect(r.text, header);
      expect(r.stale, hasLength(1));
    });

    test('a comment is one line and cannot start a formula', () {
      final r = apply.applyMarks(
        [mark('fel', '=HYPERLINK("x")\nmer')],
        [row],
        header,
        '2026-12-20',
      );
      final e = parseCsv(r.text).single;
      expect(e['comment'], "'=HYPERLINK(\"x\") mer");
      expect(e['status'], 'fel');
    });
  });

  test('marks are read from an array, lines, or wrapped documents', () {
    const m = {'id': 'a', 's': 'ok', 'sig': 'x'};
    expect(apply.readMarks(jsonEncode([m])).single['id'], 'a');
    expect(apply.readMarks('${jsonEncode({'data': m})}\n').single['id'], 'a');
  });
}
