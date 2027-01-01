/// ViewModel for the "Skafferiet" (pantry) feature.
library;

import 'package:butlery/services/search/forgiving_ingredient_search.dart';
import 'package:clock/clock.dart';

import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/ingredients/name_slip.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/mixins/debounce_mixin.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/pantry/household_pantry_merge_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// How "Lägg ihop" ended, so the view can pick the message.
enum PantryMergeOutcome {
  merged,
  tooLarge,
  boxesTooLarge,
  disabled,
  failed,
}

class PantryViewModel extends BaseViewModel with DebounceMixin {
  final PantryService _pantryService;
  final IngredientRepository _ingredientRepository;

  PantryViewModel({
    required PantryService pantryService,
    required IngredientRepository ingredientRepository,
    HouseholdPantryMergeService? mergeService,
  }) : _pantryService = pantryService,
       _ingredientRepository = ingredientRepository,
       _mergeServiceOverride = mergeService;

  final HouseholdPantryMergeService? _mergeServiceOverride;

  // Resolved at use: the service is user-scoped and absent when the
  // household feature is not registered.
  HouseholdPantryMergeService? get _mergeService =>
      _mergeServiceOverride ??
      ServiceLocator.tryGet<HouseholdPantryMergeService>();

  /// Own pantry rows and own fridge and freezer boxes still waiting for the
  /// person's "Lägg ihop"; 0 and 0 hides the row.
  int _ownItemsToMerge = 0;
  int _ownBoxesToMerge = 0;
  int get ownItemsToMerge => _ownItemsToMerge;
  int get ownBoxesToMerge => _ownBoxesToMerge;

  List<PantryItem> _items = [];
  List<PantryItem> get items => _items;

  List<PantryItem> itemsByLocation(PantryLocation loc) =>
      _items.where((i) => i.location == loc).toList();

  /// Items expired or within the 3-day threshold, nearest-expiry first.
  /// Items without an expiry date are always fresh, so excluded.
  List<PantryItem> get expiringItems {
    final filtered = _items
        .where(
          (i) =>
              i.expiryStatus == PantryExpiryStatus.expiringSoon ||
              i.expiryStatus == PantryExpiryStatus.expired,
        )
        .toList();
    filtered.sort(
      (a, b) => (a.expiryDate ?? DateTime(9999)).compareTo(
        b.expiryDate ?? DateTime(9999),
      ),
    );
    return filtered;
  }

  bool get isEmpty => _items.isEmpty;

  List<IngredientData> _searchResults = [];
  List<IngredientData> get searchResults => _searchResults;

  String? _lastSearchQuery;

  String? _currentUserId() =>
      ServiceLocator.get<PermissionService>().currentUserId;

  Future<void> loadPantry() async {
    final userId = _currentUserId();
    if (userId == null) return;

    await executeAsyncVoid(
      () async {
        _pantryService.refreshPantry();
        _items = await _pantryService.getAll(userId);
      },
      errorPrefix: AppLocale.current.pantryLoadFailed,
    );
    await _loadOwnRowsToMerge(userId);
  }

  // A failed check never blocks the pantry: the offer is simply not shown.
  Future<void> _loadOwnRowsToMerge(String userId) async {
    final service = _mergeService;
    if (service == null) return;
    OwnRowsToMerge pending = (items: 0, boxes: 0);
    try {
      pending = await service.pendingOwnRows(userId);
    } catch (e) {
      AppLogger.warning('Could not check the own pantry for a merge: $e');
    }
    if (isDisposed ||
        (pending.items == _ownItemsToMerge &&
            pending.boxes == _ownBoxesToMerge)) {
      return;
    }
    _ownItemsToMerge = pending.items;
    _ownBoxesToMerge = pending.boxes;
    notifyListeners();
  }

  Future<PantryMergeOutcome> mergeOwnPantry() async {
    final userId = _currentUserId();
    final service = _mergeService;
    if (userId == null || service == null) return PantryMergeOutcome.failed;
    try {
      final result = await service.merge(userId);
      if (result.disabled) return PantryMergeOutcome.disabled;
      // Rows the server skipped stay where they are, and the person is not
      // offered them again.
      _ownItemsToMerge = 0;
      _ownBoxesToMerge = 0;
      if (!isDisposed) notifyListeners();
      await loadPantry();
      return PantryMergeOutcome.merged;
    } on HouseholdPantryTooLargeException {
      return PantryMergeOutcome.tooLarge;
    } on HouseholdMealBoxesTooLargeException {
      // The pantry went in before the boxes were refused.
      await loadPantry();
      return PantryMergeOutcome.boxesTooLarge;
    } catch (e) {
      AppLogger.warning('Could not merge the own pantry: $e');
      return PantryMergeOutcome.failed;
    }
  }

  /// The row that was added, or null when it could not be ([hasError]).
  Future<PantryItem?> addItemFromIngredient(
    IngredientData ingredient, {
    double? quantity = 1,
    String? unit,
    PantryLocation? location,
    DateTime? expiryDate,
    String? note,
    bool isStaple = false,
  }) async {
    final userId = _currentUserId();
    if (userId == null) return null;

    PantryItem? row;
    await executeAsyncVoid(
      () async {
        final added = await _pantryService.addFromIngredient(
          userId,
          ingredient,
          quantity: quantity,
          unit: unit,
          location: location,
          expiryDate: expiryDate,
          note: note,
          isStaple: isStaple,
        );
        _items = [..._items, added];
        row = added;
      },
      errorPrefix: AppLocale.current.pantryAddFailed,
    );
    return row;
  }

  Future<PantryItem?> addItemFromText(
    String rawText, {
    double? quantity = 1,
    String? unit,
    PantryLocation? location,
    DateTime? expiryDate,
    String? note,
    bool isStaple = false,
  }) async {
    final userId = _currentUserId();
    if (userId == null) return null;

    PantryItem? row;
    await executeAsyncVoid(
      () async {
        final added = await _pantryService.addFromText(
          userId,
          rawText,
          quantity: quantity,
          unit: unit,
          location: location,
          expiryDate: expiryDate,
          note: note,
          isStaple: isStaple,
        );
        _items = [..._items, added];
        row = added;
      },
      errorPrefix: AppLocale.current.pantryAddFailed,
    );
    return row;
  }

  /// The name meant when [typed] is a clear slip ("mjökl" is "Mjölk"), or
  /// null. A name already in the pantry or on a list is left as it is.
  String? correctedName(String typed) {
    final lists = ServiceLocator.tryGet<UnifiedShoppingService>()?.lists;
    return NameSlip(
      known:
          ServiceLocator.tryGet<IngredientRegistryService>()?.allIngredients ??
          const {},
      own: [
        for (final item in _items) item.ingredientName,
        for (final list in lists ?? const <UnifiedShoppingList>[])
          for (final item in list.items) item.name,
      ],
    ).correctItem(typed);
  }

  /// "Ångra" after an add. False when the row could not be removed.
  Future<bool> undoAdd(PantryItem item) async {
    await removeItem(item.id);
    return !hasError;
  }

  /// "Ångra" after a corrected name: a new row with what was [typed] takes
  /// the place of [corrected], since that row is linked to the ingredient the
  /// app guessed. [corrected] stays when the new one could not be saved.
  Future<bool> putBackName(PantryItem corrected, String typed) async {
    final row = await addItemFromText(
      typed,
      quantity: corrected.quantity,
      unit: corrected.unit,
      location: corrected.location,
      expiryDate: corrected.expiryDate,
      note: corrected.note,
      isStaple: corrected.isStaple,
    );
    return row != null && await undoAdd(corrected);
  }

  Future<void> removeItem(String itemId) async {
    final userId = _currentUserId();
    if (userId == null) return;

    await executeAsyncVoid(
      () async {
        await _pantryService.removeItem(userId, itemId);
        _items = _items.where((i) => i.id != itemId).toList();
      },
      errorPrefix: AppLocale.current.pantryRemoveItemFailed,
    );
  }

  /// BUT-954: undo for the snackbar-undo delete flow — re-persists [item]
  /// and puts it back in the list. Pantry
  /// rows are the reversible-destructive class: swipe deletes immediately,
  /// the snackbar's "Ångra" calls this.
  Future<void> restoreItem(PantryItem item) async {
    final userId = _currentUserId();
    if (userId == null) return;

    await executeAsyncVoid(
      () async {
        final restored = await _pantryService.restoreItem(userId, item);
        _items = [..._items, restored];
      },
      errorPrefix: AppLocale.current.pantryRestoreItemFailed,
    );
  }

  /// BUT-948: bulk delete for multi-select. Removes every id in one pass.
  /// Class-1 reversible (like single swipe) — the view shows one snackbar whose
  /// "Ångra" calls [restoreItems] with the captured items.
  ///
  /// Returns the ids actually deleted. A refused delete stops the pass; the
  /// rows deleted before it are gone and still need their Ångra.
  Future<Set<String>> bulkRemoveItems(Iterable<String> itemIds) async {
    final userId = _currentUserId();
    if (userId == null) return const {};
    final ids = itemIds.toSet();
    if (ids.isEmpty) return const {};

    final removed = <String>{};
    await executeAsyncVoid(
      () async {
        try {
          for (final id in ids) {
            await _pantryService.removeItem(userId, id);
            removed.add(id);
          }
        } finally {
          // Immutable replacement (consistent with every other write here) so
          // a caller holding a pre-delete snapshot of `items` is never mutated.
          _items = _items.where((i) => !removed.contains(i.id)).toList();
        }
      },
      errorPrefix: AppLocale.current.pantryRemoveItemsFailed,
    );
    return removed;
  }

  /// BUT-948: bulk undo counterpart to [bulkRemoveItems] — re-persists each
  /// removed item.
  Future<void> restoreItems(List<PantryItem> items) async {
    final userId = _currentUserId();
    if (userId == null || items.isEmpty) return;

    await executeAsyncVoid(
      () async {
        final restored = <PantryItem>[];
        for (final item in items) {
          restored.add(await _pantryService.restoreItem(userId, item));
        }
        _items = [..._items, ...restored];
      },
      errorPrefix: AppLocale.current.pantryRestoreItemsFailed,
    );
  }

  Future<void> updateItem(PantryItem item) async {
    final userId = _currentUserId();
    if (userId == null) return;

    await executeAsyncVoid(
      () async {
        final idx = _items.indexWhere((i) => i.id == item.id);
        final previous = idx >= 0 ? _items[idx] : null;
        // Only what the user changed is written.
        final kept = await _pantryService.updateItem(
          userId,
          item,
          previous: previous,
        );
        if (idx >= 0) {
          // A missing amount never replaces a known one,
          // so the row keeps showing it, as the stored item does.
          final keepsQuantity = item.quantity == null && previous != null;
          _items = [..._items]
            ..[idx] = item.copyWith(
              quantity: keepsQuantity ? previous.quantity : null,
              updatedAt: clock.now(),
              updatedBy: userId,
              previous: kept,
            );
        }
      },
      errorPrefix: AppLocale.current.pantryItemUpdateFailed,
    );
  }

  /// Återställ in the edit sheet (BUT-2140): swaps [item] with its previous
  /// version. Returns the item as it now is, which the snackbar's Ångra
  /// passes back here to swap again; null when the restore failed.
  ///
  /// Throws [PantryRowChangedByOtherException] when another household member
  /// changed the row last: that is no failure to retry, and it sets no error.
  Future<PantryItem?> restorePrevious(PantryItem item) async {
    final userId = _currentUserId();
    if (userId == null) return null;

    PantryItem? restored;
    var changedByOther = false;
    await executeAsyncVoid(
      () async {
        try {
          final now = await _pantryService.restorePrevious(userId, item);
          final idx = _items.indexWhere((i) => i.id == item.id);
          if (idx >= 0) _items = [..._items]..[idx] = now;
          restored = now;
        } on PantryRowChangedByOtherException {
          changedByOther = true;
        }
      },
      errorPrefix: AppLocale.current.pantryRestorePreviousFailed,
    );
    if (changedByOther) throw const PantryRowChangedByOtherException();
    return restored;
  }

  /// Changes a known amount by [delta], sent as a relative change
  /// An item without an amount is left as it is.
  Future<void> adjustQuantity(PantryItem item, double delta) async {
    final userId = _currentUserId();
    if (userId == null) return;

    await executeAsyncVoid(
      () async {
        final written = await _pantryService.adjustQuantity(
          userId,
          item,
          delta,
        );
        if (!written) return;
        final idx = _items.indexWhere((i) => i.id == item.id);
        if (idx >= 0) {
          final current = _items[idx];
          _items = [..._items]
            ..[idx] = current.copyWith(
              quantity: (current.quantity ?? 0) + delta,
              updatedAt: clock.now(),
              updatedBy: userId,
            );
        }
      },
      errorPrefix: AppLocale.current.pantryItemUpdateFailed,
    );
  }

  /// Debounced ingredient autocomplete. Empty query clears results
  /// synchronously; repeated queries (e.g. backspace-retype) are
  /// short-circuited so the repository isn't hit for the same input twice.
  void searchIngredient(String query) {
    final trimmed = query.trim();
    if (trimmed == _lastSearchQuery) return;
    _lastSearchQuery = trimmed;

    if (trimmed.isEmpty) {
      cancelDebounce('search');
      _searchResults = [];
      if (!isDisposed) notifyListeners();
      return;
    }
    debounce('search', const Duration(milliseconds: 300), () async {
      final results = await _ingredientRepository.suggestIngredients(
        trimmed,
        limit: 10,
      );
      if (isDisposed) return;
      _searchResults = results;
      notifyListeners();
    });
  }
}
