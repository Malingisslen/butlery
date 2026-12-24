import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/models/category_preferences.dart';
import 'package:butlery/models/shopping_store.dart';

/// One edit of [CategoryPreferences], holding only what it touches, so a save
/// from a phone with an older copy leaves everything else as stored.
class CategoryPreferencesChange {
  final Map<String, String> itemCategoryOverrides;
  final List<String>? defaultCategoryOrder;
  final ShoppingStore? addedStore;

  /// Without the store's name: written after another phone removed the store,
  /// it leaves an entry that is not read as a store.
  final ({String storeId, List<String> order})? storeOrder;
  final String? removedStoreId;

  /// An empty string means that the list uses no store.
  final Map<String, String> activeStoreByList;

  /// Stores the document should already hold, written whole beside the edit.
  /// They are no part of the edit, so [applyTo] leaves them out.
  final List<ShoppingStore>? carriedStores;

  const CategoryPreferencesChange({
    this.itemCategoryOverrides = const {},
    this.defaultCategoryOrder,
    this.addedStore,
    this.storeOrder,
    this.removedStoreId,
    this.activeStoreByList = const {},
    this.carriedStores,
  });

  CategoryPreferencesChange._carrying(
    CategoryPreferencesChange change,
    List<ShoppingStore> oldStores,
  ) : itemCategoryOverrides = change.itemCategoryOverrides,
      defaultCategoryOrder = change.defaultCategoryOrder,
      addedStore = change.addedStore,
      storeOrder = change.storeOrder,
      removedStoreId = change.removedStoreId,
      activeStoreByList = change.activeStoreByList,
      carriedStores = [
        for (final store in oldStores)
          if (store.id != change.removedStoreId) store,
      ];

  /// This change with every store of the old list in the same write, for a
  /// document with [CategoryPreferences.storesInOldList]. A change that is not
  /// about the stores leaves the list alone and carries nothing.
  CategoryPreferencesChange carryingOldStores(List<ShoppingStore> oldStores) =>
      _touchesStores
      ? CategoryPreferencesChange._carrying(this, oldStores)
      : this;

  bool get _touchesStores =>
      addedStore != null || storeOrder != null || removedStoreId != null;

  CategoryPreferences applyTo(CategoryPreferences preferences) {
    return preferences.copyWith(
      itemCategoryOverrides: {
        ...preferences.itemCategoryOverrides,
        ...itemCategoryOverrides,
      },
      defaultCategoryOrder: defaultCategoryOrder,
      stores: [
        for (final store in preferences.stores)
          if (store.id != removedStoreId)
            store.id == storeOrder?.storeId
                ? store.copyWith(categoryOrder: storeOrder!.order)
                : store,
        ?addedStore,
      ],
      storesInOldList: preferences.storesInOldList && !_touchesStores,
      activeStoreByList: {
        ...preferences.activeStoreByList,
        ...activeStoreByList,
      },
    );
  }

  /// For a merge write. A field the change does not touch is left out: an
  /// empty map in a merge write replaces the stored one.
  Map<String, dynamic> toFirestore() {
    final carried = carriedStores;
    final stores = <String, dynamic>{
      for (final store in carried ?? const <ShoppingStore>[])
        store.id: store.toFirestore(),
      if (addedStore case final store?) store.id: store.toFirestore(),
      if (storeOrder case (:final storeId, :final order))
        storeId: {
          ...?carried?.where((s) => s.id == storeId).firstOrNull?.toFirestore(),
          'categoryOrder': order,
        },
      // A delete alone does nothing to the old list, so the last store of it
      // leaves an entry without a name, which is not read as a store.
      ?removedStoreId: carried != null && carried.isEmpty
          ? <String, dynamic>{}
          : FieldValue.delete(),
    };
    return {
      if (itemCategoryOverrides.isNotEmpty)
        'itemCategoryOverrides': itemCategoryOverrides,
      'defaultCategoryOrder': ?defaultCategoryOrder,
      if (stores.isNotEmpty) 'stores': stores,
      if (activeStoreByList.isNotEmpty) 'activeStoreByList': activeStoreByList,
      'updatedAt': Timestamp.fromDate(clock.now()),
    };
  }
}
