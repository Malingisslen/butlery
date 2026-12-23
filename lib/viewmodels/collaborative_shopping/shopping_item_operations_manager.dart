/// Manager handling shopping item operations with error handling and state management.

import 'package:butlery/core/di/attribution_from_locator.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:butlery/core/mixins/disposal_guard_mixin.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Outcome of a claim attempt — success, or "someone else took it first".
enum ClaimOutcome {
  claimed,
  unclaimed,
  conflict,
  denied,
  error,
}

/// Result bundle from [ShoppingItemOperationsManager.claimItem] carrying
/// the conflicting user's display name when [ClaimOutcome.conflict].
class ClaimResult {
  const ClaimResult(this.outcome, {this.conflictingDisplayName});

  final ClaimOutcome outcome;
  final String? conflictingDisplayName;

  bool get isSuccess =>
      outcome == ClaimOutcome.claimed || outcome == ClaimOutcome.unclaimed;
}

/// Manages shopping item operations including adding, toggling completion, and error handling.
class ShoppingItemOperationsManager extends ChangeNotifier
    with DisposalGuardMixin {
  final UnifiedShoppingService _shoppingService;
  final String listId;

  bool _isAddingItem = false;
  String _error = '';

  ShoppingItemOperationsManager(this._shoppingService, this.listId);

  bool get isAddingItem => _isAddingItem;

  /// Why the last add / toggle failed, in Swedish. Read through
  /// `CollaborativeShoppingViewModel.consumeItemOperationError` — never
  /// through the ViewModel's own `error`, which drives a full-screen error
  /// state (BUT-1696/BUT-1722).
  String get error => _error;
  bool get hasError => _error.isNotEmpty;

  void setError(String error) {
    _error = error;
    notifyListeners();
  }

  void clearError() {
    _error = '';
    notifyListeners();
  }

  /// Clear the reason at the START of every operation.
  ///
  /// BUT-1696 settled that self-clearing on read is not enough on its own: a
  /// caller that bails on `if (!mounted) return;` never performs the read, so
  /// the next action would inherit a reason that has nothing to do with it.
  /// Clearing here is what makes an early `return false` unambiguous — either
  /// this operation set a reason or there is none.
  void _beginOperation() {
    if (_error.isEmpty) return;
    _error = '';
    notifyListeners();
  }

  /// Returns the new row's id, or null when nothing was added. Add is class
  /// 1 with a 7 s "Ångra", which removes the row
  /// by this id.
  Future<String?> addItem(
    String itemName,
    bool canEdit,
    Future<void> Function() onListRefresh,
    void Function(String activity, DateTime time) onActivityUpdate, {
    double amount = 1.0,
    String unit = '',
    String category = ShoppingCategory.other,
    String? note,
  }) async {
    _beginOperation();
    // An empty field is not a refusal — the shopper simply hasn't typed
    // anything, and a snackbar would be noise. A LOCAL permission refusal is a
    // refusal and must say so (BUT-1722): the row's controls are gated on
    // `canView`, so a view-only member can reach this call and, without a
    // reason set here, would get silence.
    if (itemName.trim().isEmpty) return null;
    if (!canEdit) {
      setError(AppLocale.current.shoppingNoEditPermissionShared);
      return null;
    }

    _setAddingItem(true);

    try {
      AppLogger.info('➕ Lägger till artikel: $itemName');

      final id = await _shoppingService.addItemTo(
        listId,
        name: itemName.trim(),
        amount: amount,
        unit: unit,
        category: category,
        note: note,
      );

      if (id != null) {
        await onListRefresh();
        onActivityUpdate(
          AppLocale.current.shoppingItemAdded(itemName),
          clock.now(),
        );
        AppLogger.success('✅ Artikel tillagd: $itemName');
        return id;
      } else {
        setError(AppLocale.current.errorCouldNotAddItem);
        AppLogger.error('❌ Kunde inte lägga till artikel: $itemName');
        return null;
      }
    } catch (e) {
      setError(AppLocale.current.errorCouldNotAddItem);
      AppLogger.error('❌ Exception vid tillägg av artikel', e);
      return null;
    } finally {
      _setAddingItem(false);
    }
  }

  /// The bulk delete of "Välj". False when the rows could not be removed.
  Future<bool> removeItems(Iterable<String> itemIds, bool canEdit) async {
    _beginOperation();
    if (!canEdit) return false;
    return _shoppingService.removeItemsFrom(listId, itemIds.toList());
  }

  /// "Ångra" after [removeItems]: the rows come back as they were, claim and
  /// tick included.
  Future<bool> restoreItems(
    List<UnifiedShoppingItem> items,
    bool canEdit,
  ) async {
    _beginOperation();
    if (!canEdit) return false;
    return _shoppingService.restoreItemsTo(listId, items);
  }

  Future<bool> toggleItemCompletion(
    String itemId,
    UnifiedShoppingList? currentList,
    bool canEdit,
    Future<void> Function() onListRefresh,
    void Function(String activity, DateTime time) onActivityUpdate,
  ) async {
    _beginOperation();
    // BUT-1722: the checkbox and the row `onTap` are gated on `canView`
    // (collaborative_shopping_items.dart), so a member with `view` permission
    // CAN tap and lands here. Refusing without a reason is exactly the
    // "checkbox that silently refused to stay ticked" this work exists to
    // remove — the stale-rights case is covered further down by the server's
    // own sentence, this is the local half.
    if (!canEdit) {
      setError(AppLocale.current.shoppingNoEditPermissionShared);
      return false;
    }

    try {
      AppLogger.info('🔄 Växlar artikel status: $itemId');

      final item = currentList?.items.firstWhere((i) => i.id == itemId);
      if (item == null) {
        setError(AppLocale.current.shoppingListNotFound);
        return false;
      }

      final success = await _shoppingService.toggleItemBoughtIn(
        listId,
        itemId,
      );

      if (success) {
        await onListRefresh();
        onActivityUpdate(
          !item.bought
              ? AppLocale.current.shoppingItemMarkedComplete
              : AppLocale.current.shoppingItemMarkedIncomplete,
          clock.now(),
        );
        AppLogger.success('✅ Artikel status växlad: $itemId');
        return true;
      } else {
        // BUT-1696: prefer the service's specific reason (denied / list gone /
        // no connection) over the generic sentence — on a shared list that
        // distinction is the whole answer. Consuming it here also keeps the
        // service's one-shot slot from carrying a stale message to the next
        // reader on another screen.
        setError(
          _shoppingService.consumeMutationError() ??
              AppLocale.current.errorCouldNotUpdateItem,
        );
        AppLogger.error('❌ Kunde inte växla artikel status: $itemId');
        return false;
      }
    } catch (e) {
      setError(AppLocale.current.errorCouldNotUpdateItem);
      AppLogger.error('❌ Exception vid växling av artikel status', e);
      return false;
    }
  }

  void _setAddingItem(bool adding) {
    _isAddingItem = adding;
    notifyListeners();
  }

  /// Claim an item — "Tar jag" / "I'll get this" (BUT-238).
  ///
  /// Last-writer-wins semantics at Firestore. To keep the UI honest,
  /// we pre-check local state: if another user already holds the claim,
  /// we refuse with [ClaimOutcome.conflict] and let the caller surface
  /// "Anna tog den — välj en annan".
  ///
  /// Routing: ViewModel → this manager → UnifiedShoppingService.updateItem.
  /// Widgets must never talk to the service directly.
  Future<ClaimResult> claimItem(
    String itemId,
    UnifiedShoppingList? currentList,
    bool canEdit,
    Future<void> Function() onListRefresh,
    void Function(String activity, DateTime time) onActivityUpdate,
  ) async {
    if (!canEdit) return const ClaimResult(ClaimOutcome.denied);

    try {
      final item = currentList?.items.firstWhere((i) => i.id == itemId);
      if (item == null) return const ClaimResult(ClaimOutcome.error);

      final permissionService = ServiceLocator.get<PermissionService>();
      final currentUser = permissionService.currentUser;
      if (currentUser == null) return const ClaimResult(ClaimOutcome.denied);

      final alreadyHeld = item.assignedToUserId;
      if (alreadyHeld != null && alreadyHeld != currentUser.uid) {
        // Pre-flight collision — someone else took it in local state.
        return ClaimResult(
          ClaimOutcome.conflict,
          conflictingDisplayName: item.assignedToDisplayName,
        );
      }

      final claimed = item.assign(
        userId: currentUser.uid,
        displayName: attributionSourceFromLocator().displayName,
      );

      final success = await _shoppingService.updateCollaborativeItem(
        listId,
        claimed,
      );
      if (success) {
        await onListRefresh();
        onActivityUpdate(
          AppLocale.current.shoppingItemClaimed(item.name),
          clock.now(),
        );
        return const ClaimResult(ClaimOutcome.claimed);
      }
      return const ClaimResult(ClaimOutcome.error);
    } catch (e) {
      AppLogger.error('claimItem failed', e);
      return const ClaimResult(ClaimOutcome.error);
    }
  }

  /// Release a claim — "Lämna tillbaka" (BUT-238). Only the current assignee
  /// may unclaim; anyone else with edit rights must use [claimItem] to take over.
  Future<ClaimResult> unclaimItem(
    String itemId,
    UnifiedShoppingList? currentList,
    bool canEdit,
    Future<void> Function() onListRefresh,
    void Function(String activity, DateTime time) onActivityUpdate,
  ) async {
    if (!canEdit) return const ClaimResult(ClaimOutcome.denied);

    try {
      final item = currentList?.items.firstWhere((i) => i.id == itemId);
      if (item == null) return const ClaimResult(ClaimOutcome.error);

      final permissionService = ServiceLocator.get<PermissionService>();
      final currentUser = permissionService.currentUser;
      if (currentUser == null) return const ClaimResult(ClaimOutcome.denied);

      if (item.assignedToUserId != currentUser.uid) {
        return const ClaimResult(ClaimOutcome.denied);
      }

      final released = item.unassign(
        userId: currentUser.uid,
        displayName: attributionSourceFromLocator().displayName,
      );
      final success = await _shoppingService.updateCollaborativeItem(
        listId,
        released,
      );
      if (success) {
        await onListRefresh();
        onActivityUpdate(
          AppLocale.current.shoppingItemUnclaimed(item.name),
          clock.now(),
        );
        return const ClaimResult(ClaimOutcome.unclaimed);
      }
      return const ClaimResult(ClaimOutcome.error);
    } catch (e) {
      AppLogger.error('unclaimItem failed', e);
      return const ClaimResult(ClaimOutcome.error);
    }
  }
}
