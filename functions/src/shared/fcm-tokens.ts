/**
 * Shared FCM Token Utilities
 *
 * Queries active FCM tokens for a user from the per-device document model.
 * The Flutter client stores tokens as individual documents in `user_fcm_tokens`
 * with document IDs formatted as `{userId}_{deviceId}`, each containing:
 *   - userId: string
 *   - token: string
 *   - isActive: boolean
 *   - platform: string
 *   - lastUpdated: Timestamp
 *
 * Also handles stale token cleanup after FCM delivery failures.
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentReference,
  FieldValue,
  Firestore,
  getFirestore,
} from "firebase-admin/firestore";
import { BatchResponse, MulticastMessage, getMessaging } from "firebase-admin/messaging";

export interface TokenQueryResult {
  tokens: string[];
  /** Map from token string to its Firestore document ID, for targeted cleanup */
  tokenDocIds: Map<string, string>;
}

/**
 * Fetches all active FCM tokens for a user by querying the per-device
 * document collection. Returns both the token strings and a mapping
 * to document IDs so stale tokens can be deactivated individually.
 */
export async function getActiveTokensForUser(
  targetUserId: string,
  db: Firestore = getFirestore()
): Promise<TokenQueryResult> {
  const tokensSnapshot = await db
    .collection("user_fcm_tokens")
    .where("userId", "==", targetUserId)
    .where("isActive", "==", true)
    .get();

  const tokens: string[] = [];
  const tokenDocIds = new Map<string, string>();
  const webRows: DocumentReference[] = [];

  for (const doc of tokensSnapshot.docs) {
    const data = doc.data();
    // Server push is for the mobile app only (S-91, Malin 2026-12-20). Web
    // rows stored before the app stopped registering stay in the collection,
    // so they are skipped here.
    if (data.platform === "web") {
      webRows.push(doc.ref);
      continue;
    }
    const token = data.token as string | undefined;
    if (token) {
      tokens.push(token);
      tokenDocIds.set(token, doc.id);
    }
  }

  await retireWebTokenRows(db, webRows, targetUserId);

  return { tokens, tokenDocIds };
}

/**
 * Deactivates web rows so later pushes stop reading them. Awaited rather than
 * left running: a web-only user gets no tokens and the caller returns at once,
 * and work left pending after a function resolves is not guaranteed to run.
 * A failure only costs a re-read on the next push, so it is logged, not thrown.
 */
async function retireWebTokenRows(
  db: Firestore,
  refs: DocumentReference[],
  targetUserId: string
): Promise<void> {
  if (refs.length === 0) return;
  try {
    const batch = db.batch();
    for (const ref of refs) {
      batch.update(ref, {
        isActive: false,
        deactivatedAt: FieldValue.serverTimestamp(),
        deactivationReason: "web_platform_retired",
      });
    }
    await batch.commit();
  } catch (error) {
    logger.warn("[fcm-tokens] web token rows not deactivated", {
      uid_prefix: targetUserId.slice(0, 6),
      rows: refs.length,
      errName: error instanceof Error ? error.name : typeof error,
      errCode: (error as { code?: unknown } | null)?.code,
    });
  }
}

/**
 * Marks stale/invalid FCM tokens as inactive in Firestore.
 * Called after sendEachForMulticast reports delivery failures
 * with token-specific error codes.
 */
export async function deactivateStaleTokens(
  invalidTokens: string[],
  tokenDocIds: Map<string, string>,
  targetUserId: string,
  db?: Firestore
): Promise<void> {
  if (invalidTokens.length === 0) return;
  const store = db ?? getFirestore();

  logger.info("[fcm-tokens] deactivating stale tokens", {
    uid_prefix: targetUserId.slice(0, 6),
    tokens: invalidTokens.length,
  });

  const batch = store.batch();

  for (const token of invalidTokens) {
    const docId = tokenDocIds.get(token);
    if (docId) {
      batch.update(store.collection("user_fcm_tokens").doc(docId), {
        isActive: false,
        deactivatedAt: FieldValue.serverTimestamp(),
        deactivationReason: "fcm_delivery_failure",
      });
    }
  }

  try {
    await batch.commit();
  } catch (error) {
    // Don't fail the notification if token cleanup fails
    logger.warn("[fcm-tokens] stale tokens not deactivated", {
      uid_prefix: targetUserId.slice(0, 6),
      tokens: invalidTokens.length,
      errName: error instanceof Error ? error.name : typeof error,
      errCode: (error as { code?: unknown } | null)?.code,
    });
  }
}

/**
 * Every push names its recipient, so an app where someone else has signed in
 * since can leave it alone (BUT-2668). Applied where the message is handed to
 * FCM, and last, so a value from the caller never stands.
 */
export function withRecipient(
  userId: string,
  data: Record<string, string> | undefined
): Record<string, string> {
  return { ...data, recipientUid: userId };
}

/**
 * Sends a push notification to all active devices for a user.
 * Handles token lookup, message construction, delivery, and stale token cleanup.
 */
export async function sendPushToUser(
  userId: string,
  notification: { title: string; body: string },
  data?: Record<string, string>,
  // Test seams.
  {
    getTokens = getActiveTokensForUser,
    send = (message) => getMessaging().sendEachForMulticast(message),
  }: {
    getTokens?: typeof getActiveTokensForUser;
    send?: (message: MulticastMessage) => Promise<BatchResponse>;
  } = {}
): Promise<{ successCount: number; failureCount: number }> {
  const { tokens, tokenDocIds } = await getTokens(userId);
  if (tokens.length === 0) return { successCount: 0, failureCount: 0 };

  const message: MulticastMessage = {
    tokens,
    notification,
    data: withRecipient(userId, data),
    android: {
      priority: "high",
      notification: {
        channelId: "butlery_notifications",
        priority: "high",
        defaultSound: true,
      },
    },
    apns: {
      payload: { aps: { sound: "default" } },
    },
  };

  const response = await send(message);
  const invalidTokens = findInvalidTokens(response, tokens);
  await deactivateStaleTokens(invalidTokens, tokenDocIds, userId);
  return { successCount: response.successCount, failureCount: response.failureCount };
}

/**
 * Identifies invalid tokens from an FCM multicast response.
 * Returns tokens that should be deactivated.
 */
export function findInvalidTokens(
  response: BatchResponse,
  tokens: string[]
): string[] {
  const invalidTokens: string[] = [];

  response.responses.forEach((resp, idx) => {
    if (!resp.success) {
      const error = resp.error;
      if (
        error?.code === "messaging/invalid-registration-token" ||
        error?.code === "messaging/registration-token-not-registered"
      ) {
        invalidTokens.push(tokens[idx]);
      }
      logger.warn(
        `Failed to send to token ${idx}: ${error?.message}`
      );
    }
  });

  return invalidTokens;
}
