// lib/services/shopping/menu_shopping_list_writer.dart

import 'dart:async';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart'
    show PersonalMergeRequest, PersonalMergeWrite;
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/week_list_follower.dart'
    show MenuShoppingOptionsMemory;
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/shopping/week_list_sync.dart';
import 'package:butlery/services/shopping/week_lists.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

/// The lists the merge sheet can write a week into.
class MenuShoppingListTargets {
  const MenuShoppingListTargets({
    required this.weekList,
    required this.newWeekListName,
    this.others = const [],
  });

  /// The week's generated list, or null when the merge would create it.
  final UnifiedShoppingList? weekList;

  /// The name the week's list is created with when it is missing.
  final String newWeekListName;

  /// The user's other personal lists the rows may go to instead. A list
  /// generated for another week is not among them: it follows that week, and
  /// its follow would take these rows off again.
  final List<UnifiedShoppingList> others;
}

/// What Ångra is to take back on [list], given all the person's [lists] as
/// they are now.
typedef UndoReceipt =
    MenuShoppingMergeReceipt Function(
      UnifiedShoppingList list,
      List<UnifiedShoppingList> lists,
    );

/// The write half of `MenuShoppingListGenerator`: the merge into a list and
/// its Ångra. Callers wrap each call in the service's operation guard.
class MenuShoppingListWriter {
  MenuShoppingListWriter(this._links, this._optionsMemory)
    : lists = WeekLists(_links);

  final MenuShoppingLinks _links;
  final MenuShoppingOptionsMemory _optionsMemory;
  final WeekLists lists;

  /// See [WeekLists.household] for [ownWeek].
  UnifiedShoppingList? weekList(DateTime week, {bool ownWeek = false}) =>
      lists.listOf([WeekLists.keyOf(week)], ownWeek: ownWeek);

  /// Read from the lists in memory, so opening the sheet costs no read.
  /// [alsoWeeks] are sent together with [week].
  MenuShoppingListTargets targetsFor(
    DateTime week, {
    bool ownWeek = false,
    List<DateTime> alsoWeeks = const [],
  }) {
    final household = lists.household(ownWeek: ownWeek);
    final weeks =
        lists.sentWeeks([week, ...alsoWeeks], ownWeek: ownWeek)?.weeks ??
        [WeekLists.keyOf(week)];
    return MenuShoppingListTargets(
      weekList: household == null
          ? lists.ownListOf(weeks)
          : WeekLists.householdView(household, weeks),
      newWeekListName: household?.name ?? _weekListName(weeks),
      // The week's own list is stamped, so it is never among them.
      others: List.unmodifiable(
        _links.shopping().personalLists.where(
          (l) => l.generatedForWeek == null,
        ),
      ),
    );
  }

  static String _weekListName(List<String> weeks) {
    int number(String week) =>
        IsoWeekUtils.isoWeekNumber(IsoWeekUtils.weekStartOfKey(week)!);
    final l10n = AppLocale.current;
    return weeks.length == 2
        ? l10n.menuGeneratedShoppingListNameTwoWeeks(
            number(weeks.first),
            number(weeks.last),
          )
        : l10n.menuGeneratedShoppingListName(number(weeks.first));
  }

  /// See `MenuShoppingListGenerator.apply`. Throws when nothing could be
  /// written.
  Future<MenuShoppingMergeReceipt> apply(
    MenuShoppingMergePreview merge, {
    required bool activate,
    String? targetListId,
  }) async {
    final usedUp = await _takeUsedUp(merge);
    try {
      final receipt = await _write(
        merge,
        activate: activate,
        targetListId: targetListId,
      );
      return usedUp == null ? receipt : receipt.withUsedUp(usedUp);
    } catch (_) {
      // Nothing was put on a list, so nothing has run out either.
      await _putBack(usedUp);
      rethrow;
    }
  }

  /// "Slut" (BUT-2491) is saved with the list, never before, and first: a
  /// row left in the pantry would be taken off the list again by the week's
  /// next follow.
  Future<PantryCheckoffReceipt?> _takeUsedUp(
    MenuShoppingMergePreview merge,
  ) async {
    if (merge.usedUp.isEmpty) return null;
    final userId = _links.auth().currentUserId;
    if (userId == null) throw StateError('Not signed in');
    return _links.pantry().removeUsedUp(userId, merge.usedUp);
  }

  /// Whether what [usedUp] took is in the pantry again.
  Future<bool> _putBack(PantryCheckoffReceipt? usedUp) async {
    if (usedUp == null) return true;
    final userId = _links.auth().currentUserId;
    if (userId == null) return false;
    try {
      await _links.pantry().takeBackCheckoff(userId, usedUp);
      return true;
    } catch (e, st) {
      AppLogger.error('Used up pantry rows were not put back', e, null, st);
      return false;
    }
  }

  Future<MenuShoppingMergeReceipt> _write(
    MenuShoppingMergePreview merge, {
    required bool activate,
    String? targetListId,
  }) async {
    final shoppingService = _links.shopping();
    final weeks = WeekLists.weeksOf(merge.source);
    final household = lists.household(ownWeek: merge.source.ownWeek);
    if (household != null &&
        (targetListId == null || targetListId == household.id)) {
      return _intoHousehold(household, merge, weeks, activate: activate);
    }
    // Lookup is by the generatedForWeek marker or the rows, never by name.
    final existing = lists.ownListOf(weeks);
    final chosen = targetListId == null || targetListId == existing?.id
        ? null
        : _chosenList(shoppingService, targetListId, weeks);
    if (chosen != null) {
      return _addTo(shoppingService, chosen, merge, activate: activate);
    }

    String listId;
    var createdList = false;
    if (existing != null) {
      listId = existing.id;
    } else {
      final listName = _weekListName(weeks);
      final created = await shoppingService.createPersonalList(listName);
      if (created == null) {
        throw StateError('Could not create shopping list "$listName"');
      }
      listId = created;
      createdList = true;
    }

    final list = shoppingService.lists.firstWhere((l) => l.id == listId);
    final previousMenuIds = list.menuItemIds;
    if (activate) unawaited(_optionsMemory.write(merge.options));

    // A list keeps the mark it had: its rows without a week count by it.
    final marker = list.generatedForWeek ?? weeks.first;
    final others = lists.othersThan(list, merge.source);
    final result = await shoppingService.applyPersonalMerge(
      listId,
      PersonalMergeRequest(
        sync: WeekListSync(
          merge,
          listWeek: marker,
          rowWeek: marker == weeks.first ? null : weeks.first,
          otherRows: WeekLists.rowsOn(others),
          prepare: shoppingService.categoryPreferences.withUserCategory,
        ).writeFor,
        generatedForWeek: marker,
      ),
    );
    final emptied = [
      for (final other in others)
        ?await _emptied(shoppingService, other, merge.source.origin),
    ];
    if (activate) await shoppingService.setActiveList(listId);
    final addedIds = [for (final item in result.added) item.id];

    // BUT-1681: EXACTLY ONE analytics event per merge, and only for a
    // genuine creation. `initial_item_count` carries the volume.
    if (createdList) {
      _links.analytics()?.shopping.logShoppingListCreated(
        listId: listId,
        listType: 'personal',
        initialItemCount: addedIds.length,
        source: 'menu_generated',
      );
    }

    return MenuShoppingMergeReceipt(
      listId: listId,
      // The server's name: a reused list may have been renamed, here or on
      // another device.
      listName: result.list.name,
      addedItemIds: List.unmodifiable(addedIds),
      removedItems: List.unmodifiable(result.removed),
      changedItems: List.unmodifiable(result.changedFrom),
      previousMenuItemIds: previousMenuIds,
      createdList: createdList,
      concurrentChange: result.concurrentChange,
      others: List.unmodifiable(emptied),
    );
  }

  /// Takes the menu's untouched rows off [list], whose week is now on a list
  /// with another week. The person's own rows and the ticked ones stay. Null
  /// when nothing was taken off: a failure is tried again at the next sync,
  /// and must not lose the receipt of the write already made.
  Future<MenuShoppingMergeReceipt?> _emptied(
    UnifiedShoppingService shoppingService,
    UnifiedShoppingList list,
    ShoppingRowOrigin origin,
  ) async {
    PersonalMergeWrite taken(List<UnifiedShoppingItem> rows) =>
        WeekListReconciler.reconcile(
          listRows: rows,
          fresh: const [],
          origin: origin,
        );
    if (taken(WeekListReconciler.menuRows(list)).isEmpty) return null;
    try {
      final result = await shoppingService.applyPersonalMerge(
        list.id,
        PersonalMergeRequest(
          sync: taken,
          generatedForWeek: list.generatedForWeek,
        ),
      );
      return MenuShoppingMergeReceipt(
        listId: list.id,
        listName: result.list.name,
        addedItemIds: const [],
        removedItems: List.unmodifiable(result.removed),
        previousMenuItemIds: list.menuItemIds,
        createdList: false,
        concurrentChange: result.concurrentChange,
      );
    } catch (e, st) {
      AppLogger.error('A week list was not emptied', e, null, st);
      return null;
    }
  }

  /// The sync into the household's list, whose rows each name their week.
  Future<MenuShoppingMergeReceipt> _intoHousehold(
    UnifiedShoppingList household,
    MenuShoppingMergePreview merge,
    List<String> weeks, {
    required bool activate,
  }) async {
    final shoppingService = _links.shopping();
    if (activate) unawaited(_optionsMemory.write(merge.options));
    final result = await shoppingService.applyPersonalMerge(
      household.id,
      PersonalMergeRequest(
        sync: WeekListSync(
          merge,
          listWeek: weeks.first,
          rowWeek: weeks.first,
          prepare: shoppingService.categoryPreferences.withUserCategory,
        ).writeFor,
        generatedForWeek: weeks.first,
        weeks: weeks,
      ),
    );
    if (activate) await shoppingService.setActiveList(household.id);
    return MenuShoppingMergeReceipt(
      listId: household.id,
      listName: result.list.name,
      addedItemIds: List.unmodifiable([
        for (final item in result.added) item.id,
      ]),
      removedItems: List.unmodifiable(result.removed),
      changedItems: List.unmodifiable(result.changedFrom),
      previousMenuItemIds: WeekLists.householdView(
        household,
        weeks,
      ).menuItemIds,
      createdList: false,
      concurrentChange: result.concurrentChange,
    );
  }

  /// The list the user picked, or null when they picked the week's own list.
  UnifiedShoppingList? _chosenList(
    UnifiedShoppingService shoppingService,
    String listId,
    List<String> weeks,
  ) {
    final list = shoppingService.personalLists
        .where((l) => l.id == listId)
        .firstOrNull;
    if (list == null) {
      throw StateError('Shopping list $listId is not a personal list');
    }
    if (weeks.contains(list.generatedForWeek)) return null;
    if (list.generatedForWeek != null) {
      throw StateError(
        'Shopping list $listId follows ${list.generatedForWeek}, not $weeks',
      );
    }
    return list;
  }

  /// The rows go into [list] as plain additions: nothing on it is changed or
  /// taken off, and no sync keeps them in step afterwards, so they carry no
  /// origin stamp.
  Future<MenuShoppingMergeReceipt> _addTo(
    UnifiedShoppingService shoppingService,
    UnifiedShoppingList list,
    MenuShoppingMergePreview merge, {
    required bool activate,
  }) async {
    if (activate) unawaited(_optionsMemory.write(merge.options));
    final rows = [
      for (final item in merge.lines.map((line) => line.toWeekItem()))
        shoppingService.categoryPreferences.withUserCategory(
          // The list follows no week.
          item.copyWith(origins: item.origins?.withoutWeeks()),
        ),
    ];
    final result = await shoppingService.applyPersonalMerge(
      list.id,
      PersonalMergeRequest(
        sync: (_) => PersonalMergeWrite(add: rows),
        // The repository writes this field on every merge; the list's own
        // value keeps it from being marked as, or unmarked from, a week.
        generatedForWeek: list.generatedForWeek,
      ),
    );
    if (activate) await shoppingService.setActiveList(list.id);
    return MenuShoppingMergeReceipt(
      listId: list.id,
      listName: result.list.name,
      addedItemIds: List.unmodifiable([
        for (final item in result.added) item.id,
      ]),
      removedItems: const [],
      changedItems: const [],
      previousMenuItemIds: list.menuItemIds,
      createdList: false,
      concurrentChange: result.concurrentChange,
    );
  }

  /// See `MenuShoppingListGenerator.undo`. False also when the list is as
  /// before but another week list, or what "Slut" took out of the pantry,
  /// could not be put back.
  Future<bool> undoOn(
    String listId,
    UndoReceipt receiptFor,
  ) async {
    final shoppingService = _links.shopping();
    final list = shoppingService.lists.where((l) => l.id == listId).firstOrNull;
    if (list == null) return false;
    final receipt = receiptFor(list, shoppingService.lists);
    if (!await _undoList(list, receipt)) return false;
    var isBack = true;
    for (final other in receipt.others) {
      final emptied = shoppingService.lists
          .where((l) => l.id == other.listId)
          .firstOrNull;
      isBack = emptied != null && await _undoList(emptied, other) && isBack;
    }
    return await _putBack(receipt.usedUp) && isBack;
  }

  Future<bool> _undoList(
    UnifiedShoppingList list,
    MenuShoppingMergeReceipt receipt,
  ) async {
    final shoppingService = _links.shopping();
    // Everything the follows wrote was changed or ticked since.
    if (receipt.addedItemIds.isEmpty &&
        receipt.removedItems.isEmpty &&
        receipt.changedItems.isEmpty) {
      return true;
    }
    final added = receipt.addedItemIds.toSet();
    final left =
        list.items.where((item) => !added.contains(item.id)).length +
        receipt.removedItems.length;
    if (receipt.createdList && left == 0) {
      return shoppingService.deleteList(receipt.listId);
    }
    await shoppingService.undoPersonalMerge(
      receipt.listId,
      receipt.addedItemIds,
      [...receipt.removedItems, ...receipt.changedItems],
    );
    return true;
  }
}
