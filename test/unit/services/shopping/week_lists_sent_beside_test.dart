/// BUT-2548: which week the list was sent together with, from the rows on the
/// lists in memory.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/shopping/week_lists.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

class _MockShopping extends Mock implements UnifiedShoppingService {}

class _MockList extends Mock implements UnifiedShoppingList {}

const _w53 = '2026-W53';
const _w01 = '2027-W01';
final _first = DateTime(2026, 12, 28);
final _second = DateTime(2027, 1, 4);

/// The week list of [_w53], or the household's list, holding one menu row for
/// each of [weeks], all sent as vecka 53 and 1. [change] is what happened to a
/// row after the send.
WeekLists _lists(
  List<String> weeks, {
  bool sentTogether = true,
  bool household = false,
  ShoppingWeeks? range,
  UnifiedShoppingItem Function(UnifiedShoppingItem row)? change,
}) {
  final sent = WeekListReconciler.stamp([
    for (final week in weeks)
      UnifiedShoppingItem(
        id: week,
        name: 'gul lök',
        amount: 1,
        unit: 'st',
        origins: ShoppingItemOrigins.of(const []).withWeeks(
          week: week,
          sent: sentTogether ? range ?? ShoppingWeeks.of(_w53, _w01) : null,
        ),
      ),
  ], ShoppingRowOrigin.plan);
  final rows = [for (final row in sent) change?.call(row) ?? row];
  final list = _MockList();
  when(() => list.generatedForWeek).thenReturn(_w53);
  when(() => list.isHousehold).thenReturn(household);
  when(() => list.items).thenReturn(rows);
  when(
    () => list.menuItemIds,
  ).thenReturn([for (final row in rows) row.id]);
  final shopping = _MockShopping();
  when(() => shopping.lists).thenReturn([list]);
  // The household's list is not one of the person's own.
  when(() => shopping.personalLists).thenReturn([if (!household) list]);
  return WeekLists(
    MenuShoppingLinks(
      menuPlans: () => throw UnimplementedError(),
      recipes: () => throw UnimplementedError(),
      auth: () => throw UnimplementedError(),
      pantry: () => throw UnimplementedError(),
      shopping: () => shopping,
      analytics: () => null,
    ),
  );
}

T _during<T>(DateTime day, T Function() body) =>
    withClock(Clock.fixed(day), body);

void main() {
  final now = DateTime(2026, 12, 29);

  test('each of two sent weeks names the other', () {
    final lists = _lists([_w53, _w01]);
    _during(now, () {
      expect(lists.sentBeside(_first), _second);
      expect(lists.sentBeside(_second), _first);
    });
  });

  test('a week whose rows are all gone is not named', () {
    _during(now, () => expect(_lists([_w53]).sentBeside(_first), isNull));
  });

  for (final (where, household) in [
    ('the week list', false),
    ('the household list', true),
  ]) {
    test('on $where a ticked or hand-changed row does not name its week', () {
      for (final change in <UnifiedShoppingItem Function(UnifiedShoppingItem)>[
        (row) => row.copyWith(bought: true),
        (row) => row.copyWith(amount: 9),
      ]) {
        final lists = _lists(
          [_w53, _w01],
          household: household,
          change: (row) => row.id == _w01 ? change(row) : row,
        );
        _during(now, () {
          expect(lists.sentBeside(_first), isNull);
          expect(lists.sentBeside(_second), _first);
        });
      }
    });
  }

  test('of three sent weeks the next one is named, else the latest before', () {
    const w02 = '2027-W02';
    final lists = _lists(
      [_w53, _w01, w02],
      range: ShoppingWeeks.of(_w53, w02),
    );
    _during(now, () {
      expect(lists.sentBeside(_second), DateTime(2027, 1, 11));
      expect(lists.sentBeside(DateTime(2027, 1, 11)), _second);
    });
  });

  test('a week sent on its own names none', () {
    final lists = _lists([_w53], sentTogether: false);
    _during(now, () => expect(lists.sentBeside(_first), isNull));
  });

  test('a week that has ended is not named, and names none itself', () {
    final lists = _lists([_w53, _w01]);
    _during(DateTime(2027, 1, 5), () {
      expect(lists.sentBeside(_second), isNull);
      expect(lists.sentBeside(_first), isNull);
    });
  });
}
