import 'package:clock/clock.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';

/// Per-user category preferences for shopping lists.
/// Stores item→category overrides, default category display order and the
/// user's own stores (each with its own order) and which one a list uses.
class CategoryPreferences {
  final String id;
  final Map<String, String> itemCategoryOverrides;
  final List<String> defaultCategoryOrder;
  final List<ShoppingStore> stores;

  /// The document still holds the stores as the list they were before
  /// BUT-2669, which a merge write of one store would replace whole.
  final bool storesInOldList;
  final Map<String, String> activeStoreByList;
  final DateTime updatedAt;

  CategoryPreferences({
    this.id = 'shopping',
    this.itemCategoryOverrides = const {},
    List<String>? defaultCategoryOrder,
    this.stores = const [],
    this.storesInOldList = false,
    this.activeStoreByList = const {},
    DateTime? updatedAt,
  }) : defaultCategoryOrder =
           defaultCategoryOrder ?? ShoppingCategory.defaultStoreOrder,
       updatedAt = updatedAt ?? clock.now();

  CategoryPreferences copyWith({
    Map<String, String>? itemCategoryOverrides,
    List<String>? defaultCategoryOrder,
    List<ShoppingStore>? stores,
    bool? storesInOldList,
    Map<String, String>? activeStoreByList,
    DateTime? updatedAt,
  }) {
    return CategoryPreferences(
      id: id,
      itemCategoryOverrides:
          itemCategoryOverrides ?? this.itemCategoryOverrides,
      defaultCategoryOrder: defaultCategoryOrder ?? this.defaultCategoryOrder,
      stores: stores ?? this.stores,
      storesInOldList: storesInOldList ?? this.storesInOldList,
      activeStoreByList: activeStoreByList ?? this.activeStoreByList,
      updatedAt: updatedAt ?? clock.now(),
    );
  }

  factory CategoryPreferences.fromFirestore(Map<String, dynamic> data) {
    return CategoryPreferences(
      itemCategoryOverrides: SerializationUtils.safeMap(
        data,
        'itemCategoryOverrides',
      ).map((k, v) => MapEntry(k, v.toString())),
      defaultCategoryOrder: SerializationUtils.safeStringList(
        data,
        'defaultCategoryOrder',
      ),
      stores: _storesFrom(data['stores']),
      storesInOldList: data['stores'] is List,
      activeStoreByList: SerializationUtils.safeMap(
        data,
        'activeStoreByList',
      ).map((k, v) => MapEntry(k, v.toString())),
      updatedAt: SerializationUtils.safeDateTime(data, 'updatedAt'),
    );
  }

  /// In the order they were added: a stored map has no order of its own, and a
  /// store's id starts with the time it was added.
  static List<ShoppingStore> _storesFrom(Object? stored) => [
    if (stored is Map)
      for (final MapEntry(:key, :value) in stored.entries)
        ?ShoppingStore.tryFromFirestore(key, value),
    if (stored is List)
      for (final row in stored)
        if (row is Map) ?ShoppingStore.tryFromFirestore(row['id'], row),
  ]..sort((a, b) => a.id.compareTo(b.id));

  /// Normalize item name for consistent lookups
  static String normalizeItemName(String name) {
    return name.trim().toLowerCase();
  }
}
