import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/week_meal_box_takes.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/next_week_mark_write.dart';
import 'package:butlery/repositories/interfaces/fresh_week_reader.dart';
import 'package:butlery/repositories/interfaces/next_week_mark_store.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/firebase/firestore_batch_utils.dart';

/// Firebase implementation of [WeeklyMenuPlanRepository].
///
/// Top-level collection (one doc per user per ISO week). Doc ID is
/// `{userId}_{YYYY}-W{WW}` so generation re-runs upsert into the same
/// document instead of creating duplicates.
///
/// A list of a person's weeks filters on `userId`: `firestore.rules` checks
/// a list against the stored owner, and refuses a doc-ID range (BUT-2581).
class FirebaseWeeklyMenuPlanRepository
    extends BaseFirebaseRepository<WeeklyMenuPlan>
    with SavesWithNextWeekMarks
    implements
        WeeklyMenuPlanRepository,
        FreshWeekReader,
        OwnUpcomingWeeksReader {
  FirebaseWeeklyMenuPlanRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
    MealBoxHouseholdLookup? mealBoxHousehold,
  }) : _boxTakes = WeekMealBoxTakes(mealBoxHousehold);

  /// Where the week's lunch takes go, read at save time.
  final WeekMealBoxTakes _boxTakes;

  @override
  String get collectionName => FirestoreCollections.weeklyMenuPlans;

  @override
  WeeklyMenuPlan fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      WeeklyMenuPlan.fromMap(doc.id, doc.data()!);

  @override
  Map<String, dynamic> toFirestore(WeeklyMenuPlan entity) =>
      entity.toFirestore();

  @override
  String getId(WeeklyMenuPlan entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(
    String userId,
    WeeklyMenuPlan entity,
  ) async {
    return entity.userId == userId;
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    WeeklyMenuPlan? entity,
  ) async {
    // Doc ID prefix is the owning userId — match it.
    return resourceId.startsWith('${userId}_');
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    WeeklyMenuPlan entity,
  ) async {
    return entity.userId == userId && resourceId.startsWith('${userId}_');
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    return resourceId.startsWith('${userId}_');
  }

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final docId = IsoWeekUtils.weekIdFor(userId, weekStart);
    // Cache-first so a previously-viewed week resolves instantly offline. A
    // never-cached week falls back to the server.
    //
    // `acceptCachedAbsence` because an empty week has no document, so without it
    // "this week is empty" and "I could not reach the server" arrive as the same
    // throw, and BUT-1939's refusal blocks planning a fresh week offline
    // (BUT-1961). The flag only applies once the server read has already failed.
    //
    // This is NOT a display-only read: `WeeklyMenuPlanService._loadPlanForWrite`
    // and `copyWeek` reach it from write paths, and a `null` there becomes an
    // empty plan that `save()` writes back with `set()`. So a stale absence lets
    // a write build on "empty". What bounds it is `firestore.rules`' update
    // limb, which refuses a changed `createdAt` — the server keeps whatever
    // another device wrote, and the user loses their own local edit instead.
    // That trade is recorded in `docs/architecture/ACCEPTED_DEVIATIONS.md`.
    final snapshot = await getDocCacheFirst(
      collection.doc(docId),
      acceptCachedAbsence: true,
    );
    if (!snapshot.exists) return null;
    return fromFirestore(snapshot);
  }

  @override
  Future<FreshWeek> fetchFreshWeek({
    required String userId,
    required DateTime weekStart,
    bool copyOnly = false,
  }) async {
    final actorId = requireCurrentUserId();
    final docId = IsoWeekUtils.weekIdFor(userId, weekStart);
    if (!await validateReadPermission(actorId, docId, null)) {
      logPermissionCheck(
        userId: actorId,
        resource: '$collectionName/user:$userId',
        operation: 'fetchFreshWeek',
        granted: false,
        details: 'week ${IsoWeekUtils.weekKeyOf(weekStart)}',
        auditRepository: auditRepository,
      );
      throw PermissionDeniedException(
        'Week read denied',
        resource: collectionName,
        operation: 'read',
      );
    }
    final snapshot = await collection
        .doc(docId)
        .get(
          GetOptions(source: copyOnly ? Source.cache : Source.serverAndCache),
        );
    return (
      week: snapshot.exists ? fromFirestore(snapshot) : null,
      fromServer: !copyOnly && !snapshot.metadata.isFromCache,
    );
  }

  @override
  Future<void> saveWithNextWeekMarks(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
    Map<String, DateTime?> marks,
  ) async {
    // Deterministic upsert on `{uid}_{ISO week}`.
    //
    // Resolved BEFORE the gate, not inside the refusal branch: it is the only
    // client-side authentication assertion on this path, and throwing it from
    // inside the branch would lose the very refusal row this method keeps.
    final actorId = requireCurrentUserId();
    final canWrite = await validateUpdatePermission(plan.userId, plan.id, plan);
    if (!canWrite) {
      // Audit only the REFUSAL. Each granted save wrote a plan document plus
      // an audit document — two writes where one would do. GDPR Art. 30 does
      // not ask for the audit row — it is a
      // register of processing categories and purposes, not an access log
      // (checked 2026-08-29). What remains is the accountability value of
      // being able to show refusals. Malin's call, BUT-1981.
      logPermissionCheck(
        // The AUTHENTICATED actor — `plan.userId` is the CLAIMED owner. An
        // `audit_logs` create whose uid does not match the caller is refused
        // by the rules, so naming the claim here would lose the row.
        userId: actorId,
        resource: '$collectionName/user:${plan.userId}',
        operation: 'save',
        granted: false,
        details: 'week ${IsoWeekUtils.weekKeyOf(plan.weekStartDate)}',
        auditRepository: auditRepository,
      );
      // Was `return`, which is why a refused save reached the user as silence
      // (BUT-1962).
      throw PermissionDeniedException(
        'Weekly menu plan save denied',
        resource: collectionName,
        operation: 'save',
        userId: plan.userId,
      );
    }
    final boxWrites = await _boxTakes.resolve(
      firestore: firestore,
      readCacheFirst: getDocCacheFirst,
      actorId: actorId,
      ownerId: plan.userId,
      weekHouseholdId: null,
      takes: takes,
    );
    try {
      if (boxWrites.isEmpty && marks.isEmpty) {
        await collection.doc(plan.id).set(toFirestore(plan));
      } else {
        // One batch: the week's rule decides the takes as well, also when a
        // queued save is refused late, and offline both wait in one write.
        final batch = firestore.batch()
          ..set(collection.doc(plan.id), toFirestore(plan));
        for (final write in boxWrites) {
          batch.set(write.ref, write.data, SetOptions(merge: true));
        }
        NextWeekMarkWrite.addTo(batch, firestore, actorId, marks);
        await batch.commit();
      }
    } on FirebaseException catch (e) {
      // Only a mark updates a document that has to exist.
      if (e.code == 'not-found' && marks.isNotEmpty) {
        return saveWithMealBoxTakes(plan, takes);
      }
      if (e.code != 'permission-denied') rethrow;
      final stored = await _storedAfterRefusal(plan);
      // A resent write the server already applied is refused because its
      // revId is now the stored one; the save landed, so nothing is wrong.
      if (stored != null &&
          stored.revId != null &&
          stored.revId == plan.revId) {
        return;
      }
      if (stored == null || !_weekMovedOn(stored, plan)) {
        // The week is not what was refused, or not it alone: a recipe the
        // rules no longer accept a write to must not hold the week back.
        if (marks.isNotEmpty) return saveWithMealBoxTakes(plan, takes);
        rethrow;
      }
      throw WeekPlanConflictException(stored, originalError: e);
    }
  }

  /// BUT-2215: the stored week after a refused save, from one server read.
  /// Null when the read fails or the week is absent, so the refusal keeps its
  /// own meaning.
  Future<WeeklyMenuPlan?> _storedAfterRefusal(WeeklyMenuPlan plan) async {
    final DocumentSnapshot<Map<String, dynamic>> snapshot;
    try {
      snapshot = await collection
          .doc(plan.id)
          .get(const GetOptions(source: Source.server));
    } catch (e) {
      AppLogger.warning('Could not read the week after a refused save: $e');
      return null;
    }
    if (!snapshot.exists) return null;
    return fromFirestore(snapshot);
  }

  /// The week has moved on when the stored `revId` is not the one [plan] was
  /// built on (`plan.baseRevId`), or when the stored `createdAt` differs — a
  /// plan started from an empty week over a week that exists (BUT-1961).
  bool _weekMovedOn(WeeklyMenuPlan stored, WeeklyMenuPlan plan) =>
      stored.revId != plan.baseRevId ||
      !stored.createdAt.isAtSameMomentAs(plan.createdAt);

  @override
  Future<int> deleteAllByUser(String userId) async {
    final snapshot = await _ownWeeks(userId);

    if (snapshot.docs.isEmpty) return 0;

    await batchDeleteDocs(firestore, snapshot.docs);
    AppLogger.info(
      'Deleted ${snapshot.docs.length} weekly menu plans for user ${userId.maskedUserId}',
    );
    return snapshot.docs.length;
  }

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async {
    final snapshot = await _ownWeeks(userId);

    // BUT-893: logged once at the user level, not per plan — the cascade is
    // naturally one-per-user, so a row per document would say the same thing
    // N times.
    logPermissionCheck(
      userId: requireCurrentUserId(),
      resource: '$collectionName/user:$userId',
      operation: 'removeRecipeFromAllPlans',
      granted: true,
      auditRepository: auditRepository,
    );

    if (snapshot.docs.isEmpty) return 0;

    var changed = 0;
    for (final doc in snapshot.docs) {
      if (await _scrubRecipe(doc.reference, fromFirestore(doc), recipeId)) {
        changed++;
      }
    }
    if (changed == 0) return 0;

    AppLogger.info(
      'Scrubbed recipe $recipeId from $changed weekly plan(s) for ${userId.maskedUserId}',
    );
    return changed;
  }

  /// BUT-2215: how often [_scrubRecipe] re-reads a week whose save was refused
  /// because the week changed after it was read.
  static const int _scrubAttempts = 3;

  /// Removes [recipeId] from one week, as a new revision built on the copy
  /// that was read (`firestore.rules` refuses any other). Returns whether the
  /// week held the recipe.
  ///
  /// A partial update (only `entries`, `lunchboxes`, `variants`, `updatedAt`
  /// and the lineage fields), so a field another writer added outside them is kept.
  /// A lunchbox whose stored dish is [recipeId] goes too (BUT-2486), and so
  /// do the chosen alternatives of each removed dish (BUT-2483), which would
  /// otherwise hold rows of the week's variant cap. When the week changed
  /// between the read and the write the update is refused; it is then read
  /// again from the server and retried, up to [_scrubAttempts] times in all.
  /// After that the refusal is thrown: the recipe itself is already deleted
  /// by then, and the caller logs the failed scrub (BUT-893).
  Future<bool> _scrubRecipe(
    DocumentReference<Map<String, dynamic>> ref,
    WeeklyMenuPlan read,
    String recipeId,
  ) async {
    var plan = read;
    for (var attempt = 1; ; attempt++) {
      final kept = plan.entries.where((e) => e.recipeId != recipeId).toList();
      final scrubbed = plan
          .copyWith(entries: kept)
          .withoutLunchboxesOf(recipeId);
      if (kept.length == plan.entries.length &&
          scrubbed.lunchboxes.length == plan.lunchboxes.length) {
        return false;
      }
      // Run through toFirestore so the entries match the on-disk shape
      // (timestamps, sentinels, etc.).
      final next = scrubbed.nextRevision();
      final asMap = toFirestore(next);
      try {
        await ref.update({
          'entries': asMap['entries'],
          'lunchboxes': asMap['lunchboxes'] ?? FieldValue.delete(),
          'variants': asMap['variants'] ?? FieldValue.delete(),
          // A step only: an unchanged time would say the server alone wrote
          // the week (`OwnWeekBases.onTopOf`), and today's would make an old
          // week the later one when a household's weeks are handed over
          // (`mayWriteOver`).
          'updatedAt': Timestamp.fromDate(
            plan.updatedAt.add(const Duration(milliseconds: 1)),
          ),
          'revId': next.revId,
          'baseRevId': next.baseRevId,
        });
        return true;
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied' || attempt >= _scrubAttempts) {
          rethrow;
        }
        final fresh = await ref.get(const GetOptions(source: Source.server));
        if (!fresh.exists) return false;
        plan = fromFirestore(fresh);
      }
    }
  }

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async {
    final snapshot = await _ownWeeks(userId, limit: maxDocuments);
    return snapshot.docs
        .map((doc) => <String, dynamic>{'id': doc.id, 'data': doc.data()})
        .toList();
  }

  /// The weeks [userId] owns, for the export and the account and recipe
  /// cleanups. The caller must be [userId]: the ownership assertion guards
  /// against a caller passing another userId.
  Future<QuerySnapshot<Map<String, dynamic>>> _ownWeeks(
    String userId, {
    int? limit,
  }) async {
    await validateOwnership(
      currentUserId: requireCurrentUserId(),
      resourceOwnerId: userId,
      resourceType: collectionName,
    );
    final mine = collection.where('userId', isEqualTo: userId);
    return (limit == null ? mine : mine.limit(limit)).get();
  }

  @override
  Future<List<WeeklyMenuPlan>> fetchOwnUpcomingWeeks({
    required String userId,
    required DateTime fromWeekStart,
    int limit = 12,
  }) async {
    await validateOwnership(
      currentUserId: requireCurrentUserId(),
      resourceOwnerId: userId,
      resourceType: collectionName,
    );

    // One get per week. A missing week costs a read.
    final docs = await Future.wait([
      for (var i = 0; i < limit; i++)
        collection
            .doc(
              IsoWeekUtils.weekIdFor(
                userId,
                DateTime(
                  fromWeekStart.year,
                  fromWeekStart.month,
                  fromWeekStart.day + 7 * i,
                ),
              ),
            )
            .get(),
    ]);
    return [
      for (final doc in docs)
        if (doc.exists) fromFirestore(doc),
    ].where((plan) => plan.entries.isNotEmpty).toList();
  }
}
