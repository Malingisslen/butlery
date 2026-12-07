/**
 * Hushållet del 1 (vägval 5): the link between a group-linked household and
 * its group's chat, `households/{hid}.conversationId` and
 * `conversations/{cid}.householdId`. Clients cannot write either field
 * (`firestore.rules`); this module is their only writer, and it writes both
 * in one transaction so they never disagree.
 *
 * A household links to the chat of the group it is linked to: the
 * `chat_groups` document whose `sourceCategoryId`/`sourceCategoryOwnerId`
 * equal the household's `sourceGroupId`/`sourceGroupOwnerId`, the same pair
 * `ensureCategoryChat` finds a chat by. It links only when everyone in the
 * chat is a member of the household. Nothing else on
 * either document is written: not participants, not membership, not
 * `updatedAt`.
 */

import { logger } from "firebase-functions/logger";
import {
  DocumentData,
  FieldValue,
  Firestore,
  Transaction,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import {
  GroupRef,
  isOwnedLink,
  linkedHouseholdsQuery,
  memberIdsOf,
} from "./group-household";

export interface LinkHouseholdSide {
  memberUserIds: string[];
  conversationId: string | null;
  /** The household carries an owned group link (`isOwnedLink`). */
  groupLinked: boolean;
}

export interface LinkConversationSide {
  id: string;
  participantIds: string[];
  householdId: string | null;
}

export interface HouseholdChatLinkInput {
  householdId: string;
  /** Null when the household document does not exist. */
  household: LinkHouseholdSide | null;
  /** The group chat's conversation, when the group has a chat and it exists. */
  chat: LinkConversationSide | null;
  /**
   * The conversation the household points at now, when that is not [chat]
   * and it exists.
   */
  previous: LinkConversationSide | null;
}

export interface HouseholdChatLinkPlan {
  /**
   * New `conversationId` for the household: a conversation id, null to remove
   * the field, undefined to leave it.
   */
  household?: string | null;
  /** `householdId` per conversation: the household id, or null to remove it. */
  conversations: { conversationId: string; householdId: string | null }[];
}

/** What the two link fields must become. Pure. */
export function planHouseholdChatLink(
  input: HouseholdChatLinkInput,
): HouseholdChatLinkPlan {
  const { householdId, household, chat, previous } = input;
  // A conversation already linked to another household is left to that one.
  const linkable = household !== null && household.groupLinked &&
    chat !== null &&
    chat.participantIds.length > 0 &&
    chat.participantIds.every((u) => household.memberUserIds.includes(u)) &&
    (chat.householdId === null || chat.householdId === householdId);
  const wanted = linkable ? (chat as LinkConversationSide).id : null;

  const plan: HouseholdChatLinkPlan = { conversations: [] };
  if (household !== null && household.conversationId !== wanted) {
    plan.household = wanted;
  }
  if (chat !== null) {
    if (linkable && chat.householdId !== householdId) {
      plan.conversations.push({ conversationId: chat.id, householdId });
    } else if (!linkable && chat.householdId === householdId) {
      plan.conversations.push({ conversationId: chat.id, householdId: null });
    }
  }
  if (previous !== null && previous.id !== chat?.id &&
      previous.householdId === householdId) {
    plan.conversations.push({ conversationId: previous.id, householdId: null });
  }
  return plan;
}

export function isEmptyLinkPlan(plan: HouseholdChatLinkPlan): boolean {
  return plan.household === undefined && plan.conversations.length === 0;
}

function stringIds(raw: unknown): string[] {
  return Array.isArray(raw)
    ? (raw as unknown[]).filter((u): u is string => typeof u === "string")
    : [];
}

function validIdOrNull(raw: unknown): string | null {
  return isValidDocId(raw) ? raw : null;
}

/** The household's owned group link, or null. */
export function groupRefOfHousehold(
  data: DocumentData | undefined,
): GroupRef | null {
  const ownerId = data?.sourceGroupOwnerId;
  const groupId = data?.sourceGroupId;
  if (!isValidDocId(ownerId) || !isValidDocId(groupId)) return null;
  const ref = { ownerId, groupId };
  return isOwnedLink(data, ref) ? ref : null;
}

/** The household side of the planner input, as stored. */
export function linkHouseholdSide(
  data: DocumentData | undefined,
  memberUserIds: string[] = memberIdsOf(data),
  groupLinked: boolean = groupRefOfHousehold(data) !== null,
): LinkHouseholdSide {
  return {
    memberUserIds,
    conversationId: validIdOrNull(data?.conversationId),
    groupLinked,
  };
}

export function linkConversationSide(
  id: string,
  data: DocumentData | undefined,
): LinkConversationSide {
  return {
    id,
    participantIds: stringIds(data?.participantIds),
    householdId: validIdOrNull(data?.householdId),
  };
}

/**
 * Stages [plan]'s writes on [tx]. Only conversations in [existing] are
 * written: `update` on a missing document fails the whole transaction.
 */
export function stageHouseholdChatLink(
  tx: Transaction,
  db: Firestore,
  householdId: string,
  plan: HouseholdChatLinkPlan,
  existing: Set<string>,
  householdExists: boolean,
): void {
  if (plan.household !== undefined && householdExists) {
    tx.update(db.collection(Collections.households).doc(householdId), {
      conversationId: plan.household ?? FieldValue.delete(),
    });
  }
  for (const c of plan.conversations) {
    if (!existing.has(c.conversationId)) continue;
    tx.update(db.collection(Collections.conversations).doc(c.conversationId), {
      householdId: c.householdId ?? FieldValue.delete(),
    });
  }
}

/**
 * Brings one household's link in line with its group's chat, in one
 * transaction. [previousConversationId] names a conversation the household
 * pointed at before it was deleted, so that conversation is unlinked too.
 */
export async function syncHouseholdChatLink(
  db: Firestore,
  householdId: string,
  previousConversationId?: string,
): Promise<HouseholdChatLinkPlan> {
  const householdRef = db.collection(Collections.households).doc(householdId);
  return db.runTransaction(async (tx) => {
    const householdSnap = await tx.get(householdRef);
    const householdData = householdSnap.exists ?
      householdSnap.data() :
      undefined;
    const ref = groupRefOfHousehold(householdData);

    let chatId: string | null = null;
    if (ref !== null) {
      const chats = await tx.get(
        db.collection(Collections.chatGroups)
          .where("sourceCategoryId", "==", ref.groupId)
          .where("sourceCategoryOwnerId", "==", ref.ownerId)
          .limit(1),
      );
      chatId = validIdOrNull(chats.docs[0]?.get("conversationId"));
    }
    const previousId = validIdOrNull(householdData?.conversationId) ??
      validIdOrNull(previousConversationId);

    const ids = [...new Set([chatId, previousId])]
      .filter((id): id is string => id !== null);
    const snaps = await Promise.all(
      ids.map((id) =>
        tx.get(db.collection(Collections.conversations).doc(id))),
    );
    const sides = new Map<string, LinkConversationSide>();
    for (const snap of snaps) {
      if (snap.exists) {
        sides.set(snap.id, linkConversationSide(snap.id, snap.data()));
      }
    }

    const plan = planHouseholdChatLink({
      householdId,
      household: householdSnap.exists ? linkHouseholdSide(householdData) : null,
      chat: chatId !== null ? sides.get(chatId) ?? null : null,
      previous: previousId !== null && previousId !== chatId ?
        sides.get(previousId) ?? null :
        null,
    });
    stageHouseholdChatLink(
      tx, db, householdId, plan, new Set(sides.keys()), householdSnap.exists,
    );
    return plan;
  });
}

/**
 * Links every household linked to [ref] with the group's chat. Called after
 * the chat is found or created and after a member joins the household. A
 * failure is logged, not thrown: the link is metadata the caller's own work
 * does not depend on, and the next call for the group tries again.
 */
export async function linkGroupHouseholdChat(
  db: Firestore,
  ref: GroupRef,
): Promise<void> {
  const logFailure = (e: unknown) =>
    logger.error("[householdChatLink] link failed", {
      groupId: ref.groupId,
      errCode: (e as { code?: number | string } | null)?.code ?? "unknown",
      errName: (e as Error | null)?.name,
    });
  let linked;
  try {
    linked = (await linkedHouseholdsQuery(db, ref).get()).docs
      .filter((d) => isOwnedLink(d.data(), ref));
  } catch (e) {
    logFailure(e);
    return;
  }
  // One household's failure does not skip the next.
  for (const household of linked) {
    try {
      await syncHouseholdChatLink(db, household.id);
    } catch (e) {
      logFailure(e);
    }
  }
}
