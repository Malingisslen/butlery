/**
 * Two people stop being friends: the recipe invitations that rested on the
 * friendship end, and each keeps the recipes as their own.
 *
 * The app deletes both friend documents in one transaction, so this runs twice
 * for one unfriending; the second run finds no seats. An account being erased
 * also deletes friend documents, but the erasure ends the seats before that,
 * and `endSeat` makes no recipe for an account that is gone.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import { endInvitationsBetween } from "../recipes/end-invitations-between";
import { Collections } from "../shared/collections";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";

export const onFriendRemoved = onDocumentDeleted(
  {
    document: `${Collections.users}/{userId}/friends/{friendId}`,
    // Nothing else ends these seats, and every step can run again.
    retry: true,
    timeoutSeconds: 300,
  },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onFriendRemoved", event.time);
      return;
    }
    const { userId, friendId } = event.params;
    const ended = await endInvitationsBetween(getFirestore(), userId, friendId, "unfriended");
    if (ended > 0) logger.info("[onFriendRemoved] recipe invitations ended", { ended });
  },
);
