/// Unified shopping ViewModel for comprehensive shopping list management.
/// Coordinates personal and collaborative shopping lists, item management,
/// analytics, and export functionality. Delegates specialized operations
/// to focused manager classes while maintaining clean MVVM architecture.
/// **Architecture:**
/// - Main ViewModel: Service coordination, list management, error handling
/// - ShoppingAnalyticsManager: Insights, statistics, export functionality
/// - ShoppingItemOperationsManager: Search, grouping
/// **Usage:**
/// ```dart
/// final viewModel = UnifiedShoppingViewModel();
/// await viewModel.initialize();
/// ```
/// See tests for comprehensive examples.

// lib/viewmodels/unified_shopping_viewmodel.dart

import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/services/shopping/store_order_learner.dart';
import 'package:butlery/models/shopping_store.dart';
import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_lifecycle_operations.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/collaborative_shopping/updated_by_notice.dart';
import 'package:butlery/viewmodels/collaborative_shopping/shopping_item_operations_manager.dart'
    as claims;
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/shopping/shopping_analytics_manager.dart';
import 'package:butlery/viewmodels/shopping/shopping_item_operations_manager.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/pantry/food_keeping.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';

/// A check-off that put something in the pantry (H-39).
typedef PantryAdded = ({
  String itemId,
  String listId,
  bool household,
  PantryCheckoffReceipt receipt,
});

/// What Ångra on "Lagt i skafferiet" came to (H-39).
enum PantryUndoOutcome { done, changedByOther, failed }

/// "Har hemma" on a list row (BUT-2491): the row that left [listId], and what
/// the answer did to the pantry. [receipt] says which pantry that was.
typedef MarkedAtHome = ({
  UnifiedShoppingItem item,
  String listId,
  PantryCheckoffReceipt receipt,
});

/// Unified shopping ViewModel coordinating shopping operations through service delegation.
class UnifiedShoppingViewModel extends BaseViewModel {
  final UnifiedShoppingService _shoppingService =
      ServiceLocator.get<UnifiedShoppingService>();
  StreamSubscription? _shoppingServiceSubscription;

  /// Real network connectivity source (same one the rest of the app reads via
  /// SmartImportViewModel). Optional so widget call sites can construct the VM
  /// without it; default-resolved from the ServiceLocator otherwise. When no
  /// monitor is available we treat the app as online (matches SmartImport's
  /// `?? true` fallback) so the offline banner stays hidden by default.
  final ConnectivityMonitoringService? _connectivity;
  late final ShoppingAnalyticsManager _analyticsManager;
  late final ShoppingItemOperationsManager _itemOpsManager;

  /// All shopping lists (personal + collaborative)
  List<UnifiedShoppingList> get lists => _shoppingService.lists;

  /// Personal shopping lists only
  List<UnifiedShoppingList> get personalLists => _shoppingService.personalLists;

  /// Collaborative shopping lists only
  List<UnifiedShoppingList> get collaborativeLists =>
      _shoppingService.collaborativeLists;

  /// Currently active shopping list
  UnifiedShoppingList? get activeList => _shoppingService.activeList;

  /// The list with [listId], open or not; null when it is gone.
  UnifiedShoppingList? listById(String? listId) =>
      lists.where((l) => l.id == listId).firstOrNull;

  /// Items in active shopping list
  List<UnifiedShoppingItem> get items => activeList?.items ?? [];

  /// Loading operation state
  @override
  bool get isLoading => _shoppingService.isLoading;

  /// Synchronization state
  bool get isSyncing => _shoppingService.isSyncing;

  /// Initialization state
  bool get isInitialized => _shoppingService.isInitialized;

  /// Current error message
  @override
  String? get error => _shoppingService.error;

  /// Error state indicator
  @override
  bool get hasError => _shoppingService.hasError;

  /// Real network connectivity status. Reflects the live internet-connection
  /// signal so the offline banner appears when the device actually goes
  /// offline (previously this was `!hasError && isInitialized`, which had no
  /// relationship to connectivity and stayed permanently true — BUT-610).
  bool get isOnline => _connectivity?.isConnectedToInternet ?? true;

  /// Shopping list availability indicator
  bool get hasLists => _shoppingService.hasLists;

  /// Shopping items availability
  bool get hasItems => items.isNotEmpty;

  /// Total item count in active list
  int get totalItems => (activeList?.totalItems).orZero();

  /// Purchased item count
  int get boughtItems => (activeList?.boughtItems).orZero();

  /// Remaining item count
  int get unboughtItems => (activeList?.unboughtItems).orZero();

  /// Shopping completion percentage
  double get completionPercentage =>
      (activeList?.completionPercentage).orZero();

  /// Active list summary
  String get listSummary =>
      activeList?.summary ?? AppLocale.current.errorNotFound;

  /// Complete shopping indicator
  bool get allItemsBought => (activeList?.allItemsBought).orFalse();

  /// Current user identifier
  String? get currentUserId =>
      ServiceLocator.get<PermissionService>().currentUserId;

  /// Current user display name
  String? get currentUserDisplayName => _shoppingService.currentUserDisplayName;

  /// Initializes unified shopping ViewModel with service integration and manager setup
  late final AnalyticsService? _analytics =
      ServiceLocator.tryGet<AnalyticsService>();

  /// BUT-1306: policy seam from checkoff → pantry. Resolved lazily so the
  /// low-level `toggleItemBought` module stays free of service/userId deps —
  /// the VM (which already knows the userId and pre-toggle state) owns the wiring.
  late final ShoppingCheckoffPantryService? _checkoffPantryService =
      ServiceLocator.tryGet<ShoppingCheckoffPantryService>();

  late final UserService? _userService = ServiceLocator.tryGet<UserService>();

  UnifiedShoppingViewModel({
    ConnectivityMonitoringService? connectivity,
    StoreOrderLearner? orderLearner,
  }) : _connectivity =
           connectivity ??
           ServiceLocator.tryGet<ConnectivityMonitoringService>(),
       _orderLearner =
           orderLearner ??
           StoreOrderLearner(ServiceLocator.tryGet<SharedPreferences>()) {
    _noticeBaseline = activeList;
    _analyticsManager = ShoppingAnalyticsManager(_shoppingService);
    _itemOpsManager = ShoppingItemOperationsManager();
    _shoppingServiceSubscription = _shoppingService.stateStream.listen(
      (_) => _onServiceUpdate(),
    );
    // Rebuild the view (and thus the offline banner) whenever connectivity flips.
    _connectivity?.addListener(_onConnectivityChanged);
  }

  /// Handles state updates from shopping service
  void _onServiceUpdate() {
    _trackUpdatedByNotice();
    notifyListeners();
  }

  /// BUT-2402: the previous snapshot of the open list, so a change by another
  /// member of a shared list is told in the shopping tab too.
  UnifiedShoppingList? _noticeBaseline;
  String? _updatedByNotice;

  String? get updatedByNotice => _updatedByNotice;

  void dismissUpdatedByNotice() {
    if (_updatedByNotice == null) return;
    _updatedByNotice = null;
    notifyListeners();
  }

  void _trackUpdatedByNotice() {
    final updated = activeList;
    final previous = _noticeBaseline;
    _noticeBaseline = updated;
    if (updated == null || !updated.isCollaborative) {
      _updatedByNotice = null;
      return;
    }
    // Switching list is not "someone changed it": a notice belongs to one list.
    if (previous == null || previous.id != updated.id) {
      _updatedByNotice = null;
      return;
    }
    final notice = updatedByNoticeFor(
      previous: previous,
      updated: updated,
      currentUserId: currentUserId,
    );
    if (notice != null) _updatedByNotice = notice;
  }

  /// Rebuilds the view when the live connectivity signal changes so the offline
  /// banner appears/disappears as the device goes offline/online.
  void _onConnectivityChanged() {
    notifyListeners();
  }

  /// Initializes unified shopping system
  Future<void> initialize() async {
    await executeAsync(() async {
      await _shoppingService.initialize();
    });
  }

  /// Creates personal shopping list with validation
  Future<bool> createPersonalList(String name) async {
    if (ValidationUtils.isNullOrWhitespace(name)) return false;

    final listId = await _shoppingService.createPersonalList(name.trim());
    if (listId != null) {
      _analytics?.shopping.logShoppingListCreated(
        listId: listId,
        listType: 'personal',
        initialItemCount: 0,
        // BUT-1681: tags a hand-made list so a menu-generated one
        // (source: 'menu_generated') is distinguishable in the funnel.
        source: 'manual',
      );
    }
    return listId != null;
  }

  /// Creates the list with only the caller seated, then invites [memberIds].
  Future<CreatedSharedList> createCollaborativeList({
    required String name,
    String? description,
    required List<String> memberIds,
    List<UnifiedShoppingItem>? items,
    List<String>? categoryIds,
    bool allowGuestEditing = true,
    bool autoRemoveCompleted = false,
  }) async {
    if (ValidationUtils.isNullOrWhitespace(name)) {
      return (listId: null, notInvited: const <String>[]);
    }
    final created = await _shoppingService.collaborative.createListAndInvite(
      name: name.trim(),
      description: description,
      memberIds: memberIds,
      items: items,
      categoryIds: categoryIds,
      allowGuestEditing: allowGuestEditing,
      autoRemoveCompleted: autoRemoveCompleted,
    );
    final listId = created.listId;
    if (listId != null) {
      _analytics?.shopping.logShoppingListCreated(
        listId: listId,
        listType: 'collaborative',
        initialItemCount: items?.length ?? 0,
        source: 'manual',
      );
    }
    return created;
  }

  /// Renames active shopping list
  Future<bool> renameActiveList(String newName) async {
    if (activeList == null || ValidationUtils.isNullOrWhitespace(newName)) {
      return false;
    }
    return await _shoppingService.renameList(activeList!.id, newName.trim());
  }

  /// Deletes active shopping list
  Future<bool> deleteActiveList() async {
    if (activeList == null) return false;
    return await _shoppingService.deleteList(activeList!.id);
  }

  /// Sets active shopping list
  Future<bool> setActiveList(String listId) async {
    return await _shoppingService.setActiveList(listId);
  }

  /// Loads all shopping lists
  Future<void> loadLists() async {
    await _shoppingService.loadLists();
  }

  /// Creates shopping list (delegates to createPersonalList)
  Future<bool> createList(String name) async {
    return await createPersonalList(name);
  }

  /// Renames specific shopping list
  Future<bool> renameList(String listId, String newName) async {
    return await _shoppingService.renameList(listId, newName);
  }

  /// Deletes specific shopping list
  Future<bool> deleteList(String listId) async {
    return await _shoppingService.deleteList(listId);
  }

  /// Exports shopping list (delegates to exportListAsText)
  String exportList() {
    return exportListAsText();
  }

  /// Adds bulk items to a specific shopping list using batch operations.
  ///
  /// BUT-1681: [source] is REQUIRED, deliberately. `addItemsBatchTo` defaults to
  /// `manual`, and this method's only live caller is the weekly-menu
  /// "add to an existing list" button — so a defaulted call here would tag
  /// 100% of menu adds as manual and make the funnel confidently wrong rather
  /// than merely silent. A caller that has to name the source cannot forget.
  Future<bool> addItemsToList(
    String listId,
    List<UnifiedShoppingItem> items, {
    required String source,
  }) async {
    await setActiveList(listId);
    return await _shoppingService.addItemsBatchTo(
      listId,
      items,
      source: source,
    );
  }

  // The row actions below take the list they act on. A caller that waits
  // between the tap and the action (a sheet, a dialog, Ångra) passes the list
  // the user was looking at: the open list may have changed meanwhile, by the
  // user or by itself (the household list opening, a shared list removed).
  // Without a `listId` they act on the list that is open right now.

  /// Add item (original API)
  ///
  /// BUT-1670: [source] tags where the add came from in analytics. It defaults
  /// to `manual` because that is what a bare call from an input field is.
  ///
  /// Menu-generated lists do NOT flow through here, and they are no longer
  /// silent: BUT-1681 settled the per-line vs per-list question in favour of a
  /// single list-level event, emitted by `MenuShoppingListGenerator` when it
  /// creates the list. Do not add a second event here for that path — it would
  /// double-count.
  Future<bool> addItem({
    required String name,
    required double amount,
    String unit = '',
    String category = ShoppingCategory.other,
    String? note,
    double? estimatedPrice,
    int priority = 3,
    String source = 'manual',
  }) async {
    final id = await addItemWithId(
      name: name,
      amount: amount,
      unit: unit,
      category: category,
      note: note,
      estimatedPrice: estimatedPrice,
      priority: priority,
      source: source,
    );
    return id != null;
  }

  /// [addItem] that returns the new row's id, or null when nothing was
  /// added.
  ///
  /// Add is class 1 with a 7 s "Ångra". The undo
  /// removes the row by this id, never by its name or position, so it takes
  /// away exactly what was added, on a personal list and a shared one.
  Future<String?> addItemWithId({
    required String name,
    required double amount,
    String unit = '',
    String category = ShoppingCategory.other,
    String? note,
    double? estimatedPrice,
    int priority = 3,
    String source = 'manual',
    String? listId,
  }) async {
    if (ValidationUtils.isNullOrWhitespace(name)) {
      return null;
    }

    final target = listId ?? activeList?.id;
    AppLogger.info(
      'Starting addItem for "${name.trim()}" to list: $target',
    );

    if (target == null || !canEditList(target)) {
      AppLogger.error('PERMISSION DENIED - User cannot edit list $target');
      return null;
    }

    try {
      final id = await _shoppingService.addItemTo(
        target,
        name: name.trim(),
        amount: amount,
        unit: unit,
        category: category,
        note: note,
        estimatedPrice: estimatedPrice,
        priority: priority,
      );

      if (id != null) {
        AppLogger.success('Successfully added item "${name.trim()}" to list');
        _analytics?.shopping.logShoppingListItemAdded(
          listId: target,
          source: source,
        );
      } else {
        AppLogger.error('Failed to add item "${name.trim()}" to list');
      }

      return id;
    } catch (e) {
      AppLogger.error('Exception while adding item: $e');
      return null;
    }
  }

  /// Add item (ShoppingListSelector API)
  Future<bool> addItemToActiveList({
    required String name,
    required double amount,
    String unit = '',
    String category = ShoppingCategory.other,
    String? note,
    double? estimatedPrice,
    int priority = 3,
  }) async {
    return await addItem(
      name: name,
      amount: amount,
      unit: unit,
      category: category,
      note: note,
      estimatedPrice: estimatedPrice,
      priority: priority,
    );
  }

  Future<bool> toggleItemBought(String itemId, {String? listId}) async {
    final list = listId == null ? activeList : listById(listId);
    if (list == null || !canEditList(list.id)) {
      AppLogger.warning('PERMISSION DENIED: User cannot edit the list');
      // BUT-1696's headline case, and the one the ticket is named for: a
      // view-only member taps a checkbox on a shared list. The tap never
      // reaches the service, so without reporting here the view falls back to
      // the cause-free "Kunde inte uppdatera X" — a checkbox that un-ticks
      // itself and says nothing about why.
      //
      // The refusal has more than one reason, so the sentence has to follow
      // the actual one: a missing list is not a permission problem, and saying
      // it is would be the same kind of invented cause the ticket exists to
      // remove.
      _shoppingService.reportMutationFailure(
        list == null
            ? AppLocale.current.shoppingListNotFound
            : list.isCollaborative
            ? AppLocale.current.shoppingNoEditPermissionShared
            : AppLocale.current.shoppingNoEditPermission,
      );
      return false;
    }

    // Capture the pre-toggle bought-state HERE (the layer that has it) so the
    // pantry policy seam can be fed a faithful wasBought without the low-level
    // module having to grow service/userId dependencies (BUT-1306).
    final tickedItem = list.items.where((i) => i.id == itemId).firstOrNull;
    final wasBought = tickedItem?.bought;

    final result = await _shoppingService.toggleItemBoughtIn(list.id, itemId);
    // Read again by id: another list may be open by now, and the pantry still
    // has to be filled for this tick.
    final after = listById(list.id);
    if (result && after != null) {
      // BUT-1670: this is a TOGGLE — it fires on unchecking too. Logging
      // "item checked" for an uncheck inflated the checkoff metric and made
      // the funnel unreadable, so only a genuine false→true transition counts.
      if (wasBought == false) {
        final checkedCount = after.items.where((i) => i.bought).length;
        _analytics?.shopping.logShoppingListItemChecked(
          listId: after.id,
          itemCount: checkedCount,
        );

        if (after.allItemsBought && after.items.isNotEmpty) {
          _analytics?.shopping.logShoppingListCompleted(
            listId: after.id,
            itemCount: after.items.length,
          );
        }
      }

      if (wasBought == false && tickedItem != null) {
        _learnFromTick(after.id, tickedItem.category);
      }

      // BUT-1306: live wiring of the checkoff → pantry policy seam. The service
      // itself gates on a genuine false→true checkoff AND the user's opt-in
      // preference, so an unconditional call here is correct (and a no-op when
      // un-checking or when the preference is off).
      if (wasBought != null) {
        final toggled = after.items.where((i) => i.id == itemId).firstOrNull;
        final userId = currentUserId;
        // Del 4: a household tick another member's phone made first does
        // not fill the pantry again (`householdTickCounted`).
        final counted =
            !after.isHousehold || _shoppingService.householdTickCounted(itemId);
        if (toggled != null && userId != null && counted) {
          // Fire-and-forget so the tick never waits on the pantry.
          unawaited(
            _addToPantry(
              userId,
              toggled,
              wasBought: wasBought,
              list: after,
            ),
          );
        }
      }
    }
    return result;
  }

  // Reads and writes the complete user profile via UserService, not
  // PermissionService (data-source rule).

  /// Whether a check-off puts the item in the pantry: on from the start
  /// (H-39), off once the person switched it off.
  bool get autoAddBoughtToPantry =>
      _userService?.currentUserProfile?.addsBoughtToPantry ?? false;

  /// Persist the Settings toggle. Notifies so a watching settings tile rebuilds.
  Future<void> setAutoAddToPantry(bool enabled) async {
    await _userService?.setAutoAddToPantry(enabled);
    notifyListeners();
  }

  /// A failed pantry write is logged and handed to the view through
  /// [consumePantryAddError], never left as an unhandled error. A write that
  /// put something in the pantry is handed over through [consumePantryAdded],
  /// for the snackbar with Ångra (H-39).
  Future<void> _addToPantry(
    String userId,
    UnifiedShoppingItem item, {
    required bool wasBought,
    required UnifiedShoppingList list,
  }) async {
    try {
      final receipt = await _checkoffPantryService?.onItemCheckedOff(
        userId,
        item,
        wasBought: wasBought,
      );
      if (receipt == null || isDisposed) return;
      _pantryAdded = (
        itemId: item.id,
        listId: list.id,
        household: receipt.household,
        receipt: receipt,
      );
      notifyListeners();
    } catch (e, st) {
      AppLogger.error(
        'Pantry add after check-off failed for "${item.name}"',
        e,
        null,
        st,
      );
      if (isDisposed) return;
      _pantryAddError = item.name;
      notifyListeners();
    }
  }

  /// Whether a row on [list] can be answered with "Har hemma": the person's
  /// own lists and the household's, since the answer is about their pantry.
  bool canMarkAtHome(UnifiedShoppingList list) =>
      (list.isPersonal || list.isHousehold) && canEditList(list.id);

  /// "Har hemma" (BUT-2491): the pantry is written first, then the row leaves
  /// the list. Null when either failed; the row is then still on the list,
  /// and the pantry is as it was unless putting it back failed too.
  Future<MarkedAtHome?> markAtHome(String itemId, {String? listId}) async {
    final userId = currentUserId;
    final service = _checkoffPantryService;
    final list = listId == null ? activeList : listById(listId);
    final item = list?.items.where((i) => i.id == itemId).firstOrNull;
    if (userId == null || service == null || list == null || item == null) {
      return null;
    }
    if (item.bought || !canMarkAtHome(list)) return null;
    try {
      final receipt = await service.haveAtHome(userId, item, rows: list.items);
      if (!await _shoppingService.removeItemsFrom(list.id, [item.id])) {
        await service.takeBack(userId, receipt);
        return null;
      }
      final before = [for (final row in receipt.rows) ?row.before];
      unawaited(
        _analytics?.shopping.logPantryHaveAtHomeTapped(
          inPantry: before.isNotEmpty,
          age: before.isEmpty ? null : FoodKeeping.ageBucket(before),
        ),
      );
      return (item: item, listId: list.id, receipt: receipt);
    } catch (e, st) {
      AppLogger.error('Marking a list row as at home failed', e, null, st);
      return null;
    }
  }

  /// Ångra for [markAtHome]. The row comes back on the list also when the
  /// pantry could not be put back: buying one too many is the safe side.
  Future<PantryUndoOutcome> undoMarkAtHome(MarkedAtHome marked) async {
    final restored = await restoreItems(marked.listId, [marked.item]);
    final userId = currentUserId;
    final service = _checkoffPantryService;
    if (userId == null || service == null) return PantryUndoOutcome.failed;
    try {
      await service.takeBack(userId, marked.receipt);
    } on PantryRowChangedByOtherException {
      return restored
          ? PantryUndoOutcome.changedByOther
          : PantryUndoOutcome.failed;
    } catch (e, st) {
      AppLogger.error('Pantry undo after "Har hemma" failed', e, null, st);
      return PantryUndoOutcome.failed;
    }
    return restored ? PantryUndoOutcome.done : PantryUndoOutcome.failed;
  }

  Future<bool> removeItem(String itemId, {String? listId}) =>
      bulkRemoveItems([itemId], listId: listId);

  /// BUT-2140: puts a row removed in the last 30 days back on [listId].
  Future<bool> restoreRemovedRow(
    String listId,
    ShoppingRowSnapshot entry,
  ) async {
    if (!canEditList(listId)) return false;
    return _shoppingService.restoreRemovedRow(listId, entry);
  }

  /// BUT-2140: swaps a row on [listId] back to its earlier version. Swapping
  /// twice is the undo.
  Future<bool> restoreChangedRow(String listId, String itemId) async {
    if (!canEditList(listId)) return false;
    return _shoppingService.restoreChangedRow(listId, itemId);
  }

  /// BUT-948: removes every row in [itemIds] in one write; all of them go or
  /// none does. Class-1 reversible: [restoreItems] undoes.
  Future<bool> bulkRemoveItems(
    Iterable<String> itemIds, {
    String? listId,
  }) async {
    final target = listId ?? activeList?.id;
    if (target == null || !canEditList(target)) {
      AppLogger.warning('PERMISSION DENIED: User cannot edit the list');
      return false;
    }
    return _shoppingService.removeItemsFrom(target, itemIds.toList());
  }

  /// Ångra for [removeItem] and [bulkRemoveItems]: [items] come back on
  /// [listId], the list they were removed from, as they were.
  Future<bool> restoreItems(
    String listId,
    List<UnifiedShoppingItem> items,
  ) => _shoppingService.restoreItemsTo(listId, items);

  /// Update an existing item
  Future<bool> updateItem({
    required String itemId,
    String? name,
    double? quantity,
    String? unit,
    String? category,
    String? notes,
    double? estimatedPrice,
    int? priority,
    String? listId,
  }) async {
    final target = listId ?? activeList?.id;
    if (target == null || !canEditList(target)) {
      AppLogger.warning('PERMISSION DENIED: User cannot edit the list');
      return false;
    }

    return await _shoppingService.updateItemIn(
      target,
      itemId: itemId,
      name: name,
      quantity: quantity,
      unit: unit,
      category: category,
      notes: notes,
      estimatedPrice: estimatedPrice,
      priority: priority,
    );
  }

  /// Remove item (alias for compatibility)
  Future<bool> removeItemFromActiveList(String itemId) async {
    return await removeItem(itemId);
  }

  Future<bool> clearBoughtItems({String? listId}) async {
    _orderLearner.endVisit();
    final target = listId ?? activeList?.id;
    if (target == null) return _failNoList();
    return await _shoppingService.clearBoughtItemsIn(target);
  }

  Future<bool> uncheckAllItems({String? listId}) async {
    _orderLearner.endVisit();
    final target = listId ?? activeList?.id;
    if (target == null) return _failNoList();
    return await _shoppingService.uncheckAllItemsIn(target);
  }

  bool _failNoList() {
    _shoppingService.reportMutationFailure(
      AppLocale.current.shoppingListNotFound,
    );
    return false;
  }

  final StoreOrderLearner _orderLearner;

  /// Only a tick made here counts, and only with a store picked: a tick by
  /// someone else on a shared list never passes through this method.
  void _learnFromTick(String listId, String category) {
    final userId = currentUserId;
    final store = storeFor(listId);
    if (userId == null || store == null) return;
    unawaited(
      _orderLearner
          .recordTick(
            userId: userId,
            storeId: store.id,
            listId: listId,
            category: category,
          )
          .then((_) {
            if (!isDisposed) notifyListeners();
          }),
    );
  }

  /// The one habit the picked store's order does not follow yet, or null.
  StoreOrderSuggestion? get orderSuggestion {
    final userId = currentUserId;
    final store = activeStore;
    if (userId == null || store == null) return null;
    _orderLearner.load(userId);
    return _orderLearner.suggestionFor(store.id, categoryOrder);
  }

  /// Moves the suggested category to just before the other one in the store's
  /// order, then forgets the pair. False when the order could not be saved;
  /// the suggestion then stays.
  Future<bool> acceptOrderSuggestion() async {
    final suggestion = orderSuggestion;
    final store = activeStore;
    final userId = currentUserId;
    if (suggestion == null || store == null || userId == null) return true;
    final order = [...categoryOrder]..remove(suggestion.first);
    order.insert(order.indexOf(suggestion.second), suggestion.first);
    if (!await saveCategoryOrder(order)) return false;
    await _orderLearner.forgetPair(userId, store.id, suggestion);
    notifyListeners();
    return true;
  }

  /// "No": the pair needs fresh evidence before it is asked again.
  Future<void> dismissOrderSuggestion() async {
    final suggestion = orderSuggestion;
    final store = activeStore;
    final userId = currentUserId;
    if (suggestion == null || store == null || userId == null) return;
    await _orderLearner.forgetPair(userId, store.id, suggestion);
    notifyListeners();
  }

  // ── Category management ──

  /// Effective category order for the active list
  List<String> get categoryOrder => categoryOrderFor(activeList?.id);

  /// Effective category order for [listId]
  List<String> categoryOrderFor(String? listId) =>
      _shoppingService.categoryPreferences.getEffectiveCategoryOrder(listId);

  /// The category the user once moved [itemName] to, or null.
  String? savedCategoryFor(String itemName) =>
      _shoppingService.categoryPreferences.getUserCategoryOverride(itemName);

  /// Move an item to a different category (updates item + saves user override)
  Future<bool> moveItemToCategory(
    String itemId,
    String newCategory, {
    String? listId,
  }) async {
    final target = listId ?? activeList?.id;
    if (target == null || !canEditList(target)) return false;

    final result = await _shoppingService.updateItemIn(
      target,
      itemId: itemId,
      category: newCategory,
    );
    if (result) {
      final item = listById(
        target,
      )?.items.where((i) => i.id == itemId).firstOrNull;
      if (item != null) {
        _shoppingService.categoryPreferences.setItemCategory(
          item.name,
          newCategory,
        );
      }
    }
    return result;
  }

  List<ShoppingStore> get shoppingStores =>
      _shoppingService.categoryPreferences.stores;

  /// The store picked for the active list, or null.
  ShoppingStore? get activeStore => storeFor(activeList?.id);

  /// The store picked for [listId], or null.
  ShoppingStore? storeFor(String? listId) =>
      _shoppingService.categoryPreferences.activeStoreFor(listId);

  /// False when the choice could not be saved.
  Future<bool> selectStore(String? storeId, {String? listId}) async {
    final target = listId ?? activeList?.id;
    if (target == null) return false;
    final saved = await _shoppingService.categoryPreferences.setActiveStore(
      target,
      storeId,
    );
    notifyListeners();
    return saved;
  }

  /// Adds a store and picks it for [listId], or the active list; false when
  /// refused or not saved.
  Future<bool> addStoreAndSelect(String name, {String? listId}) async {
    final target = listId ?? activeList?.id;
    final prefs = _shoppingService.categoryPreferences;
    final store = await prefs.addStore(name, listId: target);
    notifyListeners();
    return store != null;
  }

  /// False when it could not be saved; the store is then still there.
  Future<bool> deleteStore(String storeId) async {
    final deleted = await _shoppingService.categoryPreferences.deleteStore(
      storeId,
    );
    final userId = currentUserId;
    if (deleted && userId != null) {
      await _orderLearner.forgetStore(userId, storeId);
    }
    notifyListeners();
    return deleted;
  }

  /// Save category order for the list's store, or for the list with none;
  /// false when it could not be saved
  Future<bool> saveCategoryOrder(List<String> order, {String? listId}) async {
    final target = listId ?? activeList?.id;
    if (target == null) return false;
    final prefs = _shoppingService.categoryPreferences;
    final store = storeFor(target);
    final saved = store != null
        ? await prefs.saveStoreCategoryOrder(store.id, order)
        : await prefs.saveListCategoryOrder(target, order);
    notifyListeners();
    return saved;
  }

  /// Save user's default category order
  Future<void> saveDefaultCategoryOrder(List<String> order) async {
    await _shoppingService.categoryPreferences.saveDefaultCategoryOrder(order);
    notifyListeners();
  }

  /// Clear the list's store's order, or with no store the list's own order;
  /// false when it could not be saved
  Future<bool> resetListCategoryOrder({String? listId}) async {
    final target = listId ?? activeList?.id;
    if (target == null) return false;
    final prefs = _shoppingService.categoryPreferences;
    final store = storeFor(target);
    final saved = store != null
        ? await prefs.saveStoreCategoryOrder(store.id, const [])
        : await prefs.resetListCategoryOrder(target);
    notifyListeners();
    return saved;
  }

  /// Load list-specific category order (call when switching lists)
  Future<void> loadCategoryOrderForActiveList() async {
    if (activeList == null) return;
    await _shoppingService.categoryPreferences.loadListCategoryOrder(
      activeList!.id,
    );
    notifyListeners();
  }

  /// Group items by category for UI rendering
  Map<String, List<UnifiedShoppingItem>> get itemsByCategory =>
      _itemOpsManager.groupItemsByCategory(items);

  /// Get list of all used categories
  List<String> get usedCategories => _itemOpsManager.getUsedCategories(items);

  /// Search items by name or category
  List<UnifiedShoppingItem> searchItems(String query) =>
      _itemOpsManager.searchItems(items, query);

  /// Check if the user can edit the active list
  bool get canEditActiveList => canEditList(activeList?.id);

  /// Check if the user can edit [listId]
  bool canEditList(String? listId) {
    if (listId == null || currentUserId == null) {
      AppLogger.warning(
        'canEditList - list: $listId, currentUserId: ${currentUserId.maskedUserId}',
      );
      return false;
    }

    final canEdit = ServiceLocator.get<PermissionService>().canEditShoppingList(
      listId,
    );

    AppLogger.info(
      'Permission check - List: $listId, User: ${currentUserId.maskedUserId}, CanEdit: $canEdit',
    );

    return canEdit;
  }

  /// "Tar jag" on the Inköp tab, by the same rules as the shared list's own
  /// view.
  Future<claims.ClaimResult> claimItem(
    String itemId, {
    required String listId,
  }) =>
      claims.ShoppingItemOperationsManager(_shoppingService, listId).claimItem(
        itemId,
        listById(listId),
        canEditList(listId),
        () async {},
        (_, _) {},
      );

  Future<claims.ClaimResult> unclaimItem(
    String itemId, {
    required String listId,
  }) => claims.ShoppingItemOperationsManager(_shoppingService, listId)
      .unclaimItem(
        itemId,
        listById(listId),
        canEditList(listId),
        () async {},
        (_, _) {},
      );

  /// Check if the user can manage the active list
  bool get canManageActiveList {
    if (activeList == null || currentUserId == null) return false;

    return ServiceLocator.get<PermissionService>().canManageShoppingList(
      activeList!.id,
    );
  }

  /// Get members of the active list
  List<String> get activeListMembers {
    if (activeList == null || !activeList!.isCollaborative) return [];
    return activeList!.memberPermissions.keys.toList();
  }

  @override
  void clearError() {
    // _shoppingService outlives this ViewModel — clearing its error after
    // disposal would wipe an error another live listener is still showing.
    if (isDisposed) return;

    _shoppingService.clearError();
  }

  /// Why the last mutation failed, read-once (BUT-1696).
  ///
  /// Separate from [error] on purpose: [error] is the load-scoped field that
  /// [hasError] and the shopping-list content widget turn into a full-screen
  /// error state. A failed tick or a failed bulk action must not do that, so the
  /// reason lives in its own field and is consumed here. No disposal guard is
  /// needed — reading notifies nobody.
  String? consumeMutationError() => _shoppingService.consumeMutationError();

  String? _pantryAddError;
  PantryAdded? _pantryAdded;

  /// The last check-off that put something in the pantry, read-once.
  PantryAdded? consumePantryAdded() {
    final added = _pantryAdded;
    _pantryAdded = null;
    return added;
  }

  /// Ångra on "Lagt i skafferiet" (H-39): takes back what the check-off put
  /// in the pantry, then un-ticks the row if it is still ticked on the list
  /// it was ticked on, open or not. A refused or failed take-back leaves the tick, so the list
  /// and the pantry still agree; someone else's change stands.
  Future<PantryUndoOutcome> undoPantryAdd(PantryAdded added) async {
    final userId = currentUserId;
    final service = _checkoffPantryService;
    if (userId == null || service == null) return PantryUndoOutcome.failed;
    try {
      await service.takeBack(userId, added.receipt);
    } on PantryRowChangedByOtherException {
      return PantryUndoOutcome.changedByOther;
    } catch (e, st) {
      AppLogger.error('Pantry undo after check-off failed', e, null, st);
      return PantryUndoOutcome.failed;
    }
    if (isDisposed) return PantryUndoOutcome.done;
    final row = listById(
      added.listId,
    )?.items.where((i) => i.id == added.itemId).firstOrNull;
    if (row != null && row.bought) {
      await toggleItemBought(added.itemId, listId: added.listId);
    }
    return PantryUndoOutcome.done;
  }

  /// Name of the item whose pantry write failed after a check-off, read-once.
  String? consumePantryAddError() {
    final name = _pantryAddError;
    _pantryAddError = null;
    return name;
  }

  /// Get shopping insights for UI
  Map<String, dynamic> get shoppingInsights =>
      _analyticsManager.getShoppingInsights(activeList, items, usedCategories);

  /// Export list as text for sharing
  String exportListAsText() => _analyticsManager.exportListAsText();

  /// Export list as text with categories for UI
  String exportListAsTextWithCategories() => _analyticsManager
      .exportListAsTextWithCategories(activeList, itemsByCategory);
  @override
  void dispose() {
    _shoppingServiceSubscription?.cancel();
    _connectivity?.removeListener(_onConnectivityChanged);
    super.dispose();
  }

  /// Debug info for development
  Map<String, dynamic> get debugInfo {
    return {
      'listsCount': lists.length,
      'personalListsCount': personalLists.length,
      'collaborativeListsCount': collaborativeLists.length,
      'activeListId': activeList?.id,
      'isInitialized': isInitialized,
      'isLoading': isLoading,
      'hasError': hasError,
      'error': error,
      'currentUserId': currentUserId,
      'serviceState': {
        'isOnline': isOnline,
        'isSyncing': isSyncing,
      },
    };
  }

  void printDebugInfo() {
    // Debug info printing disabled - use debugInfo getter directly if needed
  }
}
