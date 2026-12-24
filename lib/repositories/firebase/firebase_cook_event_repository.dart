import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/cook_event.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/invited_mine_write.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';

/// Firebase implementation of the per-user cook-event log (BUT-838).
///
/// ## Schema
///
/// ```text
/// recipe_cook_events/{userId}/events/{eventId}
///   recipeId: string     — the cooked recipe's id (non-empty)
///   cookedAt: timestamp  — client cook time (clock.now() at the tap)
/// ```
///
/// The BUT-838 ticket writes the path as `recipe_cook_events/{userId}/{eventId}`,
/// which is not expressible in Firestore (paths alternate collection/document);
/// events therefore live in an `events` subcollection under the per-user
/// document. The `recipe_cook_events/{userId}` document itself is never
/// written — it exists only as a path segment, which is fine for direct
/// subcollection queries (and the rules key owner access off that segment).
///
/// Events are created atomically with the recipe's
/// `core.cookCount` bump (one WriteBatch). The `countSince`
/// aggregate needs only the automatic single-field index on `cookedAt`
/// (single range constraint, no orderBy/composite) — nothing was added to
/// firestore.indexes.json.
///
/// Deliberately NOT using `UserScopedFirebaseRepository` (the layer rule's
/// default for user-scoped data): the ticket pins the top-level
/// `recipe_cook_events/{userId}/events` tree so the GDPR cascade and rules
/// block address it directly; the mixin would route to `/users/{uid}/...`.
class FirebaseCookEventRepository extends BaseFirebaseRepository<CookEvent>
    implements CookEventRepository {
  /// Concrete recipe repository — owns the `core.cookCount` field shape, so
  /// the atomic increment is delegated to its batch-additive helper instead
  /// of duplicating the update map here.
  final FirebaseRecipeRepository _recipeRepository;

  FirebaseCookEventRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
    required FirebaseRecipeRepository recipeRepository,
  }) : _recipeRepository = recipeRepository;

  @override
  String get collectionName => FirestoreCollections.recipeCookEvents;

  /// `recipe_cook_events/{userId}/events` for an explicit user.
  CollectionReference<Map<String, dynamic>> eventsCollectionForUser(
    String userId,
  ) => firestore
      .collection(FirestoreCollections.recipeCookEvents)
      .doc(userId)
      .collection(FirestoreCollections.recipeCookEventEntries);

  @override
  CollectionReference<Map<String, dynamic>> getCollectionRef() =>
      eventsCollectionForUser(requireCurrentUserId());

  @override
  CookEvent fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      CookEvent.fromFirestore(doc);

  @override
  Map<String, dynamic> toFirestore(CookEvent entity) => entity.toFirestore();

  @override
  String getId(CookEvent entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(String userId, CookEvent entity) async {
    return entity.userId == userId;
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    CookEvent? entity,
  ) async {
    // Collection routing already scopes reads to the caller's own events;
    // the entity check defends against a doc fetched via a foreign ref.
    return entity == null || entity.userId == userId;
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    CookEvent entity,
  ) async {
    return userId == currentUserId;
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    // Owner-only: routing scopes deletes to the caller's own subcollection.
    return currentUserId == userId;
  }

  String? _lastLoggedEventId;

  @override
  String? get lastLoggedEventId => _lastLoggedEventId;

  @override
  Future<CookEventReceipt?> logCookEvent(
    String recipeId,
    DateTime cookedAt, {
    List<String> attendeeMemberIds = const [],
    String? invitedCopyId,
    bool ownsRecipe = true,
  }) async {
    if (recipeId.isEmpty) return null;

    final userId = currentUserId;
    if (userId == null) {
      AppLogger.warning('logCookEvent: no authenticated user, skipping');
      return null;
    }

    try {
      final eventRef = eventsCollectionForUser(userId).doc();
      final event = CookEvent(
        id: eventRef.id,
        userId: userId,
        recipeId: recipeId,
        cookedAt: cookedAt,
        attendeeMemberIds: attendeeMemberIds,
      );

      final canCreate = await validateCreatePermission(userId, event);
      logPermissionCheck(
        userId: userId,
        resource: '$collectionName/${eventRef.id}',
        operation: 'logCookEvent',
        granted: canCreate,
        auditRepository: auditRepository,
      );
      if (!canCreate) return null;

      // One batch: event doc + counter bump. Either both land or neither, so
      // the event log and the count can never drift.
      final batch = firestore.batch();
      batch.set(eventRef, toFirestore(event));
      if (invitedCopyId == null) {
        if (ownsRecipe) {
          _recipeRepository.addIncrementCookCountToBatch(
            batch,
            userId,
            recipeId,
            cookedAt,
          );
        }
      } else {
        batch.update(
          InvitedMineWrite.copyOf(firestore, userId, invitedCopyId),
          InvitedMineWrite.cooked(lastCookedAt: cookedAt),
        );
      }
      await batch.commit();
      _lastLoggedEventId = eventRef.id;

      AppLogger.info('Cook event logged: $recipeId at $cookedAt');
      return CookEventReceipt(
        eventId: eventRef.id,
        recipeId: recipeId,
        cookedAt: cookedAt,
      );
    } catch (e, stackTrace) {
      AppLogger.error('Failed to log cook event for $recipeId: $e', stackTrace);
      return null;
    }
  }

  @override
  Future<CookUndoOutcome> undoCookEvent(
    String eventId,
    String recipeId, {
    DateTime? previousLastCookedAt,
    String? invitedCopyId,
  }) async {
    if (eventId.isEmpty || recipeId.isEmpty) return CookUndoOutcome.failed;
    final userId = currentUserId;
    if (userId == null) {
      AppLogger.warning('undoCookEvent: no authenticated user, skipping');
      return CookUndoOutcome.failed;
    }

    try {
      final eventRef = eventsCollectionForUser(userId).doc(eventId);
      final recipeRef = invitedCopyId == null
          ? _recipeRepository.getCollectionForUser(userId).doc(recipeId)
          : InvitedMineWrite.copyOf(firestore, userId, invitedCopyId);
      final reads = await Future.wait([eventRef.get(), recipeRef.get()]);
      final eventSnap = reads[0];
      final recipeSnap = reads[1];

      if (!eventSnap.exists) {
        _forgetLoggedEvent(eventId);
        return CookUndoOutcome.alreadyGone;
      }
      final event = fromFirestore(eventSnap);

      final canDelete =
          await validateDeletePermission(userId, eventId) &&
          event.recipeId == recipeId;
      logPermissionCheck(
        userId: userId,
        resource: '$collectionName/$eventId',
        operation: 'undoCookEvent',
        granted: canDelete,
        auditRepository: auditRepository,
      );
      if (!canDelete) return CookUndoOutcome.denied;

      final batch = firestore.batch();
      batch.delete(eventRef);
      final counted = recipeSnap
          .data()?[invitedCopyId == null ? 'core' : 'mine'];
      final count = counted is Map ? counted['cookCount'] : null;
      // The rules refuse a decrement from 0 or a legacy null, so then the
      // event goes alone.
      if (recipeSnap.exists && count is int && count >= 1) {
        final shown = counted is Map ? counted['lastCookedAt'] : null;
        final stillThisCook =
            shown is Timestamp &&
            shown.toDate().microsecondsSinceEpoch ==
                event.cookedAt.microsecondsSinceEpoch;
        final previous = previousLastCookedAt;
        final restore =
            stillThisCook &&
            (previous == null || !previous.isAfter(event.cookedAt));
        if (invitedCopyId == null) {
          _recipeRepository.addDecrementCookCountToBatch(
            batch,
            userId,
            recipeId,
            undoneEventId: eventId,
            updatedAt: clock.now(),
            restoreLastCookedAt: restore,
            previousLastCookedAt: previous,
          );
        } else {
          batch.update(
            recipeRef,
            InvitedMineWrite.uncooked(
              lastCookedAt: previous,
              restoreLastCookedAt: restore,
            ),
          );
        }
      }
      await batch.commit();
      _forgetLoggedEvent(eventId);

      AppLogger.info('Cook event undone: $recipeId');
      return CookUndoOutcome.undone;
    } catch (e, stackTrace) {
      AppLogger.error(
        'Failed to undo cook event for $recipeId: $e',
        stackTrace,
      );
      return CookUndoOutcome.failed;
    }
  }

  void _forgetLoggedEvent(String eventId) {
    if (_lastLoggedEventId == eventId) _lastLoggedEventId = null;
  }

  @override
  Future<bool> updateCookEventDetails(
    String eventId, {
    int? rating,
    String? note,
    String? snapId,
    String? ownRecipeId,
  }) async {
    final userId = currentUserId;
    if (userId == null || eventId.isEmpty) return false;
    if (rating != null && (rating < 1 || rating > 5)) return false;
    // A long note is cut, not refused, so it cannot cost the rating sent with
    // it. The rules count UTF-16 code units, so cut in that unit and never
    // inside a surrogate pair.
    var trimmedNote = note?.trim();
    if (trimmedNote != null && trimmedNote.length > CookEvent.maxNoteLength) {
      var end = CookEvent.maxNoteLength;
      final last = trimmedNote.codeUnitAt(end - 1);
      if (last >= 0xD800 && last <= 0xDBFF) end--;
      trimmedNote = trimmedNote.substring(0, end);
    }

    final fields = <String, dynamic>{
      'rating': ?rating,
      if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
      if (snapId != null && snapId.isNotEmpty) 'snapId': snapId,
    };
    if (fields.isEmpty) return true;

    final eventRef = eventsCollectionForUser(userId).doc(eventId);
    try {
      if (rating != null && ownRecipeId != null && ownRecipeId.isNotEmpty) {
        final batch = firestore.batch()..update(eventRef, fields);
        _recipeRepository.addOwnLatestStarsToBatch(
          batch,
          userId,
          ownRecipeId,
          rating,
        );
        try {
          await batch.commit();
          return true;
        } catch (e) {
          AppLogger.warning(
            'Stars not saved on recipe $ownRecipeId, saving the event alone: $e',
          );
        }
      }
      await eventRef.update(fields);
      return true;
    } catch (e, stackTrace) {
      AppLogger.error('Failed to update cook event $eventId: $e', stackTrace);
      return false;
    }
  }

  @override
  Future<List<CookEvent>> fetchRecent({
    int limit = 30,
    DateTime? before,
  }) async {
    final userId = requireCurrentUserId();
    Query<Map<String, dynamic>> query = eventsCollectionForUser(
      userId,
    ).orderBy('cookedAt', descending: true);
    if (before != null) {
      query = query.startAfter([Timestamp.fromDate(before)]);
    }
    final snapshot = await query.limit(limit).get();
    return snapshot.docs.map(fromFirestore).toList();
  }

  /// Self-only gate shared by every per-user read: audit-logs the check,
  /// then throws unless the signed-in user IS [userId]. Centralized so the
  /// audit row and the exception can never drift apart between methods.
  Future<void> _requireSelf(String userId, String operation) async {
    final requesterId = requireCurrentUserId();
    final granted = requesterId == userId;
    logPermissionCheck(
      userId: requesterId,
      resource: '$collectionName/$userId',
      operation: operation,
      granted: granted,
      auditRepository: auditRepository,
    );
    if (!granted) {
      throw PermissionDeniedException(
        'User $requesterId cannot $operation on cook events of $userId',
        resource: collectionName,
        operation: operation,
        userId: requesterId,
      );
    }
  }

  @override
  Future<List<String>> recentAttendeeMemberIds(
    String userId, {
    int scanLimit = 20,
  }) async {
    await _requireSelf(userId, 'recentAttendeeMemberIds');

    // No server-side "has attendees" filter exists (the field is absent on
    // most events), so scan a small newest-first window and return the first
    // event that recorded attendance. Rides the automatic single-field index
    // on cookedAt — no composite.
    final snapshot = await eventsCollectionForUser(
      userId,
    ).orderBy('cookedAt', descending: true).limit(scanLimit).get();

    for (final doc in snapshot.docs) {
      final event = fromFirestore(doc);
      if (event.attendeeMemberIds.isNotEmpty) {
        return List<String>.from(event.attendeeMemberIds);
      }
    }
    return const <String>[];
  }

  @override
  Future<int> countSince(String userId, DateTime since) async {
    await _requireSelf(userId, 'countSince');

    // Server-side aggregate — counts without downloading documents. The
    // single range constraint rides Firestore's automatic single-field
    // index on cookedAt; no composite index required.
    final snapshot = await eventsCollectionForUser(userId)
        .where('cookedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
        .count()
        .get();
    return snapshot.count ?? 0;
  }

  @override
  Future<List<Map<String, dynamic>>> exportCookEventsByUser(
    String userId, {
    int? limit,
  }) async {
    // GDPR Article 15/20: caller must be exporting their own events.
    await _requireSelf(userId, 'exportCookEventsByUser');

    // Newest-first so a truncated export keeps the most recent events
    // (deterministic; rides the automatic single-field index).
    Query<Map<String, dynamic>> query = eventsCollectionForUser(
      userId,
    ).orderBy('cookedAt', descending: true);
    if (limit != null) query = query.limit(limit);
    final snapshot = await query.get();

    return snapshot.docs
        .map((doc) => <String, dynamic>{'id': doc.id, 'data': doc.data()})
        .toList();
  }
}
