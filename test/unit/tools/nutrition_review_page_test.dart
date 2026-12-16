// The review page flags a nutrition row when our weight is more than 15 % from
// a reference table. These tests pin how that verdict is reached: the closest
// variant of the reference decides, the limit itself is not a flag, and the
// committed refs file only names rows the nutrition table still has. They also
// pin that Malin's approval of a row lapses when its values change.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tools/nutrition_review_apply.dart' as apply;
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
        page.rowKey(r),
    };
    final refs = parseCsv(File(page.refsPath).readAsStringSync());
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

  test('the repo\'s approvals match the rows Malin approved', () {
    final rows = parseCsv(File(nutritionCsvPath).readAsStringSync());
    expect(
      page.approvalViolations(rows, page.readApprovals()),
      isEmpty,
      reason:
          'a row changed after Malin approved it: set check back to agent '
          'and remove it from ${page.approvalsPath}, so she reviews it again',
    );
  });

  test('an approval stands only while the row keeps the approved values', () {
    Map<String, String> row(String id, String check, String gdl) => {
      'ingredient_id': id,
      'name': id,
      'lv_food_id': '1',
      'state': '-',
      'g_per_dl': gdl,
      'units': '',
      'kind': 'food',
      'check': check,
    };
    final approved = row('a', 'malin', '60');
    final sig = page.rowSig(approved);
    expect(page.approvalViolations([approved], {'a': sig}), isEmpty);
    expect(page.approvalViolations([row('a', 'malin', '70')], {'a': sig}), [
      'a: ändrad efter godkännandet',
    ]);
    expect(page.approvalViolations([approved], {}), [
      'a: check=malin utan godkännande',
    ]);
    expect(page.approvalViolations([row('a', 'agent', '60')], {'a': sig}), [
      'a: godkännande men check=agent',
    ]);
    expect(page.approvalViolations([], {'a': sig}), [
      'a: godkännande för rad som inte finns',
    ]);
  });

  test('the signature follows the values Malin approves, not the note', () {
    final r = {
      'lv_food_id': '1',
      'state': 'ra',
      'g_per_dl': '60',
      'units': 'st:110',
      'kind': 'food',
      'note': 'a',
    };
    final same = page.rowSig({...r, 'note': 'b', 'check': 'malin'});
    expect(same, page.rowSig(r));
    expect(page.rowSig({...r, 'g_per_dl': '61'}), isNot(page.rowSig(r)));
    expect(page.rowSig({...r, 'lv_food_id': '2'}), isNot(page.rowSig(r)));
  });

  test('only the check cell of a line is rewritten', () {
    const line =
        'anchovy,sardell,food,1265,Ansjovis konserv. ,-,,st:3,,,,v1,v1,';
    final row = parseCsv(
      'ingredient_id,name,kind,lv_food_id,lv_food_name,state,g_per_dl,units,'
      'default_amount,to_taste,extra_names,weight_source,check,note\n$line',
    ).single;
    expect(
      apply.withCheck(line, row, 'malin'),
      'anchovy,sardell,food,1265,Ansjovis konserv. ,-,,st:3,,,,v1,malin,',
    );
  });

  test('marks are read from an array, lines, or wrapped documents', () {
    const m = {'id': 'a', 's': 'ok', 'sig': 'x'};
    expect(apply.readMarks(jsonEncode([m])).single['id'], 'a');
    expect(apply.readMarks('${jsonEncode({'data': m})}\n').single['id'], 'a');
  });
}
