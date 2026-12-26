/// BUT-2548: which weeks a send or a follow computes. Weeks sent together are
/// computed together until they have passed.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';

final _w53 = DateTime(2026, 12, 28);
final _w01 = DateTime(2027, 1, 4);
final _w02 = DateTime(2027, 1, 11);
final _now = DateTime(2026, 12, 30);

UnifiedShoppingItem _row(String week, [String? from, String? to]) =>
    UnifiedShoppingItem(
      name: 'lök',
      amount: 1,
      origins: ShoppingItemOrigins.of(
        const [],
      ).withWeeks(week: week, sent: ShoppingWeeks.of(from, to)),
    );

void main() {
  final pair = [_row('2026-W53', '2026-W53', '2027-W01')];

  test('a week never sent with another is on its own, as before', () {
    expect(SentWeeks.of([_w53], const [], now: _now), isNull);
    expect(SentWeeks.of([_w53], [_row('2026-W53')], now: _now), isNull);
    expect(SentWeeks.of([_w02], pair, now: _now), isNull);
  });

  test('asked for together, or sent together earlier, is both weeks', () {
    for (final (asked, rows) in [
      ([_w53, _w01], const <UnifiedShoppingItem>[]),
      ([_w53], pair),
      ([_w01], pair),
    ]) {
      expect(SentWeeks.of(asked, rows, now: _now)!.weeks, [
        '2026-W53',
        '2027-W01',
      ]);
    }
  });

  test('a new pair that shares a week with an earlier one takes all three', () {
    expect(SentWeeks.of([_w01, _w02], pair, now: _now)!.weeks, [
      '2026-W53',
      '2027-W01',
      '2027-W02',
    ]);
  });

  test('a week that has ended is left out, on its last day not yet', () {
    expect(
      SentWeeks.of([_w01], pair, now: DateTime(2027, 1, 3, 23))!.weeks,
      hasLength(2),
    );
    final after = SentWeeks.of([_w01], pair, now: DateTime(2027, 1, 4))!;
    expect(after.weeks, ['2027-W01']);
    expect(after.range.keys, ['2027-W01']);
    expect(
      SentWeeks.of([_w53], pair, now: DateTime(2027, 1, 4))!.weeks,
      ['2027-W01'],
      reason: 'an edit in the ended week computes the one still running',
    );
  });

  test('when every week has ended only the one asked for is computed', () {
    expect(
      SentWeeks.of([_w53], pair, now: DateTime(2027, 2))!.weeks,
      ['2026-W53'],
    );
  });

  test('a stored range that is backwards, unreal or too long is no range', () {
    expect(ShoppingWeeks.of('2027-W01', '2026-W53'), isNull);
    expect(ShoppingWeeks.of('2027-W53', '2027-W53'), isNull);
    expect(ShoppingWeeks.of('2026-W01', '2036-W01'), isNull);
    expect(ShoppingWeeks.of('2026-W52', '2027-W02')!.keys, [
      '2026-W52',
      '2026-W53',
      '2027-W01',
      '2027-W02',
    ]);
  });
}
