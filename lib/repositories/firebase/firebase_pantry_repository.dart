import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/pantry/pantry_previous_version.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';
import 'package:butlery/repositories/firebase/same_rows.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';

/// Firebase implementation of [PantryRepository].
///
/// Note: this repository intentionally does NOT extend
/// [BaseFirebaseRepository]. The [PantryRepository] interface takes an
/// explicit `userId` on every method which conflicts with
/// `Repository<T>.update(T)`'s single-arg signature. The pattern follows
/// `FirebaseUserIngredientRepository`, which has the same shape.
class FirebasePantryRepository
    with ErrorHandlingMixin, PermissionValidationMixin
    implements PantryRepository {
  final FirebaseFirestore _firestore;

  /// Set for a household's pantry; null for the person's own.
  final String? _householdId;

  /// The signed-in account, for the household path's writer check.
  final String? Function()? _currentUserId;
  final FirebaseAuditRepository? _auditRepository;

  FirebasePantryRepository({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _householdId = null,
       _currentUserId = null,
       _auditRepository = null;

  /// The pantry of household [householdId] (del 4), with the same row shape:
  /// every method's `userId` is then the WRITER, which `firestore.rules`
  /// requires in `updatedBy` on every write, an add included.
  ///
  /// Several people write there, so a write names only the signed-in account
  /// as writer, and a refusal leaves an audit row (refusals only: the
  /// pantry's write volume).
  FirebasePantryRepository.household(
    String householdId, {
    required String? Function() currentUserId,
    FirebaseAuditRepository? auditRepository,
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _householdId = householdId,
       _currentUserId = currentUserId,
       _auditRepository = auditRepository;

  String get _householdResource =>
      '${FirestoreCollections.households}/$_householdId/'
      '${FirestoreCollections.householdPantry}';

  /// In a household's pantry, [userId] must be the signed-in account.
  Future<void> _checkWriter(String userId, String operation) async {
    if (_householdId == null) return;
    final currentUserId = _currentUserId?.call();
    try {
      await validateSelfOperation(
        currentUserId: currentUserId,
        targetUserId: userId,
        operation: operation,
      );
    } on PermissionDeniedException {
      _logRefusal(
        currentUserId ?? userId,
        operation,
        'writer is not the caller',
      );
      rethrow;
    }
  }

  void _logRefusal(String userId, String operation, String details) {
    logPermissionCheck(
      userId: userId,
      resource: _householdResource,
      operation: operation,
      granted: false,
      details: details,
      auditRepository: _auditRepository,
    );
  }

  /// A household write the server refused, as an audit row.
  void _noteRefused(Object e, String userId, String operation) {
    if (_householdId != null &&
        e is FirebaseException &&
        e.code == 'permission-denied') {
      _logRefusal(userId, operation, 'refused by the server');
    }
  }

  CollectionReference<Map<String, dynamic>> _col(String userId) {
    final householdId = _householdId;
    if (householdId != null) {
      return _firestore
          .collection(FirestoreCollections.households)
          .doc(householdId)
          .collection(FirestoreCollections.householdPantry);
    }
    return _firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.pantry);
  }

  @override
  Future<String> add(String userId, PantryItem item) async {
    await _checkWriter(userId, 'add');
    try {
      final ref = _col(userId);
      // Let Firestore allocate the ID so repeated adds don't collide.
      final docRef = item.id.isEmpty ? ref.doc() : ref.doc(item.id);
      final toWrite = item.id.isEmpty ? item.copyWith(id: docRef.id) : item;
      await awaitOrLeaveQueued(
        docRef.set({
          ...toWrite.toFirestore(),
          if (_householdId != null) ..._stamp(userId),
        }),
        what: 'pantry add ${docRef.id}',
      );
      AppLogger.info('PantryItem added: ${docRef.id}');
      return docRef.id;
    } catch (e, stack) {
      _noteRefused(e, userId, 'add');
      AppLogger.error('Failed to add pantry item: $e', stack);
      rethrow;
    }
  }

  /// Who changed the row and when; the server sets the time.
  Map<String, Object> _stamp(String userId) => {
    'updatedAt': FieldValue.serverTimestamp(),
    'updatedBy': userId,
  };

  @override
  Future<void> updateFields(
    String userId,
    String itemId,
    Map<String, Object> changes, {
    PantryItem? before,
    bool requireOwnLastChange = false,
  }) async {
    if (changes.isEmpty) return;
    await _checkWriter(userId, 'update');
    // Only the household's pantry has other writers.
    if (requireOwnLastChange && _householdId != null) {
      final ref = _col(userId).doc(itemId);
      // The handler's typed refusal must reach the caller on the web too.
      try {
        await runTransactionWithNativeErrors<void>(_firestore, (tx) async {
          final current = await tx.get(ref);
          final lastBy = current.data()?['updatedBy'];
          if (!current.exists || (lastBy != null && lastBy != userId)) {
            throw const PantryRowChangedByOtherException();
          }
          tx.update(ref, {
            ...changes,
            ..._stamp(userId),
            if (before != null)
              'previous': PantryPreviousVersion.toFirestore(
                before.storedValues(changes.keys),
              ),
          });
        });
      } catch (e) {
        _noteRefused(e, userId, 'restore');
        rethrow;
      }
      return;
    }
    try {
      // Only the changed fields: the whole item used to be written here, so
      // the last device to save won every field.
      await awaitOrLeaveQueued(
        _col(userId).doc(itemId).update({
          ...changes,
          ..._stamp(userId),
          // In the same update, so keeping it costs no write of its own.
          if (before != null)
            'previous': PantryPreviousVersion.toFirestore(
              before.storedValues(changes.keys),
            ),
        }),
        what: 'pantry update $itemId',
      );
      AppLogger.info(
        'PantryItem updated: $itemId (${changes.keys.join(', ')})',
      );
    } catch (e, stack) {
      _noteRefused(e, userId, 'update');
      AppLogger.error('Failed to update pantry item: $e', stack);
      rethrow;
    }
  }

  @override
  Future<void> adjustQuantity(
    String userId,
    String itemId,
    double delta,
  ) async {
    await _checkWriter(userId, 'adjustQuantity');
    try {
      await awaitOrLeaveQueued(
        _col(userId).doc(itemId).update({
          'quantity': FieldValue.increment(delta),
          ..._stamp(userId),
        }),
        what: 'pantry quantity $itemId',
      );
      AppLogger.info('PantryItem quantity adjusted: $itemId');
    } catch (e, stack) {
      _noteRefused(e, userId, 'adjustQuantity');
      AppLogger.error('Failed to adjust pantry quantity: $e', stack);
      rethrow;
    }
  }

  @override
  Future<void> remove(String userId, String itemId) => _commit(
    userId,
    'remove',
    (batch) => batch.delete(_col(userId).doc(itemId)),
  );

  @override
  Future<void> updateRows(
    String userId,
    Map<String, Map<String, Object>> changesById,
  ) async {
    if (changesById.isEmpty) return;
    await _commit(userId, 'update', (batch) {
      for (final MapEntry(:key, :value) in changesById.entries) {
        batch.update(_col(userId).doc(key), {...value, ..._stamp(userId)});
      }
    });
  }

  @override
  Future<List<PantryItem>> removeRows(
    String userId,
    List<PantryItem> items,
  ) async {
    if (items.isEmpty) return const [];
    await _checkWriter(userId, 'remove');
    final removed = <PantryItem>[];
    for (final item in items) {
      final stored = await _col(userId).doc(item.id).get();
      if (!stored.exists) continue;
      final now = PantryItem.fromFirestore(stored);
      final unchanged =
          now.addedAtKnown == item.addedAtKnown &&
          (!item.addedAtKnown || now.addedAt.isAtSameMomentAs(item.addedAt));
      if (unchanged) removed.add(now);
    }
    if (removed.isEmpty) return const [];
    await _commit(userId, 'remove', (batch) {
      for (final item in removed) {
        batch.delete(_col(userId).doc(item.id));
      }
    });
    return removed;
  }

  /// One batch, sent like every other pantry write: left queued when the
  /// server does not answer in time.
  Future<void> _commit(
    String userId,
    String operation,
    void Function(WriteBatch batch) fill,
  ) async {
    await _checkWriter(userId, operation);
    try {
      final batch = _firestore.batch();
      fill(batch);
      await awaitOrLeaveQueued(batch.commit(), what: 'pantry $operation');
      AppLogger.info('Pantry rows written: $operation');
    } catch (e, stack) {
      _noteRefused(e, userId, operation);
      AppLogger.error('Failed to $operation pantry rows: $e', stack);
      rethrow;
    }
  }

  @override
  Future<bool> isHousehold(String userId) async => _householdId != null;

  @override
  Future<void> takeBack(String userId, List<PantryRowChange> rows) async {
    if (rows.isEmpty) return;
    await _checkWriter(userId, 'takeBack');
    final refs = [for (final row in rows) _col(userId).doc(row.itemId)];
    if (_householdId == null) {
      // A read and a batch, since they work offline.
      final stored = [for (final ref in refs) await ref.get()];
      await _commit(userId, 'takeBack', (batch) {
        for (final (i, row) in rows.indexed) {
          _undo(
            row,
            stored[i],
            userId,
            set: (data) => batch.set(refs[i], data),
            update: (data) => batch.update(refs[i], data),
            delete: () => batch.delete(refs[i]),
          );
        }
      });
      return;
    }
    // The handler's typed refusal must reach the caller on the web too.
    try {
      await runTransactionWithNativeErrors<void>(_firestore, (tx) async {
        final stored = [for (final ref in refs) await tx.get(ref)];
        for (final (i, row) in rows.indexed) {
          _undo(
            row,
            stored[i],
            userId,
            set: (data) => tx.set(refs[i], data),
            update: (data) => tx.update(refs[i], data),
            delete: () => tx.delete(refs[i]),
          );
        }
      });
    } catch (e) {
      _noteRefused(e, userId, 'takeBack');
      rethrow;
    }
  }

  void _undo(
    PantryRowChange row,
    DocumentSnapshot<Map<String, dynamic>> stored,
    String userId, {
    required void Function(Map<String, dynamic> data) set,
    required void Function(Map<String, Object> data) update,
    required void Function() delete,
  }) {
    if (row.after == null) {
      if (stored.exists) throw const PantryRowChangedByOtherException();
      final item = row.before!;
      final previous = item.previous;
      set({
        ...item.toFirestore(),
        if (previous != null)
          'previous': {
            'fields': previous.fields,
            'at': Timestamp.fromDate(previous.at),
          },
        ..._stamp(userId),
      });
      return;
    }
    final data = stored.data();
    if (data == null) {
      // An added row that is already gone from the own pantry is undone.
      if (row.before == null && _householdId == null) return;
      throw const PantryRowChangedByOtherException();
    }
    final lastBy = data['updatedBy'];
    if (_householdId != null && lastBy != null && lastBy != userId) {
      throw const PantryRowChangedByOtherException();
    }
    final changes = row.takeBackChanges(
      SerializationUtils.safeDateTime(data, 'addedAt'),
    );
    if (changes == null) {
      delete();
    } else if (changes.isNotEmpty) {
      update({...changes, ..._stamp(userId)});
    }
  }

  @override
  Future<List<PantryItem>> getAll(String userId) async {
    try {
      final snapshot = await _col(userId).get();
      return snapshot.docs.map(PantryItem.fromFirestore).toList();
    } catch (e, stack) {
      AppLogger.error('Failed to get pantry items: $e', stack);
      rethrow;
    }
  }

  /// The number of rows, as one aggregate read.
  Future<int> countAll(String userId) async {
    final snapshot = await _col(userId).count().get();
    return snapshot.count ?? 0;
  }

  @override
  Stream<List<PantryItem>> watchAll(String userId) {
    return _col(userId).snapshots().map(
      (snapshot) => snapshot.docs.map(PantryItem.fromFirestore).toList(),
    );
  }

  /// A snapshot that changes only where the copy came from carries the same
  /// `items` list as the one before, so a reader can tell it apart.
  @override
  Stream<PantrySnapshot> watchAllWithSource(String userId) {
    QuerySnapshot<Map<String, dynamic>>? last;
    var items = const <PantryItem>[];
    return _col(userId).snapshots(includeMetadataChanges: true).map((snapshot) {
      final before = last;
      last = snapshot;
      if (before == null || !sameRows(before, snapshot)) {
        items = snapshot.docs.map(PantryItem.fromFirestore).toList();
      }
      return (items: items, fromCache: snapshot.metadata.isFromCache);
    });
  }

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async {
    // The household's rows are exported by the family export, not here.
    if (_householdId != null) return const [];
    // Ownership is structural — the path is `users/{userId}/pantry/{id}`.
    // Firestore rules enforce that only the authenticated owner can read
    // this subcollection. Caller (data_export_service) confirms the
    // userId matches the auth uid before invoking this method.
    try {
      final snapshot = await _col(userId).limit(maxDocuments).get();
      return snapshot.docs
          .map((doc) => <String, dynamic>{'id': doc.id, 'data': doc.data()})
          .toList();
    } catch (e, stack) {
      AppLogger.error('Failed to export pantry items: $e', stack);
      rethrow;
    }
  }
}
