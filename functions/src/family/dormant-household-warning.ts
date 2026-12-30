/**
 * What the dormant-household sweep asks and tells the members: when one of them
 * last used the app, and the warning before the household's data is deleted.
 */

import { Auth, getAuth } from "firebase-admin/auth";
import { DocumentReference, Firestore, Timestamp } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import {
  InboxRow,
  NOTIFICATION_HISTORY,
  inboxRowData,
  newInboxRowId,
} from "../notifications/recipient-inbox";
import { noticeLocale } from "../recipes/invitation-notices";
import { evaluateSendGate } from "../shared/notification-gate";
import { buildNotificationPayload } from "../shared/notification-payload";
import { sendPushToUserRespectingPreferences } from "../shared/preference-aware-push";

export const RETENTION_NOTICE_TYPE = "family_data_retention";

/** `Auth.getUsers` takes at most this many identifiers. */
const AUTH_LOOKUP_MAX = 100;

const TEXTS = {
  sv: {
    title: "Hushållet har inte använts på länge",
    body:
      "Ingen i hushållet har använt appen på två år. Öppnar någon av er den " +
      "finns matprofiler, delade allergier och kostval, betyg, vanliga veckor, " +
      "inköpslista, skafferi och matlådor kvar. " +
      "Annars raderas de, tidigast om 30 dagar.",
  },
  en: {
    title: "Your household has not been used for a long time",
    body:
      "Nobody in the household has used the app for two years. If one of you " +
      "opens it, the diner profiles, shared allergies and dietary choices, " +
      "ratings, usual weeks, shopping list, pantry and " +
      "lunchboxes stay. Otherwise they are deleted, in 30 days at the earliest.",
  },
};

export interface DormancyDeps {
  /** Millis when any of the members last used the app, 0 when none ever did. */
  newestMemberUse: (uids: string[]) => Promise<number>;
  push: (row: InboxRow, now: Date) => Promise<void>;
}

/**
 * The newest token refresh among the accounts: a running app refreshes its ID
 * token about hourly. An erased account is not returned and counts as unused.
 * Throws when the lookup fails, so no household is judged dormant on a guess.
 */
export async function newestMemberUseFromAuth(
  uids: string[],
  auth: () => Pick<Auth, "getUsers"> = getAuth
): Promise<number> {
  let newest = 0;
  for (let i = 0; i < uids.length; i += AUTH_LOOKUP_MAX) {
    const { users } = await auth().getUsers(
      uids.slice(i, i + AUTH_LOOKUP_MAX).map((uid) => ({ uid }))
    );
    for (const { metadata } of users) {
      for (const at of [
        metadata.lastRefreshTime,
        metadata.lastSignInTime,
        metadata.creationTime,
      ]) {
        const ms = at ? Date.parse(at) : NaN;
        if (Number.isFinite(ms)) newest = Math.max(newest, ms);
      }
    }
  }
  return newest;
}

/** Best effort: the row in the list is saved, and quiet hours delay the push. */
export async function pushWarning(
  row: InboxRow,
  now: Date,
  gate: typeof evaluateSendGate = evaluateSendGate,
  send: typeof sendPushToUserRespectingPreferences =
    sendPushToUserRespectingPreferences
): Promise<void> {
  try {
    const notification = { title: row.title, body: row.body };
    const data = buildNotificationPayload({
      route: row.route,
      targetId: row.targetId,
      notificationType: row.notificationType,
      additionalData: { notificationId: row.id, category: row.category },
    });
    const decision = await gate({
      userId: row.userId,
      notificationType: row.notificationType,
      payload: { ...notification, data },
      now,
    });
    if (decision.action !== "proceed") return;
    await send(
      row.userId, notification, "system", data);
  } catch (err) {
    logger.warn("family-retention: warning push failed", {
      errCode: (err as { code?: number | string } | null)?.code ?? null,
    });
  }
}

export const defaultDormancyDeps: DormancyDeps = {
  newestMemberUse: (uids) => newestMemberUseFromAuth(uids),
  push: (row, now) => pushWarning(row, now),
};

/**
 * Puts the warning in every member's notification list and sets the purge date
 * in one batch: a household never gets a date without its warning. Throws when
 * the batch fails, and the next sweep warns again.
 */
export async function warnAndSchedulePurge(
  db: Firestore,
  household: DocumentReference,
  memberUserIds: string[],
  purgeAt: Date,
  now: Date,
  push: DormancyDeps["push"]
): Promise<void> {
  const rows = await Promise.all(
    memberUserIds.map(async (userId): Promise<InboxRow> => ({
      id: newInboxRowId(db),
      userId,
      senderId: null,
      category: "system",
      ...TEXTS[await noticeLocale(userId)],
      route: "/home",
      targetId: "",
      notificationType: RETENTION_NOTICE_TYPE,
    }))
  );
  const batch = db.batch();
  for (const row of rows) {
    batch.set(
      db.collection(NOTIFICATION_HISTORY).doc(row.id),
      inboxRowData(row, now)
    );
  }
  batch.update(household, {
    familyDataPurgeScheduledAt: Timestamp.fromDate(purgeAt),
    familyDataWarningAt: Timestamp.fromDate(now),
  });
  await batch.commit();
  await Promise.all(rows.map((row) => push(row, now)));
}
