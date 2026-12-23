/**
 * BUT-2267: keeps a group-linked household's members inside its group.
 *
 * Fires on every write of `users/{ownerId}/friend_categories/{groupId}`. A
 * member the group no longer holds is removed from the linked household, and
 * their allergen share for that household is deleted in the same batch (DPIA
 * R7). That one rule covers leaving the group, being removed from it, the owner
 * un-marking it as household and the owner deleting it. When the group is
 * gone or no longer a household, the link is dropped too, so the owner's
 * household is an ordinary one again. The owner is never removed.
 *
 * Recompute, never delta: the group is re-read inside the transaction rather
 * than taken from the event, so an out-of-order or repeated event converges on
 * the group as it is now.
 *
 * For every group, household or not, the trigger also spends the accepted
 * invitations of those the write took off the list
 * (`social/spend-group-invitations.ts`).
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  FieldValue,
  Firestore,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { spendGroupInvitations } from "../social/spend-group-invitations";
import {
  GroupRef,
  groupDocRef,
  isOwnedLink,
  linkedHouseholdsQuery,
  memberIdsOf,
  membersOf,
  shareDocRef,
} from "./group-household";
import {
  LinkConversationSide,
  linkConversationSide,
  linkHouseholdSide,
  planHouseholdChatLink,
} from "./household-chat-link";

export interface ReconcileResult {
  householdIds: string[];
  removed: string[];
  unlinked: boolean;
}

/** Dependency-injected core, exposed for the emulator integration test. */
export async function reconcileGroupHousehold(
  db: Firestore,
  ref: GroupRef,
): Promise<ReconcileResult> {
  return db.runTransaction(async (tx) => {
    const groupSnap = await tx.get(groupDocRef(db, ref));
    const group = groupSnap.data();
    const stillHousehold = groupSnap.exists && group?.isHousehold === true;
    const allowed = new Set<string>([ref.ownerId]);
    if (stillHousehold && Array.isArray(group?.friendUserIds)) {
      for (const id of group?.friendUserIds as unknown[]) {
        if (typeof id === "string") allowed.add(id);
      }
    }

    const linked = (await tx.get(linkedHouseholdsQuery(db, ref))).docs
      .filter((d) => isOwnedLink(d.data(), ref));
    const departingOf = (data: DocumentData) =>
      memberIdsOf(data).filter((id) => !allowed.has(id));
    const affected = linked.filter(
      (d) => !stillHousehold || departingOf(d.data()).length > 0,
    );
    // Hushållet del 1: the chat each affected household is linked to, read
    // before any write, so a household that loses a member or its group loses
    // the link in this same transaction.
    const chats = new Map<string, LinkConversationSide>();
    for (const doc of affected) {
      const id = linkHouseholdSide(doc.data()).conversationId;
      if (id === null) continue;
      const snap = await tx.get(db.collection(Collections.conversations).doc(id));
      if (snap.exists) chats.set(id, linkConversationSide(id, snap.data()));
    }
    const removed: string[] = [];
    for (const doc of affected) {
      const data = doc.data();
      const departing = departingOf(data);

      const remaining = memberIdsOf(data).filter((id) => !departing.includes(id));
      const update: Record<string, unknown> = {
        members: membersOf(data).filter((m) => !departing.includes(m.userId)),
        memberUserIds: remaining,
        updatedAt: Timestamp.now(),
      };
      const linkedChatId = linkHouseholdSide(data).conversationId;
      const link = planHouseholdChatLink({
        householdId: doc.id,
        household: linkHouseholdSide(data, remaining, stillHousehold),
        chat: linkedChatId === null ? null : chats.get(linkedChatId) ?? null,
        previous: null,
      });
      if (link.household !== undefined) {
        update.conversationId = link.household ?? FieldValue.delete();
      }
      for (const c of link.conversations) {
        tx.update(db.collection(Collections.conversations).doc(c.conversationId), {
          householdId: c.householdId ?? FieldValue.delete(),
        });
      }
      for (const id of departing) {
        update[`memberPermissions.${id}`] = FieldValue.delete();
        // Deleting a share that does not exist is a no-op, so no read first.
        tx.delete(shareDocRef(db, doc.id, id));
      }
      if (!stillHousehold) {
        update.sourceGroupId = FieldValue.delete();
        update.sourceGroupOwnerId = FieldValue.delete();
      }
      tx.update(doc.ref, update);
      removed.push(...departing);
    }
    return {
      householdIds: linked.map((d) => d.id),
      removed,
      unlinked: !stillHousehold && linked.length > 0,
    };
  });
}

export const onHouseholdGroupWritten = onDocumentWritten(
  {
    document: `${Collections.users}/{ownerId}/${Collections.friendCategories}/{groupId}`,
    // A dropped event leaves a departed member reading the household's shares
    // and their own share readable by it, so a failed run is retried.
    retry: true,
  },
  async (event) => {
    const db = getFirestore();
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    const ref = { ownerId: event.params.ownerId, groupId: event.params.groupId };
    const writtenAtMs = Date.parse(event.time);
    // Neither waits for the other: a failure in one must not keep the other
    // undone through every retry.
    const steps = await Promise.allSettled([
      spendGroupInvitations(db, ref, {
        before,
        after,
        createdAtMs: event.data?.before?.createTime?.toMillis() ?? writtenAtMs,
        writtenAtMs,
      }),
      reconcileLinked(db, ref, before, after),
    ]);
    const failure = steps.find((s) => s.status === "rejected");
    if (failure) throw failure.reason;
  },
);

async function reconcileLinked(
  db: Firestore,
  ref: GroupRef,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): Promise<void> {
  // Only a group that is or was a household can have a linked household.
  // Most group writes are neither, and this keeps them free of any read.
  if (before?.isHousehold !== true && after?.isHousehold !== true) return;

  const result = await reconcileGroupHousehold(db, ref);
  if (result.removed.length > 0 || result.unlinked) {
    logger.info("[onHouseholdGroupWritten] reconciled", {
      owner_prefix: ref.ownerId.slice(0, 6),
      groupId: ref.groupId,
      households: result.householdIds.length,
      removed: result.removed.length,
      unlinked: result.unlinked,
    });
  }
}
