/**
 * BUT-2788: synchronous main-cascade steps for collections that previously
 * relied solely on the async `onUserDeleted` Auth trigger (`public_profiles`,
 * `feedback`, `social_requests` + legacy `friend_requests`, `recipe_cook_events`,
 * `scheduled_notifications`, and `reports` contentOwnerId anonymization).
 *
 * Running these synchronously before `probeResidualData` ensures
 * `deletion_audit_logs.gdprCompliant: true` reflects actual erasure rather than
 * assuming an async trigger succeeded later. `onUserDeleted` remains as an
 * idempotent backstop for direct Firebase Auth deletions.
 */

import { Firestore, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { Collections } from "../../shared/collections";
import { commitInChunks } from "../../shared/batch-update";
import { hashUid } from "../../shared/hash-uid";
import {
  stageCascadeAuditEntry,
  writeCascadeAuditEntry,
} from "../../cleanup/cascade-audit-log";
import { anonymizeReportsByContentOwnerWithDb } from "../../moderation/anonymize-reports";
import { batchDeleteAll, runLegs } from "./core";

/**
 * The pre-rename spelling of `social_requests`, kept solely so account erasure
 * sweeps any rows predating the rename (BUT-2044).
 */
export const LEGACY_FRIEND_REQUESTS = "friend_requests"; // LEGACY-SWEEP-OK

/** Delete `public_profiles/{uid}`. Idempotent on a missing document. */
export async function deletePublicProfile(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  await db.collection(Collections.publicProfiles).doc(uid).delete();
  return true;
}

/** Delete all `feedback` documents authored by `uid`. */
export async function deleteFeedback(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const snap = await db
    .collection(Collections.feedback)
    .where("userId", "==", uid)
    .get();
  await batchDeleteAll(db, snap.docs);
  return true;
}

/**
 * Delete `social_requests` (and pre-rename `friend_requests`) sent or received
 * by `uid`. Must run AFTER `friendships` (`collectFriendIds` reads
 * `social_requests` to locate one-sided friend rows).
 */
export async function deleteSocialRequests(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const uidHash = hashUid(uid);
  const collections = [Collections.socialRequests, LEGACY_FRIEND_REQUESTS] as const;

  return runLegs(
    "social_requests",
    uid,
    collections.map((collection) => async () => {
      const [sent, received] = await Promise.all([
        db.collection(collection).where("fromUserId", "==", uid).get(),
        db.collection(collection).where("toUserId", "==", uid).get(),
      ]);
      // Deduplicate by id in case a malformed row names the same uid on both ends.
      const byId = new Map<string, QueryDocumentSnapshot>();
      for (const doc of [...sent.docs, ...received.docs]) {
        byId.set(doc.id, doc);
      }
      const docs = [...byId.values()];
      if (docs.length === 0) return;

      await commitInChunks(
        db,
        docs,
        (batch, doc) => {
          const data = doc.data();
          const otherParty =
            data.fromUserId === uid ? data.toUserId : data.fromUserId;
          batch.delete(doc.ref);
          stageCascadeAuditEntry(db, batch, {
            subjectUserId: uid,
            targetUid: typeof otherParty === "string" ? otherParty : null,
            operation: "cascade_delete",
            resourceType: collection,
            resourceId: doc.id,
          });
        },
        {
          label: `BUT-2788: ${collection} purge for ${uidHash}`,
          strict: "attempt-all",
          opsPerItem: 2,
        },
      );
    }),
  );
}

/**
 * Delete `recipe_cook_events/{uid}` and every discovered event subcollection
 * beneath it (handles ghost parents where only subcollection docs exist).
 */
export async function deleteRecipeCookEvents(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const uidHash = hashUid(uid);
  const rootRef = db.collection("recipe_cook_events").doc(uid);
  const subcollections = await rootRef.listCollections();

  const legs: Array<() => Promise<unknown>> = subcollections.map(
    (subcoll) => async () => {
      const snap = await subcoll.get();
      if (snap.empty) return;
      await commitInChunks(
        db,
        snap.docs,
        (batch, doc) => {
          batch.delete(doc.ref);
          stageCascadeAuditEntry(db, batch, {
            subjectUserId: uid,
            targetUid: null,
            operation: "cascade_delete",
            resourceType: `recipe_cook_events/${subcoll.id}`,
            resourceId: doc.id,
          });
        },
        {
          label: `BUT-2788: recipe_cook_events/${subcoll.id} purge for ${uidHash}`,
          strict: "attempt-all",
          opsPerItem: 2,
        },
      );
    },
  );

  legs.push(async () => {
    const rootSnap = await rootRef.get();
    if (!rootSnap.exists) return;
    await rootRef.delete();
    await writeCascadeAuditEntry(db, {
      subjectUserId: uid,
      targetUid: null,
      operation: "cascade_delete",
      resourceType: "recipe_cook_events",
      resourceId: uid,
    });
  });

  return runLegs("recipe_cook_events", uid, legs);
}

/**
 * Delete pending/delivered `scheduled_notifications` rows both received by
 * (`userId`) and sent by (`senderId`) `uid`.
 */
export async function deleteScheduledNotifications(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const uidHash = hashUid(uid);
  const fields = ["userId", "senderId"] as const;

  return runLegs(
    "scheduled_notifications",
    uid,
    fields.map((field) => async () => {
      const snap = await db
        .collection("scheduled_notifications")
        .where(field, "==", uid)
        .get();
      if (snap.empty) return;
      await commitInChunks(
        db,
        snap.docs,
        (batch, doc) => {
          const recipient = field === "senderId" ? doc.get("userId") : null;
          batch.delete(doc.ref);
          stageCascadeAuditEntry(db, batch, {
            subjectUserId: uid,
            targetUid: typeof recipient === "string" ? recipient : null,
            operation: "cascade_delete",
            resourceType: "scheduled_notifications",
            resourceId: doc.id,
          });
        },
        {
          label: `BUT-2788: scheduled_notifications.${field} purge for ${uidHash}`,
          strict: "attempt-all",
          opsPerItem: 2,
        },
      );
    }),
  );
}

/**
 * Anonymize `reports` where `contentOwnerId == uid`. Callers must skip this
 * step while an active moderation erasure hold stands (`held === true`).
 */
export async function anonymizeReportedContentOwner(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  await anonymizeReportsByContentOwnerWithDb(db, uid, {
    strict: "attempt-all",
  });
  return true;
}
