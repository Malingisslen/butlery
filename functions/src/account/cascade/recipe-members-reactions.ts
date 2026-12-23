import { DocumentReference, FieldPath, FieldValue, Firestore, Query, QueryDocumentSnapshot, WriteBatch } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { hashUid } from "../../shared/hash-uid";
import { scrubRows, scrubWithOneReread, cappedReread } from "./core";
import { scrubCommentField } from "./comments-ratings";

/**
 * Cap on one erasure's sweep of OTHER people's recipes that list this user in
 * `socialData.memberPermissions`. Declines rather than truncates, like the
 * sibling caps: the recipe create and update rules let an owner write any
 * uid into that map on their own recipes, so the row count is not this
 * user's own doing.
 */
export const MAX_RECIPE_MEMBER_SWEEP_ROWS = 2000;

/** True for a document in one of the erased user's own subcollections. */
function isInOwnAccount(
  ref: DocumentReference,
  uid: string,
): boolean {
  const owner = ref.parent.parent;
  return (
    owner !== null &&
    owner.id === uid &&
    owner.parent.id === "users" &&
    owner.parent.parent === null
  );
}

/**
 * BUT-2272: take the erased uid out of other people's shared recipes — the
 * `socialData.memberPermissions` key that found the recipe, and the
 * `socialData.grants` key beside it. The recipe stays; it belongs to its owner.
 *
 * Both keys are addressed with `FieldPath`, never a dotted string built from
 * the uid. The user's own recipes are skipped: `deleteRecipes` removes them in
 * tier 1, and an update on a document deleted underneath it rejects the whole
 * chunk.
 */
export async function scrubRecipeMemberPermissions(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  return scrubMemberKey(
    db,
    uid,
    db
      .collectionGroup("recipes")
      .where(
        new FieldPath("socialData", "memberPermissions", uid),
        "!=",
        null,
      ),
    "scrubRecipeMemberPermissions",
    { rowsMayVanish: false },
  );
}

/**
 * BUT-2651: the same key on the members' copies in other people's accounts.
 * The trigger rewrites a copy when its recipe is scrubbed, but the erasure
 * does not rest on a trigger having run.
 */
export async function scrubMemberRecipeCopies(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  return scrubMemberKey(
    db,
    uid,
    db
      .collectionGroup("member_recipes")
      .where(
        new FieldPath("socialData", "memberPermissions", uid),
        "!=",
        null,
      ),
    "scrubMemberRecipeCopies",
    // The recipe scrub just before makes the trigger delete every copy whose
    // last member was this user, while this runs.
    { rowsMayVanish: true },
  );
}

async function scrubMemberKey(
  db: Firestore,
  uid: string,
  naming: Query,
  label: string,
  options: { rowsMayVanish: boolean },
): Promise<boolean> {
  const mutate = (batch: WriteBatch, doc: QueryDocumentSnapshot) => {
    batch.update(
      doc.ref,
      new FieldPath("socialData", "memberPermissions", uid),
      FieldValue.delete(),
      new FieldPath("socialData", "grants", uid),
      FieldValue.delete(),
    );
  };
  const read = () => naming.limit(MAX_RECIPE_MEMBER_SWEEP_ROWS + 1).get();
  const snap = await read();

  if (snap.size > MAX_RECIPE_MEMBER_SWEEP_ROWS) {
    logger.error(
      "[deletion-cascade] implausible recipe member count; not sweeping",
      { uidHash: hashUid(uid), label, rows: snap.size },
    );
    return false;
  }
  const othersRecipe = (doc: QueryDocumentSnapshot) =>
    !isInOwnAccount(doc.ref, uid);
  const rows = snap.docs.filter(othersRecipe);
  if (rows.length === 0) return true;

  try {
    if (options.rowsMayVanish) {
      await scrubRows(db, rows, mutate, label);
    } else {
      await scrubWithOneReread(
        db,
        rows,
        cappedReread(read, MAX_RECIPE_MEMBER_SWEEP_ROWS, label, othersRecipe),
        mutate,
        label,
      );
    }
  } catch (err) {
    logger.error("[deletion-cascade] recipe member scrub failed", {
      uidHash: hashUid(uid),
      label,
      rows: rows.length,
      errCode: (err as { code?: number | string }).code ?? null,
      errName: err instanceof Error ? err.name : typeof err,
    });
    return false;
  }

  logger.info("[deletion-cascade] recipe member scrub", {
    uidHash: hashUid(uid),
    label,
    rows: rows.length,
  });
  return true;
}

/**
 * BUT-2115: the reaction keys `recipe_comments.reactions` and
 * `messages.reactions` may hold. One list
 * with `reactionKeys()` in firestore.rules and `kReactionEmojis` in
 * emoji_reaction_picker.dart; a functions test parses all three.
 */
export const COMMENT_REACTION_KEYS = [
  "thumbs_up",
  "heart",
  "fire",
  "laughing",
  "yum",
  "thinking",
] as const;

/** Per-key cap for `scrubCommentReactions`, declining like the BUT-2112 caps. */
export const MAX_COMMENT_REACTION_SWEEP_ROWS = 2000;

/**
 * BUT-2115: take the erased uid out of every reaction list on other people's
 * comments. `arrayRemove` leaves the other reactors in place. A key that
 * declines or fails does not stop the others, and fails the step.
 */
export async function scrubCommentReactions(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  let ok = true;
  for (const key of COMMENT_REACTION_KEYS) {
    const swept = await scrubCommentField(
      db,
      uid,
      "recipe_comments",
      {
        field: `reactions.${key}`,
        op: "array-contains",
        cap: MAX_COMMENT_REACTION_SWEEP_ROWS,
      },
      { [`reactions.${key}`]: FieldValue.arrayRemove(uid) },
      `scrubCommentReactions:${key}`,
    );
    if (!swept) ok = false;
  }
  return ok;
}

/** Per-key cap for `scrubMessageReactions`, declining like the comment cap. */
export const MAX_MESSAGE_REACTION_SWEEP_ROWS = 2000;

/**
 * BUT-2398: take the erased uid out of every reaction list on chat messages.
 * The rules admit the same keys as on comments. `arrayRemove` leaves the other
 * reactors in place. A key that declines or fails does not stop the others,
 * and fails the step.
 */
export async function scrubMessageReactions(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  let ok = true;
  for (const key of COMMENT_REACTION_KEYS) {
    const swept = await scrubCommentField(
      db,
      uid,
      "messages",
      {
        field: `reactions.${key}`,
        op: "array-contains",
        cap: MAX_MESSAGE_REACTION_SWEEP_ROWS,
      },
      { [`reactions.${key}`]: FieldValue.arrayRemove(uid) },
      `scrubMessageReactions:${key}`,
    );
    if (!swept) ok = false;
  }
  return ok;
}
