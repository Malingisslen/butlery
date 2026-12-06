import 'dart:async';

import 'package:collection/collection.dart';

import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/pantry/pantry_item.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// BUT-1050: the policy seam between shopping-list checkoff and the pantry.
///
/// When a shopping item is checked off (marked bought), this service decides
/// whether it should flow into the pantry. It fires
/// [PantryService.addFromShoppingItem] ONLY on a genuine false→true checkoff
/// AND only when the user has enabled the `autoAddBoughtToPantry` preference. It
/// also owns the dedup decision — an existing pantry item with a matching
/// ingredient name and unit has its quantity aggregated
/// instead of a duplicate entry being created.
///
/// Keeping this policy here (rather than in [PantryService.addFromShoppingItem],
/// which stays a pure always-add helper) means the low-level list-state mutation
/// in `ShoppingItemManagementModule.toggleItemBought` doesn't have to grow
/// userId / service / preference dependencies.
class ShoppingCheckoffPantryService with StreamManagementMixin {
  ShoppingCheckoffPantryService({
    required PantryService pantryService,
    required OwnProfileReader userService,
  }) : _pantryService = pantryService,
       _userService = userService;

  final PantryService _pantryService;
  final OwnProfileReader _userService;

  /// BUT-2558: a shopping trip reads the pantry once. A listener opened on
  /// the first check-off keeps the copy current, own writes from the pantry
  /// view included, and closes after this long without a check-off.
  static const visitIdle = Duration(minutes: 10);

  /// How long the first check-off waits for the server's copy before it
  /// settles for the device's cache: a cached copy can lack a row another
  /// device added, and a check-off would then add it a second time.
  static const serverWait = Duration(seconds: 3);

  static const _listenerName = 'checkoffPantry';
  static const _idleTimerName = 'checkoffPantryIdle';
  static const _serverWaitTimerName = 'checkoffPantryServerWait';

  String? _listenedUserId;
  List<PantryItem>? _items;
  Completer<void>? _ready;

  /// Check-offs run one at a time, so two quick ticks of the same new item
  /// see each other's row instead of both adding one.
  Future<void> _queue = Future.value();

  Future<void> dispose() async {
    _forget();
    await disposeStreamResources();
  }

  /// Called when a shopping item's bought-state has just changed.
  ///
  /// [wasBought] is the item's PREVIOUS bought-state. Only a false→true
  /// transition (a fresh check-off) is acted on; re-toggling an already-bought
  /// item, or un-checking, is a no-op. The add is further gated on the user's
  /// auto-add preference being ON.
  Future<void> onItemCheckedOff(
    String userId,
    UnifiedShoppingItem item, {
    required bool wasBought,
  }) async {
    // Only a genuine false→true check-off triggers the pantry flow.
    if (wasBought || !item.bought) return;

    // Gate on the user's opt-in preference (lives on the complete user profile).
    final profile = _userService.currentUserProfile;
    if (profile == null || !profile.autoAddBoughtToPantry) return;

    final run = _queue.then((_) => _checkOff(userId, item));
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _checkOff(String userId, UnifiedShoppingItem item) async {
    // Dedup: aggregate into an existing pantry item with the same ingredient
    // name + unit, instead of creating a duplicate entry.
    final existing = await _pantryFor(userId);
    final sameName = existing
        .where(
          (p) => IngredientIdentity.sameItem(
            p.ingredientName,
            p.ingredientId,
            item.name,
            item.ingredientId,
          ),
        )
        .toList();
    final unit = UnitDefinitions.canonical(item.unit);
    final match = sameName.firstWhereOrNull(
      (p) => UnitDefinitions.canonical(p.unit) == unit,
    );

    if (match != null && match.quantity != null) {
      // What was bought is added as a relative change, never as a new total
      // computed here: a tick on another device in
      // the meantime is kept.
      final adjusted = await _pantryService.adjustQuantity(
        userId,
        match,
        item.amount,
      );
      _afterWrite(
        adjusted,
        match.copyWith(quantity: match.quantity! + item.amount),
      );
      return;
    }

    // A row without an amount ("har hemma") has
    // nothing to add to. Q5-02 = A (produktbeslut 2026-09-24): it takes the
    // bought amount, in the bought unit, since "har hemma" named no unit to
    // keep. Interpretation: that holds for a same-name row in any unit; a
    // row with a known amount in another unit is still a row of its own.
    final unknown =
        match ?? sameName.firstWhereOrNull((p) => p.quantity == null);
    if (unknown != null) {
      // Nothing known was bought: "har hemma" stays as it is. Otherwise the
      // amount goes relatively, so a second purchase on another device at
      // the same time is added, not lost.
      if (item.amount <= 0) return;
      final filled = await _pantryService.fillUnknownQuantity(
        userId,
        unknown,
        item.amount,
        item.unit,
      );
      _afterWrite(
        filled,
        unknown.copyWith(quantity: item.amount, unit: item.unit),
      );
      return;
    }

    final PantryItem added;
    try {
      added = await _pantryService.addFromShoppingItem(userId, item);
    } catch (_) {
      _closeListener();
      rethrow;
    }
    final items = _items;
    if (items != null && items.every((p) => p.id != added.id)) {
      _items = [...items, added];
    }
  }

  /// The pantry as the listener last delivered it, opening the listener on
  /// the first check-off of a visit. Throws when the pantry cannot be read:
  /// an empty copy would add rows that are already there.
  Future<List<PantryItem>> _pantryFor(String userId) async {
    if (_listenedUserId != userId) _closeListener();
    final ready = _ready ?? _open(userId);
    await ready.future;
    cancelNamedTimer(_idleTimerName);
    addTimer(Timer(visitIdle, _closeListener), name: _idleTimerName);
    return _items ?? const [];
  }

  Completer<void> _open(String userId) {
    final ready = _ready = Completer<void>();
    _listenedUserId = userId;
    var waited = false;
    void settle() {
      cancelNamedTimer(_serverWaitTimerName);
      if (!ready.isCompleted) ready.complete();
    }

    addTimer(
      Timer(serverWait, () {
        waited = true;
        if (_items != null && identical(_ready, ready)) settle();
      }),
      name: _serverWaitTimerName,
    );
    addSubscription(
      _pantryService
          .watchAllWithSource(userId)
          .listen(
            (snapshot) {
              if (!identical(_ready, ready)) return;
              _items = snapshot.items;
              if (!snapshot.fromCache || waited) settle();
            },
            onError: (Object error, StackTrace stack) {
              if (!identical(_ready, ready)) return;
              if (!ready.isCompleted) {
                ready.completeError(error, stack);
              } else {
                AppLogger.warning(
                  'Pantry listener for check-off failed: $error',
                );
              }
              _closeListener();
            },
          ),
      name: _listenerName,
    );
    return ready;
  }

  /// A write that reported failure leaves the copy unknown, so the next
  /// check-off reads the pantry again.
  void _afterWrite(bool written, PantryItem updated) {
    final items = _items;
    if (!written || items == null) {
      _closeListener();
      return;
    }
    _items = [for (final p in items) p.id == updated.id ? updated : p];
  }

  void _closeListener() {
    _forget();
    cancelNamedTimer(_idleTimerName);
    cancelNamedTimer(_serverWaitTimerName);
    unawaited(cancelNamedSubscription(_listenerName));
  }

  /// A check-off still waiting for the first copy is failed rather than left
  /// waiting for a listener that is gone.
  void _forget() {
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(StateError('Pantry listener closed'));
    }
    _listenedUserId = null;
    _items = null;
    _ready = null;
  }
}
