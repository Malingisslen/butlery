/// BUT-2485: a shopping row's dishes are bounded however they come in, so a
/// shared list, which keeps every row inside one document, stays small.
library;

import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';

ShoppingItemOrigin _origin(
  String recipeId, {
  String? name,
  DayOfWeek? day = DayOfWeek.mon,
  ShoppingOriginMeal? meal = ShoppingOriginMeal.middag,
  double? amount = 1,
  String unit = 'st',
}) => ShoppingItemOrigin(
  recipeId: recipeId,
  recipeName: name ?? 'Rätt $recipeId',
  day: day,
  meal: meal,
  amount: amount,
  unit: unit,
);

/// The largest row the bounds allow: eight entries, every field at its cap,
/// names in two-byte letters, four extra amounts.
/// The first [swaps] dishes are swaps, with that name at its cap too.
ShoppingItemOrigins _largest({
  int idLength = ShoppingItemOrigins.maxIdLength,
  int swaps = 0,
}) {
  final name = 'å' * ShoppingItemOrigins.maxNameLength;
  final unit = 'x' * ShoppingItemOrigins.maxUnitLength;
  return ShoppingItemOrigins.of(
    [
      for (var i = 0; i < 8; i++)
        ShoppingItemOrigin(
          recipeId: '$i'.padLeft(idLength, 'r'),
          recipeName: name,
          day: DayOfWeek.values[i % 7],
          meal: ShoppingOriginMeal.lunchbox,
          amount: 99999.123456789,
          unit: unit,
          insteadOf: i < swaps
              ? 'ö' * ShoppingItemOrigins.maxInsteadOfLength
              : null,
        ),
    ],
    extraAmounts: [
      for (var i = 0; i < 4; i++) (amount: 99999.123456789, unit: unit),
    ],
  ).withPart(2);
}

/// Firestore's documented storage size of a value
/// (firebase.google.com/docs/firestore/storage-size): a string is its UTF-8
/// bytes plus one, a number, timestamp or reference eight, a boolean or null
/// one, a map the sum of its keys (as strings) and values, an array the sum of
/// its values.
int _storageSize(Object? value) {
  if (value == null || value is bool) return 1;
  if (value is num || value is Timestamp) return 8;
  if (value is String) return utf8.encode(value).length + 1;
  if (value is List) return value.fold(0, (n, v) => n + _storageSize(v));
  if (value is Map) {
    return value.entries.fold(
      0,
      (n, e) => n + _storageSize(e.key.toString()) + _storageSize(e.value),
    );
  }
  throw ArgumentError('unmeasured type ${value.runtimeType}');
}

/// A list document's size: its name
/// (`projects/…/documents/unified_shared_shopping_lists/<id>` counts as the
/// collection and id segments plus 16), its fields, plus 32.
int _documentSize(String id, Map<String, dynamic> fields) =>
    _storageSize('unified_shared_shopping_lists') +
    _storageSize(id) +
    16 +
    _storageSize(fields) +
    32;

/// The week row the rules test sends, timestamps written as
/// `{"__timestamp": iso}` so the TypeScript side can restore them.
Object? _jsonSafe(Object? value) {
  if (value is Timestamp) {
    return {'__timestamp': value.toDate().toUtc().toIso8601String()};
  }
  if (value is List) return value.map(_jsonSafe).toList();
  if (value is Map) {
    return {
      for (final e in value.entries) e.key.toString(): _jsonSafe(e.value),
    };
  }
  return value;
}

void main() {
  group('ShoppingItemOrigins.of', () {
    test('keeps at most eight entries and counts the rest', () {
      final origins = ShoppingItemOrigins.of([
        for (var i = 0; i < 11; i++) _origin('r$i'),
      ]);

      expect(origins.entries, hasLength(8));
      expect(origins.more, 3);
      expect(origins.dishCount, 11);
    });

    test('counts dishes, not placements: one dish on two days is one', () {
      final origins = ShoppingItemOrigins.of([
        _origin('kyckling', day: DayOfWeek.mon),
        _origin('tacos', day: DayOfWeek.tue),
        _origin('kyckling', day: DayOfWeek.thu),
      ]);

      expect(origins.dishCount, 2);
      expect(origins.more, 0);
      expect(
        origins.entries.map((o) => (o.recipeId, o.day)),
        [
          ('kyckling', DayOfWeek.mon),
          ('kyckling', DayOfWeek.thu),
          ('tacos', DayOfWeek.tue),
        ],
        reason: 'grouped by dish, in the order the dishes first appear',
      );
    });

    test('over the cap, every dish is named once before any dish twice', () {
      final origins = ShoppingItemOrigins.of([
        for (var day = 0; day < 7; day++)
          _origin('soppa', day: DayOfWeek.values[day]),
        for (var i = 0; i < 6; i++) _origin('extra$i'),
      ]);

      expect(origins.entries.map((o) => o.recipeId).toSet(), hasLength(7));
      expect(origins.dishCount, 7);
      expect(origins.more, 5);
    });

    test('cuts a long name at 80 code units without splitting an emoji', () {
      final long = '${'a' * 79}🍲tail';
      final origins = ShoppingItemOrigins.of([_origin('r', name: long)]);
      final name = origins.entries.single.recipeName;

      expect(name, 'a' * 79, reason: 'the emoji takes two units, so it goes');
      expect(
        ShoppingItemOrigins.of([
          _origin('r', name: 'b' * 200),
        ]).entries.single.recipeName,
        hasLength(80),
      );
    });

    test('drops an entry that breaks a bound, and keeps the rest', () {
      final origins = ShoppingItemOrigins.of([
        _origin(''),
        _origin('x' * 129),
        _origin('blank', name: '   '),
        _origin('nan', amount: double.nan),
        _origin('inf', amount: double.infinity),
        _origin('negative', amount: -1),
        _origin('huge', amount: 100001),
        _origin('unit', unit: 'u' * 25),
        _origin('ok', amount: null, unit: ''),
      ]);

      expect(origins.entries.map((o) => o.recipeId), ['ok']);
      expect(origins.dishCount, 1);
    });

    test('keeps at most four extra amounts, each a finite positive amount', () {
      final origins = ShoppingItemOrigins.of(
        const [],
        extraAmounts: const [
          (amount: 2, unit: 'dl'),
          (amount: double.nan, unit: 'g'),
          (amount: 0, unit: 'g'),
          (amount: 1, unit: 'msk'),
          (amount: 3, unit: 'st'),
          (amount: 4, unit: 'krm'),
          (amount: 5, unit: 'l'),
        ],
      );

      expect(origins.extraAmounts, [
        (amount: 2.0, unit: 'dl'),
        (amount: 1.0, unit: 'msk'),
        (amount: 3.0, unit: 'st'),
        (amount: 4.0, unit: 'krm'),
      ]);
    });
  });

  group('ShoppingItemOrigins.fromMap', () {
    test('drops a malformed entry instead of failing the row', () {
      final origins = ShoppingItemOrigins.fromMap({
        'entries': [
          'not a map',
          {'recipeId': 'a', 'recipeName': 'A', 'meal': 'brunch'},
          {'recipeId': 'b', 'recipeName': 'B', 'day': 'someday'},
          {'recipeId': 'c', 'recipeName': 'C', 'amount': '2'},
          {'recipeId': 7, 'recipeName': 'D'},
          {'recipeName': 'E'},
          {
            'recipeId': 'ok',
            'recipeName': 'Ok',
            'day': 'fri',
            'meal': 'lunchbox',
            'amount': 2,
            'unit': 'dl',
          },
        ],
        'more': 'many',
        'dishes': null,
        'extraAmounts': [
          {'amount': 'x', 'unit': 'g'},
          {'amount': 1.5, 'unit': 'dl'},
        ],
      })!;

      expect(origins.entries, [
        const ShoppingItemOrigin(
          recipeId: 'ok',
          recipeName: 'Ok',
          day: DayOfWeek.fri,
          meal: ShoppingOriginMeal.lunchbox,
          amount: 2,
          unit: 'dl',
        ),
      ]);
      expect(origins.more, 0);
      expect(origins.dishCount, 1);
      expect(origins.extraAmounts, [(amount: 1.5, unit: 'dl')]);
    });

    test('a stored value that is not a map reads as no origins', () {
      expect(ShoppingItemOrigins.fromMap(null), isNull);
      expect(ShoppingItemOrigins.fromMap('x'), isNull);
      expect(ShoppingItemOrigins.fromMap(const [1, 2]), isNull);
    });

    test('a hand-written row past every bound is bounded on read', () {
      final origins = ShoppingItemOrigins.fromMap({
        'entries': [
          for (var i = 0; i < 50; i++)
            {'recipeId': 'r$i', 'recipeName': 'n' * 5000, 'amount': 1e300},
          for (var i = 0; i < 50; i++)
            {'recipeId': 'k$i', 'recipeName': 'n' * 5000},
        ],
        'more': 1 << 40,
        'dishes': -3,
      })!;

      expect(origins.entries, hasLength(8));
      expect(
        origins.entries.map((o) => o.recipeName.length),
        everyElement(80),
      );
      expect(origins.more, ShoppingItemOrigins.maxCount);
      expect(origins.dishCount, 50, reason: 'never below the kept dishes');
    });

    test('a stored count of more dishes than are kept is kept', () {
      final stored = ShoppingItemOrigins.of([
        for (var i = 0; i < 12; i++) _origin('r$i'),
      ]);

      final read = ShoppingItemOrigins.fromMap(stored.toMap())!;

      expect(read, stored);
      expect(read.dishCount, 12);
      expect(read.more, 4);
    });
  });

  group('UnifiedShoppingItem', () {
    final origins = ShoppingItemOrigins.of(
      [
        _origin('kyckling', amount: 600, unit: 'g'),
        _origin('tacos', day: null, meal: null, amount: null, unit: ''),
      ],
      extraAmounts: const [(amount: 2, unit: 'dl')],
    );
    final row = UnifiedShoppingItem(
      id: 'row',
      name: 'Kycklingfilé',
      amount: 600,
      unit: 'g',
      origins: origins,
      pantryMark: ShoppingRowPantryMark.maybeAtHome,
    );

    test('origins and the pantry mark survive Firestore and JSON', () {
      for (final read in [
        UnifiedShoppingItem.fromFirestore(row.toFirestore()),
        UnifiedShoppingItem.fromJson(
          jsonDecode(jsonEncode(row.toJson())) as Map<String, dynamic>,
        ),
      ]) {
        expect(read.origins, origins);
        expect(read.pantryMark, ShoppingRowPantryMark.maybeAtHome);
      }
    });

    test('a row written before the fields existed reads with neither', () {
      final legacy = UnifiedShoppingItem.fromFirestore(const {
        'id': 'old',
        'name': 'mjölk',
        'amount': 1,
        'pantryMark': 'somethingNew',
      });

      expect(legacy.origins, isNull);
      expect(legacy.pantryMark, isNull);
    });

    test('an edit, a tick, a claim and a release keep both', () {
      for (final next in [
        row.copyWith(amount: 700),
        row.togglePurchased(userId: 'u'),
        row.assign(userId: 'u', displayName: 'U'),
        row.unassign(),
        row.withPreviousSnapshot(null),
      ]) {
        expect(next.origins, origins);
        expect(next.pantryMark, ShoppingRowPantryMark.maybeAtHome);
      }
      final cleared = row.copyWith(clearOrigins: true, clearPantryMark: true);
      expect(cleared.origins, isNull);
      expect(cleared.pantryMark, isNull);
    });

    test('origins carry no user id and no display name', () {
      final keys = <String>{};
      void walk(Object? node) {
        if (node is Map) {
          for (final e in node.entries) {
            keys.add(e.key.toString());
            walk(e.value);
          }
        } else if (node is List) {
          node.forEach(walk);
        }
      }

      walk(_largest().toMap());
      expect(
        keys.where((k) => k.endsWith('UserId') || k.endsWith('DisplayName')),
        isEmpty,
      );
    });
  });

  group('a dish bought as another alternative (V-104)', () {
    ShoppingItemOrigin swap(String id, [String? insteadOf = 'smör']) =>
        ShoppingItemOrigin(
          recipeId: id,
          recipeName: 'Rätt $id',
          amount: 50,
          unit: 'g',
          insteadOf: insteadOf,
        );

    test('the row is a swap when every dish swapped away from one thing', () {
      expect(
        ShoppingItemOrigins.of([swap('a'), swap('b')]).insteadOf,
        'smör',
      );
    });

    test('a row also bought as itself, or for two things, is no swap', () {
      expect(
        ShoppingItemOrigins.of([swap('a'), swap('b', null)]).insteadOf,
        isNull,
      );
      expect(
        ShoppingItemOrigins.of([swap('a', null), swap('b')]).insteadOf,
        isNull,
      );
      expect(
        ShoppingItemOrigins.of([swap('a'), swap('b', 'olja')]).insteadOf,
        isNull,
      );
      expect(ShoppingItemOrigins.of(const []).insteadOf, isNull);
    });

    test('a dish the cap leaves out still counts', () {
      final eight = [for (var i = 0; i < 8; i++) swap('$i')];

      expect(ShoppingItemOrigins.of([...eight, swap('x')]).insteadOf, 'smör');
      final mixed = ShoppingItemOrigins.of([...eight, swap('x', null)]);
      expect(mixed.more, 1);
      expect(mixed.insteadOf, isNull);
      expect(ShoppingItemOrigins.fromMap(mixed.toMap())!.insteadOf, isNull);
    });

    test('survives a stored round trip, and is stored only when set', () {
      final stored = ShoppingItemOrigins.of([swap('a')]);
      expect(ShoppingItemOrigins.fromMap(stored.toMap()), stored);
      expect(swap('a').toMap()['insteadOf'], 'smör');
      expect(swap('a', null).toMap().keys, isNot(contains('insteadOf')));
    });

    test('a value out of bounds is dropped and the dish is kept', () {
      for (final bad in <Object?>['', '  ', 'x' * 61, 5]) {
        final read = ShoppingItemOrigins.fromMap({
          'entries': [
            {...swap('a', null).toMap(), 'insteadOf': bad},
          ],
        })!;
        expect(read.entries, [swap('a', null)], reason: '$bad');
      }
    });

    test('joined with a row that swapped nothing, the row is no swap', () {
      final swapped = ShoppingItemOrigins.of([swap('a')]);
      final plain = ShoppingItemOrigins.of([swap('b', null)]);

      expect(ShoppingItemOrigins.join(swapped, swapped)!.insteadOf, 'smör');
      expect(ShoppingItemOrigins.join(swapped, plain)!.insteadOf, isNull);
      expect(ShoppingItemOrigins.join(swapped, null)!.insteadOf, isNull);
      expect(ShoppingItemOrigins.join(null, swapped)!.insteadOf, isNull);
    });

    test('a renamed row is no swap; another edit keeps it', () {
      final row = UnifiedShoppingItem(
        name: 'margarin',
        amount: 50,
        unit: 'g',
        origins: ShoppingItemOrigins.of([swap('a')]).withWeek('2026-W51'),
      );

      expect(row.copyWith(amount: 100).origins!.insteadOf, 'smör');
      expect(row.copyWith(name: 'margarin').origins!.insteadOf, 'smör');
      final renamed = row.copyWith(name: 'olja').origins!;
      expect(renamed.insteadOf, isNull);
      expect(renamed.entries.single.recipeId, 'a');
      expect(renamed.week, '2026-W51');
    });
  });

  group('which purchase of a fresh food the row is (BUT-2545)', () {
    final base = ShoppingItemOrigins.of(const [
      ShoppingItemOrigin(recipeId: 'a', recipeName: 'Rätt a'),
    ]);

    test('survives a write and a read, and only a later part is stored', () {
      expect(base.part, 1);
      expect(base.toMap().containsKey('part'), isFalse);
      expect(ShoppingItemOrigins.fromMap(base.toMap())!.part, 1);

      final second = base.withPart(2);
      expect(second.toMap()['part'], 2);
      expect(ShoppingItemOrigins.fromMap(second.toMap()), second);
      expect(second, isNot(base));
    });

    test('a value out of bounds reads as the first', () {
      for (final bad in <Object?>[0, -1, 15, 2.5, '2', null]) {
        final read = ShoppingItemOrigins.fromMap({
          ...base.toMap(),
          'part': bad,
        })!;
        expect(read.part, 1, reason: '$bad');
      }
      expect(base.withPart(14).part, 14);
      expect(base.withPart(15).part, 1);
    });

    test('follows the row, and a joined row keeps it only when both have '
        'it', () {
      final second = base.withPart(2);
      expect(second.withWeek('2026-W51').part, 2);
      expect(second.withoutSwaps().part, 2);
      expect(ShoppingItemOrigins.join(second, second)!.part, 2);
      expect(ShoppingItemOrigins.join(second, base)!.part, 1);
      expect(ShoppingItemOrigins.join(second, null)!.part, 1);
      expect(ShoppingItemOrigins.join(null, second)!.part, 1);
    });
  });

  group('size of a shared list (BUT-2485 villkor 4)', () {
    UnifiedShoppingList listOf(
      ShoppingItemOrigins origins,
    ) => UnifiedShoppingList.collaborative(
      name: 'Veckans handla',
      ownerId: 'owner-uid-0000000000000000000',
      ownerDisplayName: 'Anna Andersson',
      memberPermissions: const {
        'owner-uid-0000000000000000000': SharedListPermission.admin,
      },
      items: [
        for (var i = 0; i < 200; i++)
          WeekListReconciler.stamp([
            UnifiedShoppingItem(
              id: 'f47ac10b-58cc-4372-a567-0e02b2c3d4${i.toString().padLeft(2, '0')}',
              name: 'Kycklinglårfilé utan skinn',
              amount: 1234.5,
              unit: 'förpackning',
              category: ShoppingCategory.meatFish,
              ingredientId: 'kycklinglarfile',
              origins: origins,
              pantryMark: ShoppingRowPantryMark.checkDate,
            ),
          ], ShoppingRowOrigin.plan).single,
      ],
    );

    // Measured 2026-12-26 with this test: 971 697 B at every bound,
    // 589 297 B with 20-character recipe ids and no swaps, 120 297 B without
    // dishes.
    test('200 rows with eight dishes each fit in one document', () {
      final worst = listOf(_largest(swaps: 8));
      final realistic = listOf(_largest(idLength: 20));
      final none = listOf(ShoppingItemOrigins.of(const []));

      final worstBytes = _documentSize(
        'AbCdEfGhIjKlMnOpQrSt',
        worst.toFirestore(),
      );
      final realisticBytes = _documentSize(
        'AbCdEfGhIjKlMnOpQrSt',
        realistic.toFirestore(),
      );
      final noneBytes = _documentSize(
        'AbCdEfGhIjKlMnOpQrSt',
        none.toFirestore(),
      );
      // ignore: avoid_print
      print(
        'BUT-2485 size: 200 rows x 8 origins at every bound = $worstBytes B; '
        'with 20-character recipe ids = $realisticBytes B; '
        'the same rows without dishes = $noneBytes B; '
        'JSON of the worst = '
        '${utf8.encode(jsonEncode(worst.toJson())).length} B',
      );

      expect(worstBytes, lessThan(1024 * 1024));
    });
  });

  // The rules test (`functions/src/__tests__/shared-shopping-lists-rules.test.ts`)
  // sends this row to the emulator. Pinned here so the two cannot drift: run
  // with UPDATE_ORIGINS_FIXTURE=1 to rewrite it after a model change.
  test('the rules fixture is the row the week writes today', () {
    final row = withClock(
      Clock.fixed(DateTime.utc(2026, 12, 6, 12)),
      () => WeekListReconciler.stamp([
        UnifiedShoppingItem(
          id: 'fixture-row',
          name: 'Kycklingfilé',
          amount: 600,
          unit: 'g',
          category: ShoppingCategory.meat,
          origins: _largest(swaps: 1),
          pantryMark: ShoppingRowPantryMark.maybeAtHome,
        ),
      ], ShoppingRowOrigin.plan).single,
    );
    final expected = const JsonEncoder.withIndent(
      '  ',
    ).convert(_jsonSafe(row.toFirestore()));
    final file = File(
      'functions/src/__tests__/fixtures/shopping-week-row-with-origins.json',
    );
    if (Platform.environment['UPDATE_ORIGINS_FIXTURE'] == '1') {
      file.writeAsStringSync('$expected\n');
    }

    expect(file.readAsStringSync(), '$expected\n');
  });
}
