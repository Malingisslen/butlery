// lib/repositories/firebase/household_shopping_repository.dart

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/firebase/modules/household_list_row_payload.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/firebase/same_rows.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';

/// The rows of a household's one shared shopping list (del 4),
/// `households/{hid}/lists/main/household_list_items`.
///
/// Every member reads and writes it; `firestore.rules` checks membership and
/// binds the uids to the writer, so the app's own check here is that a write
/// names only the signed-in account. Writes stay on Firestore's queue like a
/// person's own list, except a tick made online, which is a transaction so
/// that two people ticking the same row fill the pantry once.
class FirebaseHouseholdShoppingRepository
    with ErrorHandlingMixin, PermissionValidationMixin {
  FirebaseHouseholdShoppingRepository(
    this.householdId, {
    required String? Function() currentUserId,
    required String? Function() currentUserDisplayName,
    FirebaseAuditRepository? auditRepository,
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _currentUserId = currentUserId,
       _currentUserDisplayName = currentUserDisplayName,
       _auditRepository = auditRepository;

  final String householdId;
  final FirebaseFirestore _firestore;
  final String? Function() _currentUserId;
  final String? Function() _currentUserDisplayName;
  final FirebaseAuditRepository? _auditRepository;

  /// A ticked row stays on the list this long, then is no longer loaded.
  static const boughtWindow = Duration(days: 14);

  /// The rows as the last snapshot showed them, by id: what decides whether
  /// a write creates a row or changes one, and what a tick changed from.
  final Map<String, UnifiedShoppingItem> _stored = {};

  /// Rows whose tick this phone made but another member's tick reached the
  /// server first, so this phone must not fill the pantry for them.
  final Set<String> _lostTicks = {};

  CollectionReference<Map<String, dynamic>> get _rows => _firestore
      .collection(FirestoreCollections.households)
      .doc(householdId)
      .collection(FirestoreCollections.householdLists)
      .doc(FirestoreCollections.householdMainList)
      .collection(FirestoreCollections.householdListItems);

  String get _resource =>
      '${FirestoreCollections.households}/$householdId/'
      '${FirestoreCollections.householdListItems}';

  /// The two queries [watch] listens to: the rows not ticked, and the rows
  /// ticked since [now] minus [boughtWindow]. One field each, so no
  /// composite index. Opening the list reads the documents these return.
  @visibleForTesting
  ({Query<Map<String, dynamic>> open, Query<Map<String, dynamic>> recent})
  listQueries(DateTime now) => (
    open: _rows.where('bought', isEqualTo: false),
    recent: _rows.where(
      'purchasedAt',
      isGreaterThanOrEqualTo: Timestamp.fromDate(now.subtract(boughtWindow)),
    ),
  );

  /// Whether the server, not only the cache, has answered both queries of the
  /// latest [watch]. Both, since one may be let in while the other is refused.
  bool get answeredByServer => _openAnswered && _recentAnswered;
  bool _openAnswered = false;
  bool _recentAnswered = false;

  /// The rows not ticked, and the rows ticked in the last [boughtWindow].
  Stream<List<UnifiedShoppingItem>> watch() {
    late final StreamController<List<UnifiedShoppingItem>> controller;
    final open = <String, UnifiedShoppingItem>{};
    final recent = <String, UnifiedShoppingItem>{};
    var heardOpen = false;
    var heardRecent = false;
    QuerySnapshot<Map<String, dynamic>>? lastOpen;
    QuerySnapshot<Map<String, dynamic>>? lastRecent;
    final subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];

    void emit() {
      if (!heardOpen || !heardRecent) return;
      final merged = {...recent, ...open};
      _stored
        ..clear()
        ..addAll(merged);
      controller.add(List.unmodifiable(merged.values));
    }

    Map<String, UnifiedShoppingItem> read(
      QuerySnapshot<Map<String, dynamic>> snap,
    ) => {
      for (final doc in snap.docs)
        doc.id: UnifiedShoppingItem.fromFirestore({
          ...doc.data(),
          'id': doc.id,
        }),
    };

    controller = StreamController<List<UnifiedShoppingItem>>(
      onListen: () {
        _openAnswered = false;
        _recentAnswered = false;
        final queries = listQueries(clock.now());
        subs
          ..add(
            queries.open.snapshots(includeMetadataChanges: true).listen((snap) {
              if (!snap.metadata.isFromCache) _openAnswered = true;
              final before = lastOpen;
              lastOpen = snap;
              if (before != null && sameRows(before, snap)) return;
              open
                ..clear()
                ..addAll(read(snap));
              heardOpen = true;
              emit();
            }, onError: controller.addError),
          )
          ..add(
            queries.recent.snapshots(includeMetadataChanges: true).listen((
              snap,
            ) {
              if (!snap.metadata.isFromCache) _recentAnswered = true;
              final before = lastRecent;
              lastRecent = snap;
              if (before != null && sameRows(before, snap)) return;
              recent
                ..clear()
                ..addAll({
                  for (final e in read(snap).entries)
                    if (e.value.bought) e.key: e.value,
                });
              heardRecent = true;
              emit();
            }, onError: controller.addError),
          );
      },
      onCancel: () async {
        for (final sub in subs) {
          await sub.cancel();
        }
        subs.clear();
      },
    );
    return controller.stream;
  }

  /// The signed-in account, or a refusal: every write names its writer.
  Future<String> _writer(String operation) async {
    final uid = _currentUserId();
    if (uid == null) {
      logPermissionCheck(
        userId: 'anonymous',
        resource: _resource,
        operation: operation,
        granted: false,
        details: 'not signed in',
        auditRepository: _auditRepository,
      );
      throw PermissionDeniedException('Not signed in', operation: operation);
    }
    return uid;
  }

  void _noteRefused(Object e, String userId, String operation) {
    if (e is FirebaseException && e.code == 'permission-denied') {
      logPermissionCheck(
        userId: userId,
        resource: _resource,
        operation: operation,
        granted: false,
        details: 'refused by the server',
        auditRepository: _auditRepository,
      );
    }
  }

  Future<void> add(UnifiedShoppingItem item) => addBatch([item]);

  Future<void> addBatch(List<UnifiedShoppingItem> items) async {
    if (items.isEmpty) return;
    final writer = await _writer('add');
    try {
      final batch = _firestore.batch();
      final now = clock.now();
      for (final item in items) {
        batch.set(
          _rows.doc(item.id),
          HouseholdListRowPayload.added(
            _stored.containsKey(item.id) ? item : _asNewRow(item, writer),
            writer: writer,
            writerName: _currentUserDisplayName(),
            exists: _stored.containsKey(item.id),
            now: now,
          ),
        );
      }
      await awaitOrLeaveQueued(batch.commit(), what: 'household list add');
    } catch (e) {
      _noteRefused(e, writer, 'add');
      rethrow;
    }
  }

  /// Ångra after a delete writes a row that other members may have ticked or
  /// edited. `firestore.rules` refuses another person's uid as buyer or last
  /// editor on a new row, so those stamps go; the row stays ticked.
  UnifiedShoppingItem _asNewRow(UnifiedShoppingItem item, String writer) =>
      HouseholdListRowPayload.withFields(item, {
        if (item.purchasedByUserId != writer) ...{
          'purchasedByUserId': null,
          'purchasedByDisplayName': null,
        },
        if (item.lastModifiedByUserId != writer) ...{
          'lastModifiedByUserId': null,
          'lastModifiedByDisplayName': null,
          'lastModifiedAt': null,
        },
      });

  /// An edit or a tick. A tick of a row the server holds unticked goes as a
  /// transaction when the phone is online ([tookTick] then says whether this
  /// phone's tick was the one that counted).
  Future<void> update(
    UnifiedShoppingItem item, {
    UnifiedShoppingItem? before,
  }) async {
    final writer = await _writer('update');
    final change = HouseholdListRowPayload.changed(
      item,
      writer: writer,
      writerName: _currentUserDisplayName(),
      stored: _stored[item.id],
      before: before,
      now: clock.now(),
    );
    try {
      if (change.ticking) {
        await _tick(item.id, change.payload);
        return;
      }
      await awaitOrLeaveQueued(
        _rows.doc(item.id).set(change.payload),
        what: 'household list update ${item.id}',
      );
    } catch (e) {
      _noteRefused(e, writer, 'update');
      rethrow;
    }
  }

  Future<void> _tick(String id, Map<String, dynamic> payload) async {
    _lostTicks.remove(id);
    try {
      final ticked = await runTransactionWithNativeErrors<bool>(_firestore, (
        tx,
      ) async {
        final snap = await tx.get(_rows.doc(id));
        final data = snap.data();
        if (data == null || data['bought'] == true) return false;
        tx.set(_rows.doc(id), payload);
        return true;
      });
      if (!ticked) _lostTicks.add(id);
    } on FirebaseException catch (e) {
      // No connection: the tick waits in Firestore's queue like any other
      // write, and this phone counts it as its own. Two phones ticking the
      // same row offline can both fill the pantry (accepted, del 4).
      if (e.code != 'unavailable') rethrow;
      await awaitOrLeaveQueued(
        _rows.doc(id).set(payload),
        what: 'household list tick $id',
      );
    }
  }

  /// False when another member's tick of [itemId] reached the server before
  /// this phone's, so the pantry is already filled for it.
  bool tookTick(String itemId) => !_lostTicks.contains(itemId);

  /// Several rows in one write: "Avmarkera alla" and Ångra.
  Future<void> updateBatch(List<UnifiedShoppingItem> items) async {
    if (items.isEmpty) return;
    final writer = await _writer('update');
    try {
      final batch = _firestore.batch();
      final now = clock.now();
      for (final item in items) {
        batch.set(
          _rows.doc(item.id),
          HouseholdListRowPayload.changed(
            item,
            writer: writer,
            writerName: _currentUserDisplayName(),
            stored: _stored[item.id],
            now: now,
          ).payload,
        );
      }
      await awaitOrLeaveQueued(batch.commit(), what: 'household list update');
    } catch (e) {
      _noteRefused(e, writer, 'update');
      rethrow;
    }
  }

  Future<void> remove(String itemId) => removeBatch([itemId]);

  Future<void> removeBatch(List<String> itemIds) async {
    if (itemIds.isEmpty) return;
    final writer = await _writer('delete');
    try {
      final batch = _firestore.batch();
      for (final id in itemIds) {
        batch.delete(_rows.doc(id));
      }
      await awaitOrLeaveQueued(batch.commit(), what: 'household list delete');
    } catch (e) {
      _noteRefused(e, writer, 'delete');
      rethrow;
    }
  }

  /// A week's sync: [add] are new rows, written whole; [update] are rows it
  /// wrote before and nobody changed, of which only its own fields are
  /// written; [remove] are such rows it takes off, deleted only while the
  /// last snapshot shows them unticked.
  ///
  /// Each row is its own write, not one batch: a row the rules refuse (another
  /// phone created it first, or a member deleted it meanwhile) is logged and
  /// the rest of the week's rows still land. Any other failure is rethrown.
  Future<void> writeSync({
    required List<UnifiedShoppingItem> add,
    required List<UnifiedShoppingItem> update,
    required List<UnifiedShoppingItem> remove,
  }) async {
    final writer = await _writer('sync');
    final writes = <Future<void>>[
      for (final item in add)
        _rows
            .doc(item.id)
            .set(
              _stored.containsKey(item.id)
                  ? HouseholdListRowPayload.generated(item)
                  : HouseholdListRowPayload.added(
                      item,
                      writer: writer,
                      writerName: _currentUserDisplayName(),
                      exists: false,
                      now: clock.now(),
                    ),
              SetOptions(merge: _stored.containsKey(item.id)),
            ),
      for (final item in update)
        _rows
            .doc(item.id)
            .set(
              HouseholdListRowPayload.generated(item),
              SetOptions(merge: true),
            ),
      for (final item in remove)
        if (!(_stored[item.id]?.bought ?? true)) _rows.doc(item.id).delete(),
    ];
    Object? failure;
    await Future.wait(
      writes.map((write) async {
        try {
          await awaitOrLeaveQueued(write, what: 'household list sync row');
        } on FirebaseException catch (e) {
          _noteRefused(e, writer, 'sync');
          if (e.code == 'permission-denied') {
            AppLogger.warning('Household list sync row refused: $e');
            return;
          }
          failure ??= e;
        } catch (e) {
          failure ??= e;
        }
      }),
    );
    final error = failure;
    if (error != null) {
      AppLogger.error('Household list sync failed: $error');
      throw error;
    }
  }

  bool holds(String itemId) => _stored.containsKey(itemId);
}
