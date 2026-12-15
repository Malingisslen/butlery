import 'package:butlery/services/menu/fixed_days/fixed_day_field_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the owner sentence gives three cells', () {
    final r = FixedDayFieldReader.read(
      'fisk på måndagar, något snabbt och vegetariskt på onsdagar, '
      'tacos på fredagar',
    );
    expect(r.cells, {
      '1-middag': 'fisk',
      '3-middag': 'något snabbt och vegetariskt',
      '5-middag': 'tacos',
    });
    expect(r.noDay, isEmpty);
  });

  test('weekdays, weekends and several days with "och"', () {
    expect(
      FixedDayFieldReader.read('soppa på vardagar').cells.keys,
      ['1-middag', '2-middag', '3-middag', '4-middag', '5-middag'],
    );
    expect(FixedDayFieldReader.read('pizza på helgen').cells.keys, [
      '6-middag',
      '7-middag',
    ]);
    expect(
      FixedDayFieldReader.read('pasta på måndag och onsdag').cells.keys,
      ['1-middag', '3-middag'],
    );
  });

  test('"och" between two sentences splits them', () {
    final r = FixedDayFieldReader.read(
      'fisk på måndagar och tacos på fredagar',
    );
    expect(r.cells, {'1-middag': 'fisk', '5-middag': 'tacos'});
  });

  test('lunch and övrigt are cells of their own', () {
    final r = FixedDayFieldReader.read(
      'lunch på tisdagar soppa, frukost på lördagar gröt',
    );
    expect(r.cells['2-lunch'], 'soppa');
    expect(r.cells['6-ovrigt'], 'frukost gröt');
    expect(
      FixedDayFieldReader.read('övrigt på söndagar fika').cells['7-ovrigt'],
      'fika',
    );
  });

  test('a sentence with no day joins the next one, or is reported', () {
    expect(
      FixedDayFieldReader.read('snabbt, fisk på måndagar').cells['1-middag'],
      'snabbt fisk',
    );
    final r = FixedDayFieldReader.read('fisk på måndagar, lax');
    expect(r.cells, {'1-middag': 'fisk'});
    expect(r.noDay, ['lax']);
  });

  test('a later sentence replaces a cell an earlier one named', () {
    expect(
      FixedDayFieldReader.read('fisk på måndagar, tacos på måndagar').cells,
      {'1-middag': 'tacos'},
    );
  });
}
