import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/pantry/pantry_purchase.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// BUT-1050: the policy seam between shopping-list checkoff and the pantry.
///
/// When a shopping item is checked off (marked bought), this service decides
/// whether it should flow into the pantry. It fires
/// [PantryService.addFromShoppingItem] ONLY on a genuine false→true checkoff
/// AND only while `UserProfile.addsBoughtToPantry` holds (on from the start,
/// H-39). It
/// also carries the answer "Har hemma" ([haveAtHome]). [PantryPurchase]
/// decides which existing rows either of them writes to.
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

    return _inTurn(() => _checkOff(userId, item));
  }

  Future<T> _inTurn<T>(Future<T> Function() run) {
    final done = _queue.then((_) => run());
    _queue = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  /// "Har hemma" on a list row (BUT-2491): the item is at home, so its pantry
  /// rows are confirmed, or it is added without an amount. An answer rather
  /// than a purchase, so the switch for bought items does not apply.
  /// [rows] are the list's, so the food's other parts on it stay to buy
  /// ([PantryPurchase.confirm]).
  Future<PantryCheckoffReceipt> haveAtHome(
    String userId,
    UnifiedShoppingItem item, {
    List<UnifiedShoppingItem> rows = const [],
  }) {
    final otherParts = WeekListReconciler.otherParts(item, rows);
    return _inTurn(
      () => _write(
        userId,
        PantryPurchase.asNewRow(item, otherParts),
        (pantry, now) =>
            PantryPurchase.confirm(item, pantry, now, otherParts: otherParts),
        withAmount: PantryPurchase.hasOwnAmount(item, otherParts),
      ),
    );
  }

  Future<PantryCheckoffReceipt> _checkOff(
    String userId,
    UnifiedShoppingItem item,
  ) => _write(
    userId,
    item,
    (pantry, now) => [?PantryPurchase.checkOff(item, pantry, now)],
    withAmount: !PantryPurchase.keepsNoAmount(item),
  );

  /// Writes what [plan] makes of the pantry, or adds [item] when no row is
  /// there to write. A row deleted elsewhere since the copy was read is read
  /// again once.
  Future<PantryCheckoffReceipt> _write(
    String userId,
    UnifiedShoppingItem item,
    List<PantryRowChange> Function(List<PantryItem> pantry, DateTime now)
    plan, {
    required bool withAmount,
    bool retried = false,
  }) async {
    final pantry = await _pantryFor(userId);
    try {
      var rows = plan(pantry, clock.now().toUtc());
      if (rows.isEmpty) {
        final added = await _pantryService.addFromShoppingItem(
          userId,
          item,
          withAmount: withAmount,
        );
        rows = [PantryRowChange.created(added)];
      } else {
        await _pantryService.writeRows(userId, rows);
      }
      _afterWrite(rows);
      return await _pantryService.receiptFor(userId, rows);
    } catch (e) {
      // What is stored is now unknown, so the next one reads it again.
      _closeListener();
      if (!retried && e is FirebaseException && e.code == 'not-found') {
        return _write(
          userId,
          item,
          plan,
          withAmount: withAmount,
          retried: true,
        );
      }
      rethrow;
    }
  }

  /// Ångra after a check-off: takes back what [receipt] put in the pantry.
  /// The copy this visit holds may now be wrong, so the next check-off reads
  /// the pantry again.
  Future<void> takeBack(String userId, PantryCheckoffReceipt receipt) =>
      _inTurn(() {
        _closeListener();
        return _pantryService.takeBackCheckoff(userId, receipt);
      });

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

  void _afterWrite(List<PantryRowChange> rows) {
    final items = _items;
    if (items == null) return;
    final after = {for (final row in rows) row.itemId: row.after!};
    _items = [
      for (final p in items) after.remove(p.id) ?? p,
      ...after.values,
    ];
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
