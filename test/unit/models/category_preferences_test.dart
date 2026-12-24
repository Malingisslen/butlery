/// Unit tests for CategoryPreferences.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/category_preferences_change.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';

void main() {
  group('default constructor', () {
    test('id defaults to "shopping"', () {
      expect(CategoryPreferences().id, 'shopping');
    });

    test('itemCategoryOverrides defaults to empty map', () {
      expect(CategoryPreferences().itemCategoryOverrides, isEmpty);
    });

    test(
      'defaultCategoryOrder defaults to ShoppingCategory.defaultStoreOrder',
      () {
        expect(
          CategoryPreferences().defaultCategoryOrder,
          ShoppingCategory.defaultStoreOrder,
        );
      },
    );

    test('updatedAt defaults to clock.now()', () {
      withClock(Clock.fixed(DateTime.utc(2026, 5, 23, 12)), () {
        expect(CategoryPreferences().updatedAt, DateTime.utc(2026, 5, 23, 12));
      });
    });
  });

  group('copyWith', () {
    test('preserves id; replaces overrides', () {
      final base = CategoryPreferences(
        itemCategoryOverrides: const {'mjölk': 'dairy'},
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      final copy = base.copyWith(
        itemCategoryOverrides: const {'bröd': 'bread_grain'},
      );
      expect(copy.id, 'shopping');
      expect(copy.itemCategoryOverrides, {'bröd': 'bread_grain'});
      expect(copy.defaultCategoryOrder, base.defaultCategoryOrder);
    });

    test('stamps updatedAt to clock.now() on copy', () {
      final base = CategoryPreferences(updatedAt: DateTime.utc(2025, 1, 1));
      withClock(Clock.fixed(DateTime.utc(2026, 5, 23)), () {
        expect(base.copyWith().updatedAt, DateTime.utc(2026, 5, 23));
      });
    });
  });

  group('serialization round-trip', () {
    test(
      'a change emits Timestamp for updatedAt + raw maps for the rest',
      () {
        final payload = const CategoryPreferencesChange(
          itemCategoryOverrides: {'mjölk': 'dairy'},
          defaultCategoryOrder: ['dairy', 'fruit_veg'],
        ).toFirestore();
        expect(payload['itemCategoryOverrides'], {'mjölk': 'dairy'});
        expect(payload['defaultCategoryOrder'], ['dairy', 'fruit_veg']);
        expect(payload['updatedAt'], isA<Timestamp>());
      },
    );

    test('fromFirestore parses overrides + order + timestamp', () {
      final restored = CategoryPreferences.fromFirestore({
        'itemCategoryOverrides': {'mjölk': 'dairy', 'bröd': 'bread_grain'},
        'defaultCategoryOrder': ['dairy', 'fruit_veg'],
        'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1)),
      });
      expect(restored.itemCategoryOverrides, {
        'mjölk': 'dairy',
        'bröd': 'bread_grain',
      });
      expect(restored.defaultCategoryOrder, ['dairy', 'fruit_veg']);
      expect(restored.updatedAt.toUtc(), DateTime.utc(2026, 1, 1));
    });

    test(
      'fromFirestore coerces non-string override values via .toString()',
      () {
        final restored = CategoryPreferences.fromFirestore({
          'itemCategoryOverrides': {'foo': 42, 'bar': true},
          'defaultCategoryOrder': const <String>[],
          'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1)),
        });
        expect(restored.itemCategoryOverrides, {'foo': '42', 'bar': 'true'});
      },
    );
  });

  group('normalizeItemName', () {
    test('trim + lowercase', () {
      expect(CategoryPreferences.normalizeItemName('  Mjölk  '), 'mjölk');
    });

    test('passthrough for already-normalized', () {
      expect(CategoryPreferences.normalizeItemName('bröd'), 'bröd');
    });

    test('handles empty / whitespace-only', () {
      expect(CategoryPreferences.normalizeItemName(''), '');
      expect(CategoryPreferences.normalizeItemName('   '), '');
    });
  });

  group('stores', () {
    test('round-trip keeps stores and the store picked per list', () {
      const change = CategoryPreferencesChange(
        addedStore: ShoppingStore(
          id: 's1',
          name: 'ICA',
          categoryOrder: ['dairy'],
        ),
        activeStoreByList: {'list1': 's1'},
      );
      final back = CategoryPreferences.fromFirestore(change.toFirestore());
      expect(back.stores.single.name, 'ICA');
      expect(back.stores.single.categoryOrder, ['dairy']);
      expect(back.activeStoreByList, {'list1': 's1'});
    });

    test('a document from before stores existed has none', () {
      final back = CategoryPreferences.fromFirestore({
        'defaultCategoryOrder': ['dairy'],
      });
      expect(back.stores, isEmpty);
      expect(back.activeStoreByList, isEmpty);
    });

    test('one damaged store row is skipped, the rest are kept', () {
      final back = CategoryPreferences.fromFirestore({
        'stores': {
          's1': {'name': 'ICA'},
          's2': {
            'categoryOrder': ['dairy'],
          },
          's3': 'junk',
        },
      });
      expect(back.stores.map((s) => s.id), ['s1']);
    });

    test('stores come in the order they were added, whatever the order in the '
        'document', () {
      final back = CategoryPreferences.fromFirestore({
        'stores': {
          'store_3': {'name': 'Coop'},
          'store_1': {'name': 'ICA'},
          'store_2': {'name': 'Willys'},
        },
      });
      expect(back.stores.map((s) => s.name), ['ICA', 'Willys', 'Coop']);
    });

    test('the list shape from before BUT-2669 is read, damaged rows '
        'skipped', () {
      final back = CategoryPreferences.fromFirestore({
        'stores': [
          {
            'id': 's1',
            'name': 'ICA',
            'categoryOrder': ['dairy'],
          },
          {'name': 'no id'},
          'junk',
          {'id': 's2', 'name': 'Coop'},
        ],
      });
      expect(back.stores.map((s) => s.name), ['ICA', 'Coop']);
      expect(back.stores.first.categoryOrder, ['dairy']);
      expect(back.storesInOldList, isTrue);
    });

    test('removing the only store of an old list writes an entry, since a '
        'removed key alone leaves the list as stored', () {
      const change = CategoryPreferencesChange(removedStoreId: 's1');
      expect(change.carryingOldStores(const []).toFirestore()['stores'], {
        's1': <String, dynamic>{},
      });
    });

    test('a change writes only what it touches', () {
      expect(
        const CategoryPreferencesChange(
          storeOrder: (storeId: 's1', order: ['dairy']),
        ).toFirestore()..remove('updatedAt'),
        {
          'stores': {
            's1': {
              'categoryOrder': ['dairy'],
            },
          },
        },
      );
    });
  });
}
