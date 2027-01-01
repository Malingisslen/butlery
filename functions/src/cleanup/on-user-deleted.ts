/**
 * D1-D5: Cleanup social data when a user account is deleted.
 *
 * Removes:
 * - Reverse friendship documents in other users' friends subcollections
 * - User from group friendUserIds arrays
 * - User from shared content member arrays
 * - Decrements friend counts on remaining users' public profiles
 * - Cleans up friend requests (sent and received)
 *
 * GDPR: Deleted user's personal data (display name, avatar URL) embedded
 * in other users' documents is removed or anonymized.
 */

import * as v1 from "firebase-functions/v1";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { Collections } from "../shared/collections";
import { anonymizeReportsUnlessHeldWithDb } from "../moderation/erasure-hold";
import { isCascadeEventExpired, withTimeout } from "../shared/with-timeout";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { hashUid } from "../shared/hash-uid";
import { cleanUserFromLearnedAliases } from "../account/cascade/learned-aliases";
import {
  eraseCopiedFrom,
  eraseOwnedRecipeInvitations,
  eraseRecipeInviteSeats,
} from "../account/cascade/recipe-invitations";
import { eraseSeatedBy } from "../account/cascade/chat-group-seats";
import { collectFriendIds, eraseFriendships } from "../account/cascade/friendships";
import { scrubIngredientChangeRequestAuthors } from "../account/cascade/ingredient-change-requests";
import { feedbackStoragePrefix } from "../account/cascade/storage";
import { LEGACY_FRIEND_REQUESTS } from "../account/cascade/erasure-sync-steps";
import { cascadeArrayRemove, commitInChunks } from "../shared/batch-update";
import { runLegs } from "../account/cascade/core";
import { deleteRecipeLinks } from "../recipes/recipe-link-store";
import { SHARE_SENDER_FIELDS } from "../social/share-sender";
import {
  stageCascadeAuditEntry,
  writeCascadeAuditEntry,
} from "./cascade-audit-log";
import {
  readResetKillSwitch,
  ResetKillSwitchState,
} from "../shared/reset-kill-switch";

const BATCH_LIMIT = 500;

/**
 * Triggered when a Firebase Auth user is deleted.
 * Cleans up all social references to that user across the database.
 */
export const onUserDeleted = v1
  .region("europe-west1")
  .runWith({ timeoutSeconds: 540, memory: "512MB", failurePolicy: true })
  .auth.user()
  .onDelete(async (user, context) => {
    const userId = user.uid;
    const uidHash = hashUid(userId);
    const db = getFirestore();

    // BUT-2788: bound gen1 `failurePolicy: true` retries so a deterministically
    // failing deletion event cannot retry for up to seven days.
    if (isCascadeEventExpired(context.timestamp)) {
      logCascadeAbandoned("onUserDeleted", context.timestamp);
      return;
    }

    // BUT-2028: a full reset switches this trigger off for its duration.
    // Phase 1 deletes every Auth user, which fires this handler once per
    // account, into collections Phase 2 is concurrently deleting.
    //
    // Read UNCACHED, on every invocation, and fail open if the flag cannot be
    // read so a transient flag-read hiccup does not skip real erasure.
    let killSwitch: ResetKillSwitchState = {
      exists: false,
      active: false,
      expired: false,
    };
    try {
      killSwitch = await readResetKillSwitch(db);
    } catch (err: unknown) {
      v1.logger.error("[onUserDeleted] kill-switch read failed; proceeding", {
        uidHash,
        errCode: (err as { code?: unknown } | undefined)?.code,
      });
    }

    // ERROR rather than info, deliberately. This is a suppressed cleanup, and
    // the flag sticking ON is the failure mode the whole design guards
    // against; a line per skipped account in Cloud Logging is what makes that
    // visible from outside Firestore, which the reset itself wipes.
    if (killSwitch.active) {
      v1.logger.error("[onUserDeleted] SKIPPED — reset kill switch is set", {
        uidHash,
        runId: killSwitch.runId,
        expiresAt: killSwitch.expiresAt,
      });
      return;
    }

    v1.logger.info("User deleted; starting social cleanup.", { uidHash });

    try {
      await withTimeout(
        cleanupUserSocialData(userId),
        8 * 60 * 1000,
        "onUserDeleted"
      );
      v1.logger.info("Social cleanup complete.", { uidHash });
    } catch (error) {
      v1.logger.error("Social cleanup failed; retrying via failurePolicy.", {
        uidHash,
        errCode: (error as { code?: unknown } | null)?.code ?? null,
        errName: error instanceof Error ? error.name : typeof error,
      });
      // Rethrown so gen1 `failurePolicy: true` retries the idempotent cascade,
      // bounded by `isCascadeEventExpired(context.timestamp)` above.
      throw error;
    }
  });

/** Minimal Storage bucket surface used by feedback screenshot erasure. */
export interface FeedbackStorageBucket {
  deleteFiles(options: { prefix: string }): Promise<unknown>;
}

/** Injectable collaborators for tests driving `cleanupUserSocialData`. */
export interface UserSocialCleanupDeps {
  db: Firestore;
  bucket: () => FeedbackStorageBucket;
}

/** Per-step counts returned by the cleanup core so tests can assert effects. */
export interface UserSocialCleanupResult {
  friendsRemoved: number;
  socialRequestsCleaned: number;
  groupMembershipsRemoved: number;
  friendCountsUpdated: number;
  feedbackCleaned: number;
  presenceRowsRemoved: number;
  notificationQueuesPurged: number;
  legacySharedWithScrubbed: number;
  contentGuardSubcollectionsPurged: number;
  shareDisplayNameTombstoned: number;
  reportsAnonymized: number;
  recipeCookEventsPurged: number;
}

/**
 * Testable core for the user-deletion social cascade.
 *
 * The `onUserDeleted` trigger delegates here; exposed for unit and integration
 * tests. Every independent erasure step runs even if an earlier step fails so
 * maximum data is removed on the first attempt; if any step failed, the first
 * error is rethrown at the end so gen1 `failurePolicy: true` retries the
 * idempotent cleanup.
 */
export async function cleanupUserSocialData(
  userId: string,
  deps?: Partial<UserSocialCleanupDeps>
): Promise<UserSocialCleanupResult> {
  const database = deps?.db ?? getFirestore();
  const getBucket = deps?.bucket ?? (() => getStorage().bucket());
  const uidHash = hashUid(userId);

  const results = {
    friendsRemoved: 0,
    socialRequestsCleaned: 0,
    groupMembershipsRemoved: 0,
    friendCountsUpdated: 0,
    feedbackCleaned: 0,
    presenceRowsRemoved: 0,
    notificationQueuesPurged: 0,
    legacySharedWithScrubbed: 0,
    contentGuardSubcollectionsPurged: 0,
    shareDisplayNameTombstoned: 0,
    reportsAnonymized: 0,
    recipeCookEventsPurged: 0,
  };

  let firstError: unknown = null;
  const recordFailure = (stepName: string, err: unknown): void => {
    if (firstError === null) firstError = err;
    v1.logger.error(`[onUserDeleted] step ${stepName} failed`, {
      uidHash,
      errCode: (err as { code?: unknown } | null)?.code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
  };
  const runStep = async <T>(
    stepName: string,
    fn: () => Promise<T>,
    fallback: T
  ): Promise<T> => {
    try {
      return await fn();
    } catch (err) {
      recordFailure(stepName, err);
      return fallback;
    }
  };
  const runBoolStep = async (
    stepName: string,
    fn: () => Promise<boolean>
  ): Promise<void> => {
    try {
      const ok = await fn();
      if (!ok) {
        recordFailure(stepName, new Error(`${stepName} could not be completed`));
      }
    } catch (err) {
      recordFailure(stepName, err);
    }
  };

  // Before the friend documents go: `onFriendRemoved` would otherwise see an
  // ended friendship. The account deletion cascade has already run all three;
  // here they cover an auth user deleted some other way, and try a seat that
  // failed there once more.
  await runBoolStep("recipe_invite_seats", () => eraseRecipeInviteSeats(database, userId));
  await runBoolStep("recipe_invitations_owned", () => eraseOwnedRecipeInvitations(database, userId));
  await runBoolStep("recipe_copied_from", () => eraseCopiedFrom(database, userId));

  // 1. The user in their friends' lists and counts. The account deletion
  // cascade has run both steps; here they finish what failed there and cover
  // an auth user deleted some other way. The seats come first and the
  // friendships only after them: the child check reads the friend rows.
  const friendCleanup = await runStep(
    "friendships",
    async () => {
      const seatsCleared = await eraseSeatedBy(database, userId);
      if (!seatsCleared) {
        recordFailure("chat_group_seats", new Error("chat group seats could not be erased"));
        return { friendsRemoved: 0, friendCountsUpdated: 0, complete: false };
      }
      const res = await eraseFriendships(
        database,
        userId,
        await collectFriendIds(database, userId)
      );
      if (!res.complete) {
        recordFailure("friendships", new Error("friendships could not be erased"));
      }
      return res;
    },
    { friendsRemoved: 0, friendCountsUpdated: 0, complete: false }
  );
  results.friendsRemoved = friendCleanup.friendsRemoved;
  results.friendCountsUpdated = friendCleanup.friendCountsUpdated;

  // 2. Clean up social requests (sent and received) — formerly friend_requests
  results.socialRequestsCleaned =
    (await runStep("social_requests", () => cleanupSocialRequestsWithDb(database, userId), 0)) +
    (await runStep(
      "legacy_friend_requests",
      () => cleanupSocialRequestsWithDb(database, userId, LEGACY_FRIEND_REQUESTS),
      0
    ));

  // 3. Remove from group member arrays
  results.groupMembershipsRemoved = await runStep(
    "group_memberships",
    () => cleanupGroupMembershipsWithDb(database, userId),
    0
  );

  // 5. Clean up feedback submissions and screenshots (always wipes Storage prefix)
  results.feedbackCleaned = await runStep(
    "feedback",
    () => cleanupFeedbackWithDeps(database, getBucket(), userId),
    0
  );

  // 6. GDPR: Remove userId from learned ingredient aliases and admin proposals.
  await runBoolStep("learned_aliases", () => cleanUserFromLearnedAliases(database, userId));
  await runBoolStep("ingredient_change_requests", () =>
    scrubIngredientChangeRequestAuthors(database, userId)
  );

  // 7. Delete public profile and open recipe links
  await runStep(
    "public_profiles",
    async () => {
      await database.collection("public_profiles").doc(userId).delete();
      await writeCascadeAuditEntry(database, {
        subjectUserId: userId,
        targetUid: null,
        operation: "cascade_delete",
        resourceType: "public_profiles",
        resourceId: userId,
      });
    },
    undefined
  );
  await runBoolStep("recipe_links", () =>
    runLegs("recipe_links", userId, [() => deleteRecipeLinks(database, userId)])
  );

  // 8. GDPR (BUT-477): purge per-user presence rows across collaborative surfaces.
  results.presenceRowsRemoved = await runStep(
    "presence_rows",
    () => cleanupPresenceRowsWithDb(database, userId),
    0
  );

  // 9. GDPR (BUT-647 / BUT-645): purge per-user notification queues/streams.
  results.notificationQueuesPurged = await runStep(
    "notification_queues",
    () => cleanupNotificationQueuesWithDb(database, userId),
    0
  );

  // 10. BUT-753: scrub legacy `sharedWith` flat-array entries on `shared_content`.
  results.legacySharedWithScrubbed = await runStep(
    "legacy_shared_with",
    () => cleanupLegacySharedWithArraysWithDb(database, userId, { throwOnChunkFailure: true }),
    0
  );

  // 11. GDPR (BUT-651 / BUT-654): purge moderation content-guard subcollections.
  results.contentGuardSubcollectionsPurged = await runStep(
    "content_guard_subcollections",
    () => cleanupContentGuardSubcollectionsWithDb(database, userId),
    0
  );

  // 12. BUT-466: tombstone denormalised sharer-PII on top-level `shared_content`.
  results.shareDisplayNameTombstoned = await runStep(
    "share_display_name_tombstone",
    () => tombstoneSharedByDisplayNameWithDb(database, userId, { strict: "attempt-all" }),
    0
  );

  // 13. BUT-781 / BUT-2046: anonymize reports where deleted user was reported,
  // unless a legal hold stands.
  results.reportsAnonymized = await runStep(
    "reports_anonymize",
    () => anonymizeReportsUnlessHeldWithDb(database, userId),
    0
  );

  // 14. GDPR (BUT-838): purge per-user recipe cook-event log.
  results.recipeCookEventsPurged = await runStep(
    "recipe_cook_events",
    () => cleanupRecipeCookEventsWithDb(database, userId, { strict: "attempt-all", throwOnError: true }),
    0
  );

  v1.logger.info("Social cleanup step summary", { uidHash, ...results });

  if (firstError !== null) {
    throw firstError;
  }
  return results;
}

// Swedish locale string — matches the app's UI language. Recipient UIs
// will render this in place of the deleted user's name.
const SHARED_BY_DISPLAY_NAME_TOMBSTONE = "[Raderad användare]";

/**
 * Test seam — injected Firestore lets the cascade run against a stub.
 * Idempotency: skip docs already at tombstone (display name) AND null
 * (avatar). Best-effort per chunk: commit failure logs warn + continues.
 */
export async function tombstoneSharedByDisplayNameWithDb(
  database: Firestore,
  userId: string,
  opts: { strict?: boolean | "attempt-all" } = {}
): Promise<number> {
  const snapshots = await Promise.all(SHARE_SENDER_FIELDS.map((field) =>
    database.collection("shared_content").where(field, "==", userId).get()));

  // Pre-filter already-tombstoned docs so the queued count reflects real work.
  const docsToUpdate = snapshots.flatMap((snapshot) => snapshot.docs).filter((doc) => {
    const data = doc.data();
    const displayNameAlreadyTombstoned =
      data.sharedByDisplayName === SHARED_BY_DISPLAY_NAME_TOMBSTONE;
    const avatarAlreadyCleared =
      data.sharedByAvatarUrl === null || data.sharedByAvatarUrl === undefined;
    return !(displayNameAlreadyTombstoned && avatarAlreadyCleared);
  });

  return commitInChunks(
    database,
    docsToUpdate,
    (batch, doc) => {
      batch.update(doc.ref, {
        sharedByDisplayName: SHARED_BY_DISPLAY_NAME_TOMBSTONE,
        sharedByAvatarUrl: null,
      });
      // BUT-886: anonymize cascade — the user's denormalized PII is being
      // scrubbed from shared_content docs THEY authored. Recipients of those
      // shares will see the tombstone in place of the deleted name/avatar.
      // targetUid: null (own-data PII removal across own docs).
      stageCascadeAuditEntry(database, batch, {
        subjectUserId: userId,
        targetUid: null,
        operation: "cascade_anonymize",
        resourceType: "shared_content",
        resourceId: doc.id,
        extra: { fields: ["sharedByDisplayName", "sharedByAvatarUrl"] },
      });
    },
    {
      label: `BUT-466: sharedByDisplayName tombstone for ${hashUid(userId)}`,
      strict: opts.strict,
      // BUT-886: mutate stages update + audit = 2 ops per item.
      opsPerItem: 2,
    }
  );
}

/**
 * BUT-651 / BUT-654: delete the per-user `notificationCounters` and
 * `recentContentHashes` subcollections under `users/{uid}/`.
 *
 * Purges both subcollections independently so one failure does not block the
 * other, then rethrows the first error so `onUserDeleted`'s retry policy
 * retries on transient failures instead of dropping rows silently.
 */
async function cleanupContentGuardSubcollectionsWithDb(
  database: Firestore,
  userId: string
): Promise<number> {
  const userRef = database.collection("users").doc(userId);
  const uidHash = hashUid(userId);
  let firstError: unknown = null;

  async function purge(subcoll: string): Promise<number> {
    try {
      const snap = await userRef.collection(subcoll).get();
      if (snap.empty) return 0;
      const batch = database.batch();
      for (const doc of snap.docs) {
        batch.delete(doc.ref);
        stageCascadeAuditEntry(database, batch, {
          subjectUserId: userId,
          targetUid: null,
          operation: "cascade_delete",
          resourceType: `users/${subcoll}`,
          resourceId: doc.id,
        });
      }
      await batch.commit();
      return snap.size;
    } catch (err) {
      if (firstError === null) firstError = err;
      v1.logger.warn("BUT-651/654: failed to purge content guard subcollection", {
        uidHash,
        subcoll,
        errCode: (err as { code?: unknown } | null)?.code ?? null,
        errName: err instanceof Error ? err.name : typeof err,
      });
      return 0;
    }
  }

  // Independent subcollections — purge concurrently.
  const counts = await Promise.all([
    purge("notificationCounters"),
    purge("recentContentHashes"),
  ]);
  if (firstError !== null) throw firstError;
  return counts.reduce((a, b) => a + b, 0);
}

/**
 * Test seam — accepts an injected Firestore so the BUT-753 cascade can be
 * exercised against a stub without an emulator. Only the `shared_content`
 * top-level collection is scanned; `firestore.rules` has no other
 * collection that historically used a flat `sharedWith` array, so a
 * collectionGroup sweep would just be cost without coverage.
 */
export async function cleanupLegacySharedWithArraysWithDb(
  database: Firestore,
  userId: string,
  opts: { throwOnChunkFailure?: boolean } = {}
): Promise<number> {
  const uidHash = hashUid(userId);
  let firstChunkError: unknown = null;
  const matched = await cascadeArrayRemove(
    database.collection("shared_content").where("sharedWith", "array-contains", userId),
    "sharedWith",
    userId,
    database,
    {
      bestEffort: true,
      onChunkFailure: (err) => {
        if (firstChunkError === null) firstChunkError = err;
        v1.logger.warn("BUT-753: legacy sharedWith chunk commit failed", {
          uidHash,
          errCode: (err as { code?: unknown } | null)?.code ?? null,
          errName: err instanceof Error ? err.name : typeof err,
        });
      },
      // BUT-886: each scrub mutates another user's shared_content doc.
      // Stage an audit row in the same batch; targetUid is the sharer
      // (the doc owner), pulled from doc.data().sharedByUserId.
      onItemOp: (batch, doc) => {
        const sharerUid = doc.data().sharedByUserId;
        stageCascadeAuditEntry(database, batch, {
          subjectUserId: userId,
          targetUid: typeof sharerUid === "string" ? sharerUid : null,
          operation: "cascade_delete",
          resourceType: "shared_content",
          resourceId: doc.id,
          extra: { field: "sharedWith", legacy: true },
        });
      },
    }
  );
  if (opts.throwOnChunkFailure && firstChunkError !== null) {
    throw firstChunkError;
  }
  return matched;
}

/**
 * BUT-647 / BUT-645 (security-review C2): cascade-delete user rows in
 * the three notification-related queues/streams.
 *
 *   - `scheduled_notifications` — pending/delivered delayed pushes.
 *     Carries title+body PII. Also the ones this user SENT to others, by
 *     `senderId`: their text and name are in the payload.
 *   - `notification_send_events` — per-send analytics row. Carries
 *     `userId` + type only, but still PII-linked.
 *   - `notification_opened_events` — per-tap analytics row from
 *     `recordNotificationOpened`. Same shape as send-events.
 *
 * Returns the total number of docs deleted across all three.
 */
/**
 * Test seam — accepts an injected Firestore so the cascade can be
 * exercised against a stub.
 */
export async function cleanupNotificationQueuesWithDb(
  database: Firestore,
  userId: string
): Promise<number> {
  const legs = [
    ["scheduled_notifications", "userId"],
    ["scheduled_notifications", "senderId"],
    ["notification_send_events", "userId"],
    ["notification_opened_events", "userId"],
  ] as const;

  let total = 0;
  for (const [collection, field] of legs) {
    const snapshot = await database
      .collection(collection)
      .where(field, "==", userId)
      .get();
    if (snapshot.empty) continue;

    // Strict: a failed commit aborts the cascade.
    // BUT-886: stage an audit row per delete in the same batch. targetUid is
    // the recipient of a push this user sent, null for the user's own rows.
    total += await commitInChunks(
      database,
      snapshot.docs,
      (batch, doc) => {
        const recipient = field === "senderId" ? doc.get("userId") : null;
        batch.delete(doc.ref);
        stageCascadeAuditEntry(database, batch, {
          subjectUserId: userId,
          targetUid: typeof recipient === "string" ? recipient : null,
          operation: "cascade_delete",
          resourceType: collection,
          resourceId: doc.id,
        });
      },
      {
        label: `BUT-647: ${collection} purge for ${hashUid(userId)}`,
        strict: true,
        // BUT-886: mutate stages delete + audit = 2 ops per item.
        opsPerItem: 2,
      }
    );
  }
  return total;
}

/**
 * BUT-838: GDPR cascade for the per-user recipe cook-event log.
 *
 * Assumed tree shape (the client write + firestore.rules block land with the
 * Dart-side half of BUT-838 this iteration):
 *
 *   recipe_cook_events/{userId}                  — per-user root doc (may be
 *                                                  a "ghost" path prefix if
 *                                                  the client only writes
 *                                                  event docs)
 *   recipe_cook_events/{userId}/events/{eventId} — one doc per cook action
 *
 * The event-subcollection name is DISCOVERED via `listCollections()` rather
 * than hard-coded: this half ships before the client writer, and discovery
 * keeps the cascade correct even if the subcollection name shifts between
 * `events` and something else before both halves land. `listCollections()`
 * also sees subcollections under ghost parents, so the purge works whether
 * or not the root doc exists.
 *
 * Rules assumption (owned by the Dart-side agent — do NOT add here): the
 * tree is owner-only (`request.auth.uid == userId` for read/create); client
 * delete is unnecessary because this admin cascade is the erasure path.
 *
 * Idempotency: re-runs see no subcollections + a missing root doc → 0.
 * Best-effort (BUT-753 rationale): a failure here must NOT re-throw out of
 * the cascade.
 */
/** Test seam — accepts an injected Firestore so the cascade can run against a stub. */
export async function cleanupRecipeCookEventsWithDb(
  database: Firestore,
  userId: string,
  opts: { strict?: boolean | "attempt-all"; throwOnError?: boolean } = {}
): Promise<number> {
  const rootRef = database.collection("recipe_cook_events").doc(userId);
  const uidHash = hashUid(userId);
  let total = 0;

  try {
    const subcollections = await rootRef.listCollections();

    for (const subcoll of subcollections) {
      const snap = await subcoll.get();
      if (snap.empty) continue;

      // BUT-886: own-data delete — stage one audit row per event doc in the
      // same batch (2 ops/doc → chunk cap 250 via opsPerItem).
      total += await commitInChunks(
        database,
        snap.docs,
        (batch, doc) => {
          batch.delete(doc.ref);
          stageCascadeAuditEntry(database, batch, {
            subjectUserId: userId,
            targetUid: null,
            operation: "cascade_delete",
            resourceType: `recipe_cook_events/${subcoll.id}`,
            resourceId: doc.id,
          });
        },
        {
          label: `BUT-838: recipe_cook_events/${subcoll.id} purge for ${uidHash}`,
          strict: opts.strict,
          // BUT-886: mutate stages delete + audit = 2 ops per item.
          opsPerItem: 2,
        }
      );
    }

    // Delete the per-user root doc (aggregate counters) only if it actually
    // exists — auditing the delete of a ghost parent would be noise.
    const rootSnap = await rootRef.get();
    if (rootSnap.exists) {
      await rootRef.delete();
      await writeCascadeAuditEntry(database, {
        subjectUserId: userId,
        targetUid: null,
        operation: "cascade_delete",
        resourceType: "recipe_cook_events",
        resourceId: userId,
      });
      total += 1;
    }
  } catch (err) {
    v1.logger.warn("BUT-838: recipe_cook_events purge failed", {
      uidHash,
      errCode: (err as { code?: unknown } | null)?.code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
    if (opts.throwOnError) throw err;
  }

  return total;
}

/**
 * Clean up social requests (renamed from friend_requests in BUT-761) involving
 * the deleted user.
 */
export async function cleanupSocialRequestsWithDb(
  db: Firestore,
  userId: string,
  collection: string = Collections.socialRequests,
): Promise<number> {
  let count = 0;

  // Requests sent by the deleted user
  const sentRequests = await db
    .collection(collection)
    .where("fromUserId", "==", userId)
    .get();

  // Requests received by the deleted user
  const receivedRequests = await db
    .collection(collection)
    .where("toUserId", "==", userId)
    .get();

  const REQUESTS_PER_BATCH = Math.floor(BATCH_LIMIT / 2);

  let batch = db.batch();
  let batchCount = 0;

  for (const doc of [...sentRequests.docs, ...receivedRequests.docs]) {
    const data = doc.data();
    const otherParty =
      data.fromUserId === userId ? data.toUserId : data.fromUserId;
    batch.delete(doc.ref);
    stageCascadeAuditEntry(db, batch, {
      subjectUserId: userId,
      targetUid: typeof otherParty === "string" ? otherParty : null,
      operation: "cascade_delete",
      resourceType: collection,
      resourceId: doc.id,
    });
    count++;
    batchCount++;

    if (batchCount >= REQUESTS_PER_BATCH) {
      await batch.commit();
      batch = db.batch();
      batchCount = 0;
    }
  }

  if (batchCount > 0) {
    await batch.commit();
  }

  return count;
}

/**
 * D3: Remove deleted user from group friendUserIds arrays.
 * Uses collectionGroup query to find all friend_categories containing this user.
 *
 * Strict mode: a failed chunk aborts the cascade.
 *
 * BUT-886: each parent doc is a `users/{ownerUid}/friend_categories/{groupId}`
 * — the cascade mutates that owner's data. We stage an audit row per affected
 * doc in the same batch via the `onItemOp` hook.
 */
async function cleanupGroupMembershipsWithDb(
  database: Firestore,
  userId: string
): Promise<number> {
  return cascadeArrayRemove(
    database.collectionGroup("friend_categories")
      .where("friendUserIds", "array-contains", userId),
    "friendUserIds",
    userId,
    database,
    {
      onItemOp: (batch, doc) => {
        // Path: users/{ownerUid}/friend_categories/{groupId}
        const ownerUid = doc.ref.parent.parent?.id ?? null;
        stageCascadeAuditEntry(database, batch, {
          subjectUserId: userId,
          targetUid: ownerUid,
          operation: "cascade_delete",
          resourceType: "friend_categories",
          resourceId: doc.id,
          extra: { field: "friendUserIds" },
        });
      },
    }
  );
}

/**
 * BUT-477: Purge per-user presence rows from collaborative surfaces.
 *
 * Two Firestore presence collections own per-user rows keyed by `userId`:
 *   - `recipePresence/{recipeId}/activeUsers/{userId}`
 *   - `shoppingPresence/{listId}/activeUsers/{userId}`
 *
 * We use a `collectionGroup('activeUsers')` + `where('userId', '==', userId)`
 * sweep to find every row this user owns across all parent docs, then delete
 * in batches.
 *
 * GDPR rationale: presence rows contain `userId`, `displayName`, and
 * `avatarUrl` — all linked PII. Right-to-Erasure cannot wait for the 60-s
 * TTL sweeper.
 *
 * RTDB cooking-session presence (`cooking_sessions/{groupId}/{userId}`) is
 * intentionally NOT included: those rows self-clear via `onDisconnect()`
 * within seconds of the user going offline (see
 * `firebase_cooking_session_repository.dart`). Account deletion implies the
 * device is no longer connected, so RTDB has already cleaned up.
 */
/**
 * Test seam — accepts an injected Firestore instance so the BUT-477
 * cascade can be exercised against a stub without a live emulator.
 *
 * Exported for use only from `__tests__/`. Non-test callers should use
 * `cleanupPresenceRows(userId)` which closes over the module-level
 * `db = getFirestore()`.
 */
export async function cleanupPresenceRowsWithDb(
  database: Firestore,
  userId: string
): Promise<number> {
  const snapshot = await database
    .collectionGroup("activeUsers")
    .where("userId", "==", userId)
    .get();

  if (snapshot.empty) return 0;

  // BUT-886: each presence row delete is a cascade under another user's
  // recipePresence/shoppingPresence parent doc. Stage an audit row per
  // delete; halve the chunk cap since each row contributes 2 ops.
  const ROWS_PER_BATCH = Math.floor(BATCH_LIMIT / 2);

  let batch = database.batch();
  let batchCount = 0;
  let total = 0;

  for (const doc of snapshot.docs) {
    // Path: {recipePresence|shoppingPresence}/{parentId}/activeUsers/{userId}
    const parentRef = doc.ref.parent.parent;
    const parentCollection = parentRef?.parent.id ?? "unknown_presence";
    const parentId = parentRef?.id ?? "unknown";
    batch.delete(doc.ref);
    stageCascadeAuditEntry(database, batch, {
      subjectUserId: userId,
      targetUid: null,
      operation: "cascade_delete",
      resourceType: parentCollection,
      resourceId: parentId,
      extra: { subCollection: "activeUsers", rowId: doc.id },
    });
    batchCount++;
    total++;

    if (batchCount >= ROWS_PER_BATCH) {
      await batch.commit();
      batch = database.batch();
      batchCount = 0;
    }
  }

  if (batchCount > 0) {
    await batch.commit();
  }

  return total;
}

/**
 * Clean up feedback submissions and screenshots for the deleted user.
 *
 * BUT-2788: always runs `bucket.deleteFiles({ prefix: feedbackStoragePrefix(userId) })`
 * even when no Firestore `feedback` documents exist (e.g., docs already expired
 * via Firestore TTL or deleted by the main cascade). Both Firestore and Storage
 * cleanup run independently; if either fails, the first error is thrown so
 * `onUserDeleted`'s `failurePolicy: true` retries idempotently.
 */
export async function cleanupFeedbackWithDeps(
  database: Firestore,
  bucket: FeedbackStorageBucket,
  userId: string
): Promise<number> {
  const uidHash = hashUid(userId);
  let deletedDocs = 0;
  let firstError: unknown = null;

  try {
    const feedbackDocs = await database
      .collection("feedback")
      .where("userId", "==", userId)
      .get();

    if (!feedbackDocs.empty) {
      deletedDocs = await commitInChunks(
        database,
        feedbackDocs.docs,
        (batch, doc) => {
          batch.delete(doc.ref);
          stageCascadeAuditEntry(database, batch, {
            subjectUserId: userId,
            targetUid: null,
            operation: "cascade_delete",
            resourceType: "feedback",
            resourceId: doc.id,
          });
        },
        {
          label: `BUT-2788: feedback purge for ${uidHash}`,
          strict: "attempt-all",
          opsPerItem: 2,
        }
      );
    }
  } catch (err) {
    firstError = err;
    v1.logger.error("Failed to delete feedback documents", {
      uidHash,
      errCode: (err as { code?: unknown } | null)?.code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }

  try {
    const prefix = feedbackStoragePrefix(userId);
    await bucket.deleteFiles({ prefix });
    await writeCascadeAuditEntry(database, {
      subjectUserId: userId,
      targetUid: null,
      operation: "cascade_delete",
      resourceType: "storage:feedback",
      resourceId: prefix,
    });
  } catch (err) {
    if (firstError === null) firstError = err;
    v1.logger.error("Failed to delete feedback storage", {
      uidHash,
      errCode: (err as { code?: unknown } | null)?.code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
  }

  if (firstError !== null) throw firstError;
  return deletedDocs;
}
