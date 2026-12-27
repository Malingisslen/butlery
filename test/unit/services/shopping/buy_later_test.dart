import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/shopping/buy_later.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-W53 runs Monday 28 December to Sunday 3 January 2027.
const _week = '2026-W53';
final _monday = DateTime(2026, 12, 28);

UnifiedShoppingItem _item(
  List<DayOfWeek?> days, {
  String name = 'Laxfilé',
  bool bought = false,
  String? week,
  int dishes = 0,
}) {
  final origins = ShoppingItemOrigins.of([
    for (final (i, day) in days.indexed)
      ShoppingItemOrigin(recipeId: 'r$i', recipeName: 'Rätt $i', day: day),
    for (var i = 0; i < dishes; i++)
      ShoppingItemOrigin(
        recipeId: 'x$i',
        recipeName: 'Extra $i',
        day: days.first,
      ),
  ]);
  return UnifiedShoppingItem(
    id: 'i1',
    name: name,
    amount: 600,
    unit: 'g',
    category: 'Kött & fisk',
    bought: bought,
    origins: week == null ? origins : origins.withWeek(week),
  );
}

BuyLater? _on(
  UnifiedShoppingItem item,
  DateTime today, [
  String? week = _week,
]) => BuyLater.of(item, week: week, today: today);

DateTime _day(int offset) =>
    DateTime(_monday.year, _monday.month, _monday.day + offset);

void main() {
  test('a row for two weeks gets no badge: only food that keeps has one '
      '(BUT-2548)', () {
    final one = _item([DayOfWeek.sat], week: _week);
    // Premise: the same row for one week does.
    expect(_on(one, _day(0)), isNotNull);
    final two = one.copyWith(
      origins: one.origins!.withWeeks(week: _week, lastWeek: '2027-W01'),
    );
    expect(_on(two, _day(0)), isNull);
  });

  group('weekStartOfKey', () {
    test('a week across the new year', () {
      expect(IsoWeekUtils.weekStartOfKey(_week), _monday);
    });

    test('a key of no real week is null', () {
      for (final key in ['2025-W53', '2026-W00', '2026-W54', 'vecka 3', '']) {
        expect(IsoWeekUtils.weekStartOfKey(key), isNull, reason: key);
      }
    });

    test('every Monday of five years, clock changes included', () {
      var monday = DateTime(2025, 12, 29);
      for (var i = 0; i < 260; i++) {
        expect(
          IsoWeekUtils.weekStartOfKey(IsoWeekUtils.weekKeyOf(monday)),
          monday,
        );
        monday = DateTime(monday.year, monday.month, monday.day + 7);
      }
    });
  });

  group('when the badge shows', () {
    test('salmon on Saturday, seen each day of the week', () {
      final item = _item([DayOfWeek.sat]);
      final keeps = _on(item, _monday)!.days;
      for (var today = 0; today < 7; today++) {
        final later = _on(item, _day(today));
        expect(later != null, 5 - today > keeps, reason: 'day $today');
        if (later != null) {
          expect(later.first, DateTime.utc(2027, 1, 2));
          expect(later.buyFrom, DateTime.utc(2027, 1, 2 - keeps));
          expect(later.freezes, isTrue);
        }
      }
    });

    test('decided and bought from the last day, named after the first', () {
      // Days 5 and 7: one window, so one row.
      final item = _item([DayOfWeek.sun, DayOfWeek.fri]);
      final keeps = _on(item, _monday)!.days;
      final later = _on(item, _monday)!;
      expect(later.first, DateTime.utc(2027, 1, 1));
      expect(later.buyFrom, DateTime.utc(2027, 1, 3 - keeps));
      // The first day is within reach, the last is not yet.
      expect(_on(item, _day(5 - keeps)), isNotNull);
      expect(_on(item, _day(6 - keeps)), isNull);
    });

    test('a row the food cannot last across says nothing', () {
      expect(_on(_item([DayOfWeek.mon, DayOfWeek.sun]), _monday), isNull);
    });

    test('a day that has passed says nothing', () {
      expect(_on(_item([DayOfWeek.tue]), _day(12)), isNull);
    });

    test('the clock change in March takes no day away', () {
      final later = BuyLater.of(
        _item([DayOfWeek.sun]),
        week: '2027-W12',
        today: DateTime(2027, 3, 23, 23, 30),
      );
      expect(later, isNotNull);
      expect(later!.buyFrom, DateTime.utc(2027, 3, 28 - later.days));
    });

    test('nothing when the app cannot tell', () {
      final sat = [DayOfWeek.sat];
      expect(_on(_item(sat, bought: true), _monday), isNull);
      expect(_on(_item(sat), _monday, null), isNull);
      expect(_on(_item(sat), _monday, 'skräp'), isNull);
      expect(_on(_item([DayOfWeek.sat, null]), _monday), isNull);
      expect(_on(_item(sat, dishes: 9), _monday), isNull);
      expect(_on(_item(sat, name: 'Pasta'), _monday), isNull);
    });
  });

  group('weekOfRow', () {
    UnifiedShoppingList list(ListType type, {List<String>? menuIds}) =>
        UnifiedShoppingList(
          id: 'l',
          name: 'Lista',
          ownerId: 'u',
          ownerDisplayName: 'U',
          type: type,
          generatedForWeek: _week,
          menuItemIds: menuIds,
        );
    final plain = _item([DayOfWeek.sat]);
    final stamped = _item([DayOfWeek.sat], week: '2027-W01');

    test("the week's own list covers only the rows the menu wrote", () {
      final own = list(ListType.personal, menuIds: ['i1']);
      expect(BuyLater.weekOfRow(own, plain), _week);
      expect(BuyLater.weekOfRow(own, stamped), '2027-W01');
      expect(
        BuyLater.weekOfRow(list(ListType.personal), plain),
        isNull,
      );
    });

    test("the household's rows carry their own week", () {
      final home = list(ListType.household, menuIds: ['i1']);
      expect(BuyLater.weekOfRow(home, stamped), '2027-W01');
      expect(BuyLater.weekOfRow(home, plain), isNull);
    });

    test('a list shared with friends has none', () {
      final shared = list(ListType.collaborative, menuIds: ['i1']);
      expect(BuyLater.weekOfRow(shared, stamped), isNull);
      expect(BuyLater.weekOfRow(shared, plain), isNull);
      expect(BuyLater.weekOfRow(null, stamped), isNull);
    });
  });
}
