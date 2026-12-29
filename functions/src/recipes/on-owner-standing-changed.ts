/**
 * Stops and releases a person's open recipe links (BUT-681) when a moderator
 * hides or shows their profile, and when they ask for or cancel the deletion
 * of their account.
 *
 * Not part of `onProfileUpdated`: this must be tried again until it works,
 * and that one must not, since a late run would write an old name over a
 * newer one.
 */

import { getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { onDocumentUpdated, onDocumentWritten } from "firebase-functions/v2/firestore";
import { Collections } from "../shared/collections";
import { hashUid } from "../shared/hash-uid";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";
import { syncLinksWithOwner } from "./recipe-link-store";

async function syncLinks(uid: string, cause: "profile" | "deletion"): Promise<void> {
  const changed = await syncLinksWithOwner(getFirestore(), uid);
  logger.info("recipe_link.owner_sync", { uid_hash: hashUid(uid), cause, changed });
}

export const onProfileHiddenStopLinks = onDocumentUpdated(
  { document: `${Collections.publicProfiles}/{uid}`, retry: true, timeoutSeconds: 300 },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onProfileHiddenStopLinks", event.time);
      return;
    }
    const before = event.data?.before.get("isHidden") === true;
    const after = event.data?.after.get("isHidden") === true;
    if (before !== after) await syncLinks(event.params.uid, "profile");
  },
);

export const onAccountClosingStopLinks = onDocumentWritten(
  { document: `${Collections.accountDeletionRequests}/{uid}`, retry: true, timeoutSeconds: 300 },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onAccountClosingStopLinks", event.time);
      return;
    }
    const before = event.data?.before.exists === true;
    const after = event.data?.after.exists === true;
    if (before !== after) await syncLinks(event.params.uid, "deletion");
  },
);
