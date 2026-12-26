// lib/services/shopping/menu_shopping_list_writer.dart

import 'dart:async';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart'
    show PersonalMergeRequest, PersonalMergeWrite;
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/week_list_follower.dart'
    show MenuShoppingOptionsMemory;
import 'package:butlery/services/shopping/week_list_reconciler.dart';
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

/// The write half of `MenuShoppingListGenerator`: the merge into a list and
/// its Ångra. Callers wrap each call in the service's operation guard.
class MenuShoppingListWriter {
  MenuShoppingListWriter(this._links, this._optionsMemory);

  final MenuShoppingLinks _links;
  final MenuShoppingOptionsMemory _optionsMemory;

  /// [ownWeek]: the person's own week on "Min resa", whose list is their own
  /// week list even in a household.
  UnifiedShoppingList? weekList(DateTime week, {bool ownWeek = false}) {
    final weekKey = IsoWeekUtils.weekKeyOf(week);
    final household = ownWeek ? null : _household();
    if (household != null) {
      final view = _householdWeek(household, weekKey);
      return view.menuItemIds!.isEmpty ? null : view;
    }
    return _links
        .shopping()
        .personalLists
        .where((l) => l.generatedForWeek == weekKey)
        .firstOrNull;
  }

  /// Read from the lists in memory, so opening the sheet costs no read.
  MenuShoppingListTargets targetsFor(DateTime week, {bool ownWeek = false}) {
    final household = ownWeek ? null : _household();
    final current = household == null
        ? weekList(week, ownWeek: ownWeek)
        : _householdWeek(household, IsoWeekUtils.weekKeyOf(week));
    return MenuShoppingListTargets(
      weekList: current,
      newWeekListName: household?.name ?? _weekListName(week),
      // The week's own list is stamped, so it is never among them.
      others: List.unmodifiable(
        _links.shopping().personalLists.where(
          (l) => l.generatedForWeek == null,
        ),
      ),
    );
  }

  /// Del 4: in a household the week's rows go to the household's one list.
  UnifiedShoppingList? _household() =>
      _links.shopping().lists.where((l) => l.isHousehold).firstOrNull;

  /// The household list seen as [weekKey]'s list: `menuItemIds` names the
  /// rows written for that week, so the follow and the sheet treat them as a
  /// week list's rows and nothing else on the list.
  static UnifiedShoppingList _householdWeek(
    UnifiedShoppingList household,
    String weekKey,
  ) => household.copyWith(
    generatedForWeek: weekKey,
    menuItemIds: [
      for (final item in household.items)
        if (item.origins?.week == weekKey) item.id,
    ],
  );

  static String _weekListName(DateTime week) => AppLocale.current
      .menuGeneratedShoppingListName(IsoWeekUtils.isoWeekNumber(week));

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
    final weekKey = IsoWeekUtils.weekKeyOf(merge.source.week);
    final household = merge.source.ownWeek ? null : _household();
    if (household != null &&
        (targetListId == null || targetListId == household.id)) {
      return _intoHousehold(household, merge, weekKey, activate: activate);
    }
    final chosen = targetListId == null
        ? null
        : _chosenList(shoppingService, targetListId, weekKey);
    if (chosen != null) {
      return _addTo(shoppingService, chosen, merge, activate: activate);
    }

    final date = merge.source.week;
    final listName = _weekListName(date);

    // Lookup is by the generatedForWeek marker, never by name.
    final existing = shoppingService.personalLists
        .where((l) => l.generatedForWeek == weekKey)
        .toList();
    String listId;
    var createdList = false;
    if (existing.isNotEmpty) {
      listId = existing.first.id;
    } else {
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

    final origin = merge.source.origin;
    final fresh = WeekListReconciler.stamp(
      _rows(shoppingService, merge),
      origin,
    );
    final result = await shoppingService.applyPersonalMerge(
      listId,
      PersonalMergeRequest(
        sync: (listRows) => WeekListReconciler.reconcile(
          listRows: listRows,
          fresh: fresh,
          origin: origin,
          neededParts: merge.neededParts,
        ),
        generatedForWeek: weekKey,
      ),
    );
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
    );
  }

  /// The week's sync into the household's list. The fresh rows carry the
  /// week before they are compared, so a row the sync wrote reads unchanged.
  Future<MenuShoppingMergeReceipt> _intoHousehold(
    UnifiedShoppingList household,
    MenuShoppingMergePreview merge,
    String weekKey, {
    required bool activate,
  }) async {
    final shoppingService = _links.shopping();
    if (activate) unawaited(_optionsMemory.write(merge.options));
    final origin = merge.source.origin;
    final fresh = [
      for (final item in WeekListReconciler.stamp(
        _rows(shoppingService, merge),
        origin,
      ))
        item.copyWith(
          origins: (item.origins ?? ShoppingItemOrigins.of(const [])).withWeek(
            weekKey,
          ),
        ),
    ];
    final result = await shoppingService.applyPersonalMerge(
      household.id,
      PersonalMergeRequest(
        sync: (listRows) => WeekListReconciler.reconcile(
          listRows: listRows,
          fresh: fresh,
          origin: origin,
          neededParts: merge.neededParts,
        ),
        generatedForWeek: weekKey,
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
      previousMenuItemIds: _householdWeek(household, weekKey).menuItemIds,
      createdList: false,
      concurrentChange: result.concurrentChange,
    );
  }

  /// The list the user picked, or null when they picked the week's own list.
  UnifiedShoppingList? _chosenList(
    UnifiedShoppingService shoppingService,
    String listId,
    String weekKey,
  ) {
    final list = shoppingService.personalLists
        .where((l) => l.id == listId)
        .firstOrNull;
    if (list == null) {
      throw StateError('Shopping list $listId is not a personal list');
    }
    if (list.generatedForWeek == weekKey) return null;
    if (list.generatedForWeek != null) {
      throw StateError(
        'Shopping list $listId follows ${list.generatedForWeek}, not $weekKey',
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
    final rows = _rows(shoppingService, merge);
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

  static List<UnifiedShoppingItem> _rows(
    UnifiedShoppingService shoppingService,
    MenuShoppingMergePreview merge,
  ) => [
    for (final line in merge.lines)
      shoppingService.categoryPreferences.withUserCategory(line.toWeekItem()),
  ];

  /// See `MenuShoppingListGenerator.undo`. False also when the list is as
  /// before but what "Slut" took out of the pantry could not be put back.
  Future<bool> undoOn(
    String listId,
    MenuShoppingMergeReceipt Function(UnifiedShoppingList list) receiptFor,
  ) async {
    final shoppingService = _links.shopping();
    final list = shoppingService.lists.where((l) => l.id == listId).firstOrNull;
    if (list == null) return false;
    final receipt = receiptFor(list);
    return await _undoList(list, receipt) && await _putBack(receipt.usedUp);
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
