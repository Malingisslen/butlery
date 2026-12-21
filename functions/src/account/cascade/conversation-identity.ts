import { Firestore, Query, QuerySnapshot } from "firebase-admin/firestore";
import { Collections } from "../../shared/collections";
import { logLegFailure, runLegs, scrubRows, updateWith } from "./core";
import { MESSAGE_TOMBSTONE } from "./message-side-records";

/** Declines above this, like the sibling sweeps, rather than truncate. */
export const MAX_CONVERSATION_IDENTITY_ROWS = 2000;

const WAVE = 10;

async function readCapped(query: Query): Promise<QuerySnapshot> {
  const snap = await query.limit(MAX_CONVERSATION_IDENTITY_ROWS + 1).get();
  if (snap.size > MAX_CONVERSATION_IDENTITY_ROWS) {
    throw new Error("conversation_identity: over the cap");
  }
  return snap;
}

/**
 * BUT-2564: the user as the founder of a group chat (`metadata.creatorId`) and
 * as the sender in a chat's preview (`lastMessage`). Both outlive the
 * membership, so the participant sweep in `deleteMessages` does not reach a
 * chat the user has left. Runs after tier 1, which deletes 1:1 chats.
 */
export async function eraseConversationIdentity(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  const conversations = db.collection(Collections.conversations);
  return runLegs("conversation_identity", uid, [
    async () => {
      const founded = await readCapped(
        conversations.where("metadata.creatorId", "==", uid),
      );
      await scrubRows(
        db,
        founded.docs,
        updateWith({ "metadata.creatorId": "deleted" }),
        "scrubConversationCreator",
      );
    },
    async () => {
      const previews = await readCapped(
        conversations.where("lastMessage.senderId", "==", uid),
      );
      let ok = true;
      for (let i = 0; i < previews.docs.length; i += WAVE) {
        await Promise.all(
          previews.docs.slice(i, i + WAVE).map(async ({ ref }) => {
            try {
              // Re-read: a newer message may have replaced the preview, and
              // the tombstone must not cover it.
              await db.runTransaction(async (tx) => {
                const fresh = await tx.get(ref);
                if (fresh.data()?.lastMessage?.senderId !== uid) return;
                tx.update(ref, {
                  "lastMessage.senderId": "deleted",
                  "lastMessage.senderDisplayName": "[Raderad användare]",
                  "lastMessage.senderAvatarUrl": null,
                  "lastMessage.content": MESSAGE_TOMBSTONE,
                });
              });
            } catch (err) {
              ok = false;
              logLegFailure("conversation_identity preview", uid, err);
            }
          }),
        );
      }
      return ok;
    },
  ]);
}
