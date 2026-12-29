/**
 * What follows a write to `recipe_suggestions/{id}`.
 *
 * Notices, for people invited to the recipe: the owner is told of a new or a
 * replaced suggestion, the suggester that theirs was used or dismissed. The
 * two need not be friends, so the client route (`mayNotify`) cannot carry
 * them, and the text is fixed here. Only while the suggester holds a live
 * reading copy: a member of a shared recipe gets none, and an invitation that
 * ends dismisses the suggestion in the transaction that takes the copy.
 *
 * Photos: a file no version of the suggestion shows any more is deleted
 * (`suggestion-photos.ts`), whoever made the suggestion.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { DocumentSnapshot, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { logger } from "firebase-functions/logger";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { deleteDroppedSuggestionPhotos } from "../cleanup/suggestion-photos";
import { InboxRow, pairIsOverDailyCap, stageInboxRow } from "../notifications/recipient-inbox";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { logCascadeAbandoned } from "../shared/cascade-abandoned";
import { isCascadeEventExpired } from "../shared/with-timeout";
import { erasureUnderway } from "../social/hold-shares-on-block";
import {
  InvitationNoticeKind,
  NoticePush,
  buildInvitationNotice,
  noticeLocale,
  ownerDisplayName,
  pushInvitationNotice,
} from "./invitation-notices";
import { Data } from "./invited-recipe-copy";
import { blockRef, copyRef } from "./recipe-invitation-store";
import { eventMillis } from "./sync-invited-recipes";

export interface SuggestionWrite {
  suggestionId: string;
  before: Data | null;
  after: Data | null;
  /** The same for every delivery of one event. */
  eventId: string;
  atMs: number;
}

type SuggestionNoticeKind = Extract<
  InvitationNoticeKind,
  "suggested" | "suggestion_replaced" | "suggestion_used" | "suggestion_dismissed"
>;

export type SuggestionNoticeOutcome = "none" | "no_live_copy" | "over_daily_cap" | "not_sent" | "sent";

function millis(value: unknown): number | null {
  return value instanceof Timestamp ? value.toMillis() : null;
}

/** What the write means to the other person, or null. Pure. */
export function suggestionNoticeKind(
  before: Data | null,
  after: Data | null,
): SuggestionNoticeKind | null {
  if (!after) return null;
  if (!before) return after.status === "pending" ? "suggested" : null;
  if (before.status !== "pending") return null;
  switch (after.status) {
    case "accepted":
      return "suggestion_used";
    case "dismissed":
      return "suggestion_dismissed";
    case "pending":
      return millis(before.replacedAt) !== millis(after.replacedAt) ? "suggestion_replaced" : null;
    default:
      return null;
  }
}

/**
 * Whether [copy] was held when the event happened. A copy accepted since
 * belongs to a later invitation than the one the suggestion was made on.
 */
function wasLive(copy: DocumentSnapshot, atMs: number): boolean {
  const acceptedAt = copy.exists ? millis(copy.get("acceptedAt")) : null;
  return copy.exists && copy.get("state") === "active" && (acceptedAt === null || acceptedAt <= atMs);
}

/** Dependency-injected core, exposed for the emulator integration test. */
export async function tellAboutSuggestion(
  db: Firestore,
  write: SuggestionWrite,
  push: NoticePush = pushInvitationNotice,
): Promise<SuggestionNoticeOutcome> {
  const { suggestionId, before, after, eventId, atMs } = write;
  const kind = suggestionNoticeKind(before, after);
  if (!kind || !after) return "none";
  const { ownerId, suggesterId, recipeId } = after;
  if (!isValidDocId(ownerId) || !isValidDocId(suggesterId) || !isValidDocId(recipeId)) return "none";
  // Two ids that each fit can together be too long for one, which would throw on every retry.
  if (!isValidDocId(`${ownerId}_${recipeId}`)) return "none";

  const copyDoc = copyRef(db, suggesterId, ownerId, recipeId);
  const copy = await copyDoc.get();
  if (!wasLive(copy, atMs)) return "no_live_copy";

  const toOwner = kind === "suggested" || kind === "suggestion_replaced";
  const [userId, senderId] = toOwner ? [ownerId, suggesterId] : [suggesterId, ownerId];
  if (await pairIsOverDailyCap(senderId, userId, db)) return "over_daily_cap";

  const [senderName, locale] = await Promise.all([ownerDisplayName(db, senderId), noticeLocale(userId)]);
  // The owner's title, from the server's copy: the suggestion's own is the
  // suggester's text.
  const title: unknown = copy.get("core.title");
  const notice = buildInvitationNotice({
    kind,
    userId,
    senderId,
    senderName,
    recipeTitle: typeof title === "string" ? title : "",
    targetId: recipeId,
    locale,
    eventKey: `${suggestionId}\n${eventId}`,
  });
  if (!(await saveOnce(db, write, copyDoc, [ownerId, suggesterId], notice))) return "not_sent";
  await push(notice);
  return "sent";
}

/**
 * Writes the row unless an earlier delivery did, or what it tells of no longer
 * stands. A block gives none: it would come from the person just blocked.
 */
async function saveOnce(
  db: Firestore,
  write: SuggestionWrite,
  copyDoc: FirebaseFirestore.DocumentReference,
  [ownerId, suggesterId]: [string, string],
  notice: InboxRow,
): Promise<boolean> {
  const erasures = db.collection(Collections.erasuresInProgress);
  return db.runTransaction(async (tx) => {
    const [row, suggestion, copy, blockedByOwner, blockedBySuggester, ownerMarker, suggesterMarker] =
      await tx.getAll(
        db.collection("notification_history").doc(notice.id),
        db.collection(Collections.recipeSuggestions).doc(write.suggestionId),
        copyDoc,
        blockRef(db, ownerId, suggesterId),
        blockRef(db, suggesterId, ownerId),
        erasures.doc(ownerId),
        erasures.doc(suggesterId),
      );
    if (
      row.exists ||
      !suggestion.exists ||
      suggestion.get("status") !== write.after?.status ||
      !wasLive(copy, write.atMs) ||
      blockedByOwner.exists ||
      blockedBySuggester.exists ||
      erasureUnderway(ownerMarker) ||
      erasureUnderway(suggesterMarker)
    ) {
      return false;
    }
    stageInboxRow(db, tx, notice);
    return true;
  });
}

export interface SuggestionWriteSteps {
  tell: (write: SuggestionWrite) => Promise<SuggestionNoticeOutcome>;
  dropPhotos: (write: SuggestionWrite) => Promise<unknown>;
}

/** Neither step waits for the other to succeed; a failure of either is thrown, so the trigger runs again. */
export async function handleSuggestionWritten(
  steps: SuggestionWriteSteps,
  write: SuggestionWrite,
): Promise<void> {
  const [told, dropped] = await Promise.allSettled([steps.tell(write), steps.dropPhotos(write)]);
  if (told.status === "fulfilled" && told.value !== "none") {
    logger.info("[onRecipeSuggestionWritten] notice", {
      suggestionId: write.suggestionId, outcome: told.value,
    });
  }
  for (const result of [told, dropped]) {
    if (result.status === "rejected") throw result.reason;
  }
}

export const onRecipeSuggestionWritten = onDocumentWritten(
  // retry: a lost notice or photo cleanup would otherwise not be run again.
  { document: `${Collections.recipeSuggestions}/{suggestionId}`, retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onRecipeSuggestionWritten", event.time);
      return;
    }
    const db = getFirestore();
    await handleSuggestionWritten(
      {
        tell: (write) => tellAboutSuggestion(db, write),
        dropPhotos: ({ suggestionId, before, after }) =>
          deleteDroppedSuggestionPhotos({ db, bucket: getStorage().bucket() }, suggestionId, before, after),
      },
      {
        suggestionId: event.params.suggestionId,
        before: event.data?.before?.data() ?? null,
        after: event.data?.after?.data() ?? null,
        eventId: event.id,
        atMs: eventMillis(event.time),
      },
    );
  },
);
