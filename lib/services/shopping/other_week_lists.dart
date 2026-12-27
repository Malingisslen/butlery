import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart'
    show PersonalMergeRequest, PersonalMergeResult, PersonalMergeWrite;
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/week_list_follow_notice.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/shopping/week_lists.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

/// The person's other week lists, whose weeks a sync moves to the list it
/// writes (BUT-2548). The lists are written one after the other, so a row can
/// be ticked, or its tick taken back, in between (BUT-2732).
class OtherWeekLists {
  OtherWeekLists(this._shopping, this._lists, this._origin)
    : counted = WeekLists.rowsOn(
        _lists,
      ).where(WeekListReconciler.isSettled).toList();

  final UnifiedShoppingService _shopping;
  final List<UnifiedShoppingList> _lists;
  final ShoppingRowOrigin _origin;

  /// The rows the first write is computed beside: it buys nothing for them.
  final List<UnifiedShoppingItem> counted;

  /// Takes the menu's untouched rows off the lists, after the write [first]
  /// is the receipt of. The person's own rows and the ticked ones stay.
  ///
  /// A row ticked or changed by hand since that write was computed would
  /// leave its food on both lists, so the write is then made again with
  /// [syncAgain], beside that row too. The receipt is for both writes.
  Future<MenuShoppingMergeReceipt> empty(
    MenuShoppingMergeReceipt first, {
    required Future<PersonalMergeResult> Function(
      List<UnifiedShoppingItem> otherRows,
    )
    syncAgain,
  }) async {
    final emptied = <MenuShoppingMergeReceipt>[];
    final since = <UnifiedShoppingItem>[];
    for (final list in _lists) {
      final done = await _emptied(list);
      if (done == null) continue;
      emptied.add(done.receipt);
      since.addAll(done.settledSince);
    }
    PersonalMergeResult? again;
    if (since.isNotEmpty) {
      try {
        again = await syncAgain([...counted, ...since]);
      } catch (e, st) {
        // The food is on both lists until the next sync, and the receipt of
        // the writes already made must not be lost.
        AppLogger.error('A week list was not computed again', e, null, st);
      }
    }
    return _together(first, again, emptied);
  }

  /// Null when nothing was taken off: a failure is tried again at the next
  /// sync, and must not lose the receipt of the write already made.
  Future<
    ({
      MenuShoppingMergeReceipt receipt,
      List<UnifiedShoppingItem> settledSince,
    })?
  >
  _emptied(UnifiedShoppingList list) async {
    final countedIds = {for (final row in counted) row.id};
    // The sync can be computed more than once; the last one is written.
    var seen = const <UnifiedShoppingItem>[];
    PersonalMergeWrite taken(List<UnifiedShoppingItem> rows) {
      // A counted row stays also when its tick was taken back since: nothing
      // was bought for it on the other list.
      seen = [
        for (final row in rows)
          if (!countedIds.contains(row.id)) row,
      ];
      return WeekListReconciler.reconcile(
        listRows: seen,
        fresh: const [],
        origin: _origin,
      );
    }

    if (taken(WeekListReconciler.menuRows(list)).isEmpty) return null;
    try {
      final result = await _shopping.applyPersonalMerge(
        list.id,
        PersonalMergeRequest(
          sync: taken,
          generatedForWeek: list.generatedForWeek,
        ),
      );
      final settled = WeekListReconciler.rowsOf(
        seen,
        _origin,
      ).where(WeekListReconciler.isSettled).toList();
      return (
        receipt: MenuShoppingMergeReceipt(
          listId: list.id,
          listName: result.list.name,
          addedItemIds: const [],
          removedItems: List.unmodifiable(result.removed),
          previousMenuItemIds: list.menuItemIds,
          createdList: false,
          concurrentChange: result.concurrentChange,
        ),
        settledSince: WeekLists.rowsOn([
          list.copyWith(
            items: settled,
            menuItemIds: [for (final row in settled) row.id],
          ),
        ]),
      );
    } catch (e, st) {
      AppLogger.error('A week list was not emptied', e, null, st);
      return null;
    }
  }

  static MenuShoppingMergeReceipt _together(
    MenuShoppingMergeReceipt first,
    PersonalMergeResult? again,
    List<MenuShoppingMergeReceipt> emptied,
  ) {
    // Counted net, as the follows are: a row the first write added and the
    // second took off is neither.
    var both = WeekListFollowNotice.merge(null, first);
    if (again != null) {
      both = WeekListFollowNotice.merge(
        both,
        MenuShoppingMergeReceipt(
          listId: first.listId,
          listName: again.list.name,
          addedItemIds: [for (final item in again.added) item.id],
          removedItems: again.removed,
          changedItems: again.changedFrom,
          previousMenuItemIds: first.previousMenuItemIds,
          createdList: false,
        ),
      );
    }
    return MenuShoppingMergeReceipt(
      listId: first.listId,
      listName: again?.list.name ?? first.listName,
      addedItemIds: both.addedIds,
      removedItems: both.removed,
      changedItems: both.changed,
      previousMenuItemIds: first.previousMenuItemIds,
      createdList: first.createdList,
      concurrentChange:
          first.concurrentChange || (again?.concurrentChange ?? false),
      others: List.unmodifiable(emptied),
    );
  }
}
