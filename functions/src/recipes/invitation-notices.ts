/**
 * What an invited person and the recipe's owner are told, with the text fixed
 * here: they need not be friends, so no text of the sender's goes out as a
 * notice.
 */

import { createHash } from "crypto";
import { Firestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { InboxRow } from "../notifications/recipient-inbox";
import { hashUid } from "../shared/hash-uid";
import { NotificationLocale, readRecipientLocale } from "../shared/notification-locale";
import { buildNotificationPayload } from "../shared/notification-payload";
import { NotificationCategory, sendPushToUserRespectingPreferences } from "../shared/preference-aware-push";
import { shownName } from "./recipe-invitation-store";

export type InvitationNoticeKind =
  /** Someone invited them. */
  | "invited"
  /** The owner took the invitation back; they keep a copy. */
  | "withdrawn"
  /** It ended for a reason that is not said; they keep a copy. */
  | "ended"
  /** It ended and there is nothing to keep. */
  | "gone"
  /** Someone sent them a copy of a recipe. */
  | "copied"
  /** To the owner: an invited person suggests a change. */
  | "suggested"
  /** To the owner: they put a newer version in its place. */
  | "suggestion_replaced"
  /** To the invited person: the owner took the suggestion in. */
  | "suggestion_used"
  /** To the invited person: the owner turned it down. */
  | "suggestion_dismissed";

const TYPE_OF: Record<InvitationNoticeKind, string> = {
  invited: "recipe_invitation",
  withdrawn: "recipe_invitation_ended",
  ended: "recipe_invitation_ended",
  gone: "recipe_invitation_ended",
  copied: "recipe_shared",
  suggested: "recipe_suggestion",
  suggestion_replaced: "recipe_suggestion",
  suggestion_used: "recipe_suggestion_decided",
  suggestion_dismissed: "recipe_suggestion_decided",
};

/** The switch in the recipient's settings that a type is sorted under. */
const categoryOf = (kind: InvitationNoticeKind): "recipes" | "collaboration" =>
  kind === "copied" ? "recipes" : "collaboration";

interface Words {
  title: string;
  body: string;
}

const MAX_NAME = 60;
const MAX_TITLE = 100;

function cut(value: string, max: number): string {
  return Array.from(value).slice(0, max).join("");
}

/** As `TagDetailActions.genitive` in the app. */
function genitive(name: string): string {
  return /[sxz]$/i.test(name.trimEnd()) ? name : `${name}s`;
}

const UNNAMED: Record<NotificationLocale, { person: string; recipe: string }> = {
  sv: { person: "Någon", recipe: "Receptet" },
  en: { person: "Someone", recipe: "The recipe" },
};

const TEXTS: Record<
  NotificationLocale,
  Record<InvitationNoticeKind, (name: string, recipe: string) => Words>
> = {
  sv: {
    invited: (name, recipe) => ({
      title: `${name} bjuder in dig till ett recept`,
      body: recipe,
    }),
    withdrawn: (name, recipe) => ({
      title: `${name} har dragit tillbaka inbjudan`,
      body: `${recipe} är nu din egen kopia. Den följer inte längre ${genitive(name)} ändringar.`,
    }),
    ended: (_name, recipe) => ({
      title: "Receptet är nu ditt eget",
      body: `Inbjudan till ${recipe} har upphört. Du har kvar receptet som en egen kopia.`,
    }),
    gone: (_name, recipe) => ({
      title: "Receptet finns inte längre",
      body: `${recipe} går inte längre att öppna.`,
    }),
    copied: (name, recipe) => ({
      title: `${name} har delat ett recept med dig`,
      body: recipe,
    }),
    suggested: (name, recipe) => ({ title: `${name} föreslår en ändring`, body: recipe }),
    suggestion_replaced: (name, recipe) => ({ title: `${name} har uppdaterat sitt förslag`, body: recipe }),
    suggestion_used: (name, recipe) => ({ title: `${name} har använt ditt förslag`, body: recipe }),
    suggestion_dismissed: (name, recipe) => ({ title: `${name} har avvisat ditt förslag`, body: recipe }),
  },
  en: {
    invited: (name, recipe) => ({
      title: `${name} invites you to a recipe`,
      body: recipe,
    }),
    withdrawn: (name, recipe) => ({
      title: `${name} has taken back the invitation`,
      body: `${recipe} is now your own copy. It no longer follows ${name}'s changes.`,
    }),
    ended: (_name, recipe) => ({
      title: "The recipe is now your own",
      body: `The invitation to ${recipe} has ended. You keep the recipe as your own copy.`,
    }),
    gone: (_name, recipe) => ({
      title: "The recipe is gone",
      body: `${recipe} can no longer be opened.`,
    }),
    copied: (name, recipe) => ({
      title: `${name} has shared a recipe with you`,
      body: recipe,
    }),
    suggested: (name, recipe) => ({ title: `${name} suggests a change`, body: recipe }),
    suggestion_replaced: (name, recipe) => ({ title: `${name} has updated their suggestion`, body: recipe }),
    suggestion_used: (name, recipe) => ({ title: `${name} has used your suggestion`, body: recipe }),
    suggestion_dismissed: (name, recipe) => ({ title: `${name} has dismissed your suggestion`, body: recipe }),
  },
};

export function noticeText(
  kind: InvitationNoticeKind,
  locale: NotificationLocale,
  senderName: string,
  recipeTitle: string,
): Words {
  const unnamed = UNNAMED[locale];
  return TEXTS[locale][kind](
    senderName === shownName(null) ? unnamed.person : cut(senderName, MAX_NAME),
    // An ending tried again after the recipe and its copies are gone has no title.
    recipeTitle === "" ? unnamed.recipe : cut(recipeTitle, MAX_TITLE),
  );
}

export interface NoticeInput {
  kind: InvitationNoticeKind;
  userId: string;
  /** Null once the owner's account is being erased. */
  senderId: string | null;
  senderName: string;
  recipeTitle: string;
  /** The recipe to open, or the share for "copied"; "" when there is none. */
  targetId: string;
  locale: NotificationLocale;
  /** Makes the row id: the same event told twice is one row. */
  eventKey: string;
}

export function buildInvitationNotice(input: NoticeInput): InboxRow {
  const words = noticeText(input.kind, input.locale, input.senderName, input.recipeTitle);
  const id = createHash("sha256")
    .update(`${input.eventKey}\n${input.userId}\n${input.kind}`)
    .digest("hex")
    .slice(0, 40);
  return {
    id: `ri_${id}`,
    userId: input.userId,
    senderId: input.senderId,
    category: categoryOf(input.kind),
    title: words.title,
    body: words.body,
    route: input.targetId === "" ? "/home" : "/recipe",
    targetId: input.targetId,
    notificationType: TYPE_OF[input.kind],
  };
}

/** Swedish when the choice cannot be read: a notice must not stop the work it tells of. */
export async function noticeLocale(userId: string): Promise<NotificationLocale> {
  try {
    return (await readRecipientLocale(userId)) ?? "sv";
  } catch {
    return "sv";
  }
}

export type NoticePush = (row: InboxRow) => Promise<void>;

/** Best effort, once the row is saved: the row in the list is what must not be lost. */
export const pushInvitationNotice: NoticePush = async (row) => {
  try {
    await sendPushToUserRespectingPreferences(
      row.userId,
      { title: row.title, body: row.body },
      row.category as NotificationCategory,
      buildNotificationPayload({
        route: row.route,
        targetId: row.targetId,
        notificationType: row.notificationType,
        additionalData: { notificationId: row.id },
      }),
    );
  } catch (err) {
    logger.warn("[recipe-invitations] push failed", {
      user_hash: hashUid(row.userId),
      errCode: (err as { code?: number | string } | null)?.code ?? null,
    });
  }
};

/** A person's public name, "?" when there is none. */
export async function ownerDisplayName(db: Firestore, userId: string): Promise<string> {
  const snap = await db.collection("public_profiles").doc(userId).get();
  return shownName(snap.get("displayName"));
}
