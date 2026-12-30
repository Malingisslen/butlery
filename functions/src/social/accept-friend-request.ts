/**
 * Pre-release audit B1: server-side friend-request acceptance.
 *
 * **The hole this closes.** Accepting a friend request used to run as a
 * client Firestore transaction that wrote BOTH mutual friend docs —
 * `users/{from}/friends/{to}` AND `users/{to}/friends/{from}`. That required
 * a security rule allowing a user to write into ANOTHER user's `friends`
 * subcollection (`request.auth.uid == friendId`). With that rule, any signed-in
 * user could write `users/{victim}/friends/{self}` directly — no request, no
 * consent — and the `cook_snaps` and `activity_events` read rules gate friend
 * access purely on the existence of that friend doc. So a stranger could read a
 * victim's private cooking photos and activity feed.
 *
 * **New flow.** The mutual write moves here, behind Admin SDK (which bypasses
 * rules) AFTER validating the underlying `social_request`. The friends-write
 * rule is then tightened to `create/update: isOwner(userId)` so a client can
 * only ever write into its OWN list. Friend *removal* stays client-side (the
 * cross-user delete branch is unchanged and is not a privacy escalation).
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 * Idempotent: re-invocation when already friends does not double-count.
 *
 * A request is consent ONCE (BUT-2623): removing a friend leaves the accepted
 * row behind, so a spent request never creates a friend doc.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { assertNotGuest } from "../shared/caller-eligibility";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { erasureUnderway } from "./hold-shares-on-block";

const db = getFirestore();

export interface AcceptFriendRequestRequest {
  /** Document id of the `social_requests` doc being accepted. */
  requestId: string;
}

export interface AcceptFriendRequestResponse {
  success: boolean;
  /** True when the mutual friendship already existed (idempotent re-accept). */
  alreadyFriends: boolean;
}

export const acceptFriendRequest = onCall<AcceptFriendRequestRequest>(
  {
    // BUT-760: user-facing social callable — App Check defense-in-depth.
    // Inert until App Check is flipped to Enforce in the console.
    cors: WEB_CALLABLE_ORIGINS,
    enforceAppCheck: true,
  },
  async (request): Promise<AcceptFriendRequestResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }
    assertNotGuest(request.auth);
    const requestId = request.data?.requestId;
    if (typeof requestId !== "string" || requestId.length === 0) {
      throw new HttpsError("invalid-argument", "requestId is required.");
    }
    await enforceRateLimit(request.auth.uid, "acceptFriendRequest");
    return acceptFriendRequestWithDeps(db, request.auth.uid, requestId);
  },
);

/** Other unanswered requests between the two that one accept closes, each way. */
const MAX_CLOSED_DUPLICATES = 50;

function notPending(): HttpsError {
  return new HttpsError(
    "failed-precondition",
    "Friend request is no longer pending.",
  );
}

/**
 * DI core — exposed for the emulator integration test.
 *
 * Validates the request (a pending friend request addressed to the caller, no
 * block either way), then in a single transaction writes any missing friend
 * docs, marks the request accepted, closes the pair's other unanswered friend
 * requests, and increments `friendsCount` only when BOTH docs are newly
 * created.
 */
export async function acceptFriendRequestWithDeps(
  database: Firestore,
  callerUid: string,
  requestId: string,
): Promise<AcceptFriendRequestResponse> {
  const requestRef = database.collection("social_requests").doc(requestId);

  return database.runTransaction(async (tx) => {
    const requestSnap = await tx.get(requestRef);
    if (!requestSnap.exists) {
      throw new HttpsError("not-found", "Friend request not found.");
    }
    const data = requestSnap.data() ?? {};
    const fromUserId = data.fromUserId as unknown;
    const toUserId = data.toUserId as unknown;
    const status = data.status as unknown;

    // A group invitation or a recipe request is not consent to a friendship.
    if (
      data.type !== "friend" ||
      !isValidDocId(fromUserId) ||
      !isValidDocId(toUserId)
    ) {
      throw new HttpsError("failed-precondition", "Malformed friend request.");
    }
    // The consent gate the old rule lacked: only the recipient may accept.
    if (toUserId !== callerUid) {
      throw new HttpsError(
        "permission-denied",
        "Only the recipient can accept this request.",
      );
    }
    if (status !== "pending" && status !== "accepted") {
      throw notPending();
    }

    const fromFriendRef = database
      .collection("users").doc(fromUserId)
      .collection("friends").doc(toUserId);
    const toFriendRef = database
      .collection("users").doc(toUserId)
      .collection("friends").doc(fromUserId);
    const fromProfileRef = database.collection("public_profiles").doc(fromUserId);
    const toProfileRef = database.collection("public_profiles").doc(toUserId);

    // All reads before any write (Firestore transaction requirement).
    const [fromFriendSnap, toFriendSnap] = await Promise.all([
      tx.get(fromFriendRef),
      tx.get(toFriendRef),
    ]);
    const alreadyFriends = fromFriendSnap.exists && toFriendSnap.exists;

    // A repeated tap answers success. With either doc gone the friendship has
    // been ended, and one doc proves nothing: the caller can write the one in
    // their own list.
    if (status === "accepted") {
      if (alreadyFriends) return { success: true, alreadyFriends: true };
      throw notPending();
    }

    const requests = database.collection(Collections.socialRequests);
    const unansweredBetween = (from: string, to: string) => tx.get(
      requests
        .where("fromUserId", "==", from)
        .where("toUserId", "==", to)
        .where("type", "==", "friend")
        .where("status", "==", "pending")
        .limit(MAX_CLOSED_DUPLICATES),
    );
    const blocks = database.collection(Collections.blocks);
    const erasures = database.collection(Collections.erasuresInProgress);
    const [
      blockedByRecipient,
      blockedBySender,
      fromProfileSnap,
      toProfileSnap,
      sameWay,
      otherWay,
      fromErasure,
      toErasure,
    ] = await Promise.all([
      tx.get(blocks.doc(`${toUserId}_${fromUserId}`)),
      tx.get(blocks.doc(`${fromUserId}_${toUserId}`)),
      tx.get(fromProfileRef),
      tx.get(toProfileRef),
      unansweredBetween(fromUserId, toUserId),
      unansweredBetween(toUserId, fromUserId),
      tx.get(erasures.doc(fromUserId)),
      tx.get(erasures.doc(toUserId)),
    ]);
    // Same answer as for a spent request: the reply must not reveal a block,
    // nor that somebody's account is being erased. A friend row written during
    // an erasure would outlive it (BUT-2661).
    if (
      blockedByRecipient.exists ||
      blockedBySender.exists ||
      erasureUnderway(fromErasure) ||
      erasureUnderway(toErasure)
    ) {
      throw notPending();
    }

    const fromName = (
      (fromProfileSnap.data()?.displayName as string | undefined) ?? ""
    ).toLowerCase();
    const toName = (
      (toProfileSnap.data()?.displayName as string | undefined) ?? ""
    ).toLowerCase();

    const now = FieldValue.serverTimestamp();

    let created = 0;
    // The doc in `from`'s list points at `to`, so it stores `to`'s name.
    if (!fromFriendSnap.exists) {
      tx.set(fromFriendRef, { addedAt: now, displayNameLower: toName });
      created++;
    }
    if (!toFriendSnap.exists) {
      tx.set(toFriendRef, { addedAt: now, displayNameLower: fromName });
      created++;
    }

    tx.update(requestRef, {
      status: "accepted",
      respondedAt: now,
    });
    // Left unanswered, a duplicate or a crossed request would still be valid
    // after the friendship has been ended.
    for (const other of [...sameWay.docs, ...otherWay.docs]) {
      if (other.id === requestId) continue;
      tx.update(other.ref, { status: "expired", expiredAt: now });
    }

    // Only bump counts when the friendship is genuinely new on both sides.
    // set(merge) rather than update: a missing public_profiles doc (early-beta
    // account / signup race) would make update() throw NOT_FOUND and abort the
    // whole acceptance. merge upserts with identical increment semantics.
    if (created === 2) {
      tx.set(
        fromProfileRef,
        { friendsCount: FieldValue.increment(1) },
        { merge: true },
      );
      tx.set(
        toProfileRef,
        { friendsCount: FieldValue.increment(1) },
        { merge: true },
      );
    }

    logger.info("[acceptFriendRequest] accepted", {
      requestId,
      from_prefix: fromUserId.slice(0, 6),
      to_prefix: toUserId.slice(0, 6),
      created,
      alreadyFriends,
    });

    return { success: true, alreadyFriends };
  });
}
