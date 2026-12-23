import 'dart:async';

import 'package:collection/collection.dart';

import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// BUT-1050: the policy seam between shopping-list checkoff and the pantry.
///
/// When a shopping item is checked off (marked bought), this service decides
/// whether it should flow into the pantry. It fires
/// [PantryService.addFromShoppingItem] ONLY on a genuine false→true checkoff
/// AND only while `UserProfile.addsBoughtToPantry` holds (on from the start,
/// H-39). It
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
  /// item, or un-checking, is a no-op. The add is further gated on
  /// `UserProfile.addsBoughtToPantry`. Returns what was put in the pantry, for
  /// Ångra, or null when nothing was.
  Future<PantryCheckoffReceipt?> onItemCheckedOff(
    String userId,
    UnifiedShoppingItem item, {
    required bool wasBought,
  }) async {
    // Only a genuine false→true check-off triggers the pantry flow.
    if (wasBought || !item.bought) return null;

    // The preference lives on the complete user profile.
    final profile = _userService.currentUserProfile;
    if (profile == null || !profile.addsBoughtToPantry) return null;

    final run = _queue.then((_) => _checkOff(userId, item));
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<PantryCheckoffReceipt?> _checkOff(
    String userId,
    UnifiedShoppingItem item,
  ) async {
    // Dedup: aggregate into an existing pantry item with the same ingredient
    // name + unit, instead of creating a duplicate entry. Both sides are read
    // the way the list's pantry deduction reads them, so what covers a row
    // there is what a check-off grows here (BUT-2639).
    final existing = await _pantryFor(userId);
    final bought = _asTheListReads(item.name, item.unit);
    final sameName = existing
        .where(
          (p) => IngredientIdentity.sameItem(
            _asTheListReads(p.ingredientName, p.unit).name,
            p.ingredientId,
            bought.name,
            item.ingredientId,
          ),
        )
        .toList();
    final match = sameName.firstWhereOrNull(
      (p) => _asTheListReads(p.ingredientName, p.unit).unit == bought.unit,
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
      return adjusted
          ? PantryCheckoffReceipt(
              itemId: match.id,
              kind: PantryCheckoffKind.added,
              amount: item.amount,
            )
          : null;
    }

    // A row without an amount ("har hemma") has
    // nothing to add to. Q5-02 = A (produktbeslut 2026-09-24): it takes the
    // bought amount, in the bought unit, since "har hemma" named no unit to
    // keep. Interpretation: that holds for a same-name row in any unit; a
    // row with a known amount in another unit is still a row of its own.
    // Names that are only alike once cleaned must agree on cloves or heads,
    // since the row keeps its own name and takes the bought unit.
    final unknown =
        match ??
        sameName.firstWhereOrNull(
          (p) =>
              p.quantity == null &&
              (IngredientIdentity.sameItem(
                    p.ingredientName,
                    p.ingredientId,
                    item.name,
                    item.ingredientId,
                  ) ||
                  (_asTheListReads(p.ingredientName, p.unit).unit ==
                          'klyfta') ==
                      (bought.unit == 'klyfta')),
        );
    if (unknown != null) {
      // Nothing known was bought: "har hemma" stays as it is. Otherwise the
      // amount goes relatively, so a second purchase on another device at
      // the same time is added, not lost.
      if (item.amount <= 0) return null;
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
      return filled
          ? PantryCheckoffReceipt(
              itemId: unknown.id,
              kind: PantryCheckoffKind.filled,
              amount: item.amount,
            )
          : null;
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
    return PantryCheckoffReceipt(
      itemId: added.id,
      kind: PantryCheckoffKind.created,
      amount: item.amount,
    );
  }

  /// One of the returned unit holds as much as one of [unit], so a bought
  /// amount is added to the row as it is.
  static ({String name, String unit}) _asTheListReads(
    String name,
    String unit,
  ) {
    final clean = ShoppingLineCleaner.clean(
      name,
      unit: UnitDefinitions.canonical(unit),
    );
    return (
      name: clean.name,
      unit: PantryUnitFactor.isCount(clean.unit) ? '' : clean.unit,
    );
  }

  /// Ångra after a check-off: takes back what [receipt] put in the pantry.
  /// The copy this visit holds may now be wrong, so the next check-off reads
  /// the pantry again.
  Future<void> takeBack(String userId, PantryCheckoffReceipt receipt) {
    final run = _queue.then((_) {
      _closeListener();
      return _pantryService.takeBackCheckoff(userId, receipt);
    });
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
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
