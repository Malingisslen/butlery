/**
 * The open link to a recipe (BUT-681): anyone who has it can read the recipe,
 * with or without an account.
 *
 * `recipe_links/{code}` is what the page looks up. `users/{uid}/recipe_links/
 * {recipeId}` shows the owner their link. Neither holds recipe
 * text: the page reads the recipe itself, so an edit needs no copying.
 *
 * Two fields decide whether a link works, and it works only when both allow
 * it: `open` is the owner's choice, `blockedBy` lists the reasons the server
 * has for stopping it. They are kept apart so that lifting a stop can never
 * open a link its owner has closed.
 */

import { randomInt } from "crypto";
import {
  DocumentData,
  DocumentReference,
  DocumentSnapshot,
  FieldValue,
  Firestore,
  Timestamp,
  Transaction,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { hasCoarseWord } from "../moderation/coarse-words";
import { isValidDocId } from "../shared/valid-doc-id";
import { erasureUnderway } from "../social/hold-shares-on-block";
import { buildPublicCopy, isSharedWithOthers } from "./public-recipe-copy";

/** Why the server stops a link. */
export type LinkBlock = "profile_hidden" | "account_closing" | "moderator";

/** Why a recipe gets no open link. Sent to the app as the error's message. */
export type LinkRefusal =
  | "recipe-links-off"
  | "recipe-gone"
  | "recipe-shared"
  | "account-gone"
  | "link-blocked"
  | "coarse-words";

const CODE_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
export const LINK_CODE_LENGTH = 22;
const LINK_CODE = new RegExp(`^[A-Za-z0-9]{${LINK_CODE_LENGTH}}$`);

/** The landing page's site, never the app's. */
const LINK_BASE = "https://butlery.se/r/";

export function isLinkCode(value: unknown): value is string {
  return typeof value === "string" && LINK_CODE.test(value);
}

/** 22 characters of 62 are 131 bits, so a code cannot be guessed. */
export function newLinkCode(): string {
  let code = "";
  for (let i = 0; i < LINK_CODE_LENGTH; i++) code += CODE_ALPHABET[randomInt(CODE_ALPHABET.length)];
  return code;
}

export function linkUrl(code: string): string {
  return `${LINK_BASE}${code}`;
}

/** The recipe's photo as `recipePage` serves it. */
export function linkPhotoUrl(code: string): string {
  return `${linkUrl(code)}/bild`;
}

export function linkRef(db: Firestore, code: string): DocumentReference {
  return db.collection(Collections.recipeLinks).doc(code);
}

/** The owner's row. The subcollection has the same name as the top-level collection. */
export function ownerLinkRef(db: Firestore, uid: string, recipeId: string): DocumentReference {
  return db
    .collection(Collections.users)
    .doc(uid)
    .collection(Collections.recipeLinks)
    .doc(recipeId);
}

function blocksOf(data: DocumentData | undefined): string[] {
  const value = data?.blockedBy;
  return Array.isArray(value) ? value.filter((v): v is string => typeof v === "string") : [];
}

/** Whether a link document lets anyone in. Anything unreadable keeps them out. */
export function linkWorks(data: DocumentData | undefined): boolean {
  return data?.open === true && Array.isArray(data.blockedBy) && data.blockedBy.length === 0;
}

/** The server's own switch, so nothing opens before the page exists. Missing is off. */
export async function recipeLinksOn(db: Firestore): Promise<boolean> {
  const config = await db.collection("system").doc("config").get();
  return config.data()?.recipeLinksEnabled === true;
}

export interface LinkedRecipe {
  ownerId: string;
  recipeId: string;
  recipe: DocumentData;
}

/**
 * The recipe a stranger may read with [code], or null for every reason not to
 * show one. Asks the live documents and not only the link's own `blockedBy`:
 * a trigger that is late or failed must not leave a recipe readable.
 *
 * One read for a code that leads nowhere, five for one that works.
 */
export async function readLinkedRecipe(
  db: Firestore,
  code: string,
  nowMs: number = Date.now(),
): Promise<LinkedRecipe | null> {
  if (!isLinkCode(code)) return null;
  const link = (await linkRef(db, code).get()).data();
  if (!link || !linkWorks(link)) return null;
  const { ownerId, recipeId } = link;
  if (!isValidDocId(ownerId) || !isValidDocId(recipeId)) return null;
  const [recipe, profile, ...closing] = await db.getAll(
    db.collection(Collections.users).doc(ownerId).collection(Collections.recipes).doc(recipeId),
    db.collection(Collections.publicProfiles).doc(ownerId),
    ...closingRefs(db, ownerId),
  );
  const data = recipe.data();
  if (!data || isSharedWithOthers(data)) return null;
  if (!profile.exists || profile.get("isHidden") === true) return null;
  if (accountCloses(closing, nowMs)) return null;
  if (linkTexts(ownerId, recipeId, data).some(hasCoarseWord)) return null;
  return { ownerId, recipeId, recipe: data };
}

/** Every text of the recipe a stranger would read on the page. */
export function linkTexts(uid: string, recipeId: string, recipe: DocumentData): string[] {
  const copy = buildPublicCopy(uid, recipeId, recipe);
  const rows = (value: unknown) => (Array.isArray(value) ? (value as DocumentData[]) : []);
  return [
    copy.title,
    copy.yieldText,
    copy.sourceAuthor,
    ...(copy.ingredients as string[]),
    ...(copy.instructions as string[]),
    ...rows(copy.instructionSections),
    ...rows(copy.structuredIngredients).flatMap((r) => [r.name, r.raw, r.unit, r.note, r.section]),
    ...rows(copy.embeddedParts).flatMap((p) => [p.heading, p.sourceTitle]),
  ].filter((t): t is string => typeof t === "string" && t.length > 0);
}

export interface OpenLinkResult {
  refusal?: LinkRefusal;
  code?: string;
}

/**
 * Opens the owner's link to a recipe and answers its code. An open link keeps
 * its code and is written again, so that `openedAt` says it was handed out for
 * the recipe as it is now (`removeEndedLink`). A closed one gets a new code, so
 * a link its owner took back does not start working again, except when
 * [reopenCode] names it: that is Ångra.
 */
export async function openRecipeLink(
  db: Firestore,
  uid: string,
  recipeId: string,
  reopenCode: string | null,
  nowMs: number = Date.now(),
): Promise<OpenLinkResult> {
  const userRef = db.collection(Collections.users).doc(uid);
  const recipeRef = userRef.collection(Collections.recipes).doc(recipeId);
  const profileRef = db.collection(Collections.publicProfiles).doc(uid);
  const rowRef = ownerLinkRef(db, uid, recipeId);

  return db.runTransaction(async (tx): Promise<OpenLinkResult> => {
    const [recipe, user, profile, row, ...closing] = await tx.getAll(
      recipeRef,
      userRef,
      profileRef,
      rowRef,
      ...closingRefs(db, uid),
    );
    const refusal =
      !user.exists || !profile.exists || accountCloses(closing, nowMs)
        ? "account-gone"
        : refusalFor(uid, recipeId, recipe, profile, row);
    if (refusal) return { refusal };

    const stored = row.get("code");
    const old = isLinkCode(stored) ? stored : null;
    const oldLink = old ? await tx.get(linkRef(db, old)) : null;
    const keep = old !== null && oldLink?.exists === true &&
      (row.get("open") === true || reopenCode === old);
    const code = keep ? old : newLinkCode();
    const createdAt = keep ? row.get("createdAt") : FieldValue.serverTimestamp();
    const shared = {
      open: true,
      blockedBy: [],
      createdAt: createdAt instanceof Timestamp ? createdAt : FieldValue.serverTimestamp(),
      openedAt: FieldValue.serverTimestamp(),
    };
    if (oldLink?.exists && !keep) tx.delete(oldLink.ref);
    // `create` for a new code: a code that is already taken fails the call
    // instead of handing one person's link to another recipe.
    const link = { ownerId: uid, recipeId, ...shared };
    if (keep) tx.set(linkRef(db, code), link);
    else tx.create(linkRef(db, code), link);
    tx.set(rowRef, { code, ...shared });
    return { code };
  });
}

/** The two documents that say an account is on its way out. */
function closingRefs(db: Firestore, uid: string): [DocumentReference, DocumentReference] {
  return [
    db.collection(Collections.accountDeletionRequests).doc(uid),
    db.collection(Collections.erasuresInProgress).doc(uid),
  ];
}

/**
 * The days a deletion can still be taken back count too: the app keeps the
 * owner on the waiting page then, so they cannot close a link themselves.
 */
function accountCloses(closing: DocumentSnapshot[], nowMs: number): boolean {
  const [request, marker] = closing;
  return request.exists || erasureUnderway(marker, nowMs);
}

function refusalFor(
  uid: string,
  recipeId: string,
  recipe: DocumentSnapshot,
  profile: DocumentSnapshot,
  row: DocumentSnapshot,
): LinkRefusal | undefined {
  // Before the recipe's own checks: a stopped link stays stopped whatever the
  // recipe says now.
  // Only the moderator's stop is taken from the row: the other two are read
  // live, so one left behind by a run that failed does not hold the link.
  const moderated = blocksOf(row.data()).includes("moderator" satisfies LinkBlock);
  if (profile.get("isHidden") === true || moderated) return "link-blocked";
  const data = recipe.data();
  if (!data) return "recipe-gone";
  if (isSharedWithOthers(data)) return "recipe-shared";
  if (linkTexts(uid, recipeId, data).some(hasCoarseWord)) return "coarse-words";
  return undefined;
}

/** The case that stopped a link, or null when no moderator has. */
export function moderatorCaseOf(data: DocumentData | undefined): string | null {
  if (!blocksOf(data).includes("moderator" satisfies LinkBlock)) return null;
  return typeof data?.caseId === "string" ? data.caseId : null;
}

/** Stops a link for [caseId]. Takes both its documents, read in [tx]. */
export function stageModeratorStop(tx: Transaction, docs: DocumentSnapshot[], caseId: string): void {
  for (const doc of docs) {
    if (!doc.exists) continue;
    const blockedBy = [...new Set([...blocksOf(doc.data()), "moderator" satisfies LinkBlock])];
    tx.update(doc.ref, { blockedBy, caseId });
  }
}

/** Lifts a moderator's stop. */
export function releaseModeratorStop(tx: Transaction, docs: DocumentSnapshot[]): void {
  for (const doc of docs) {
    if (!doc.exists) continue;
    tx.update(doc.ref, {
      blockedBy: blocksOf(doc.data()).filter((b) => b !== "moderator"),
      caseId: FieldValue.delete(),
    });
  }
}

/** Closes the owner's link. True when there was one to close. Never refuses. */
export async function closeOwnRecipeLink(
  db: Firestore,
  uid: string,
  recipeId: string,
): Promise<boolean> {
  const rowRef = ownerLinkRef(db, uid, recipeId);
  return db.runTransaction(async (tx) => {
    const row = await tx.get(rowRef);
    if (!row.exists) return false;
    const code = row.get("code");
    const link = isLinkCode(code) ? await tx.get(linkRef(db, code)) : null;
    if (row.get("open") !== true && link?.get("open") !== true) return false;
    tx.update(rowRef, { open: false });
    if (link?.exists) tx.update(link.ref, { open: false });
    return true;
  });
}

/**
 * Whether a recipe write ends its link: the recipe is gone, or other people
 * now have a part in it, who never agreed to show it to everyone.
 */
export function endsRecipeLink(
  before: DocumentData | null,
  after: DocumentData | null,
): boolean {
  if (!before) return false;
  if (!after) return true;
  return isSharedWithOthers(after) && !isSharedWithOthers(before);
}

/**
 * Removes the link a recipe write ended. Events come late and more than once,
 * so a link opened after [eventMs] is left alone: its owner made it for the
 * recipe as it was afterwards. A stopped link's row stays, closed, while the
 * recipe exists or can come back from the trash, so that neither gets it out
 * of the stop.
 */
export async function removeEndedLink(
  db: Firestore,
  uid: string,
  recipeId: string,
  eventMs: number,
): Promise<boolean> {
  const rowRef = ownerLinkRef(db, uid, recipeId);
  const userRef = db.collection(Collections.users).doc(uid);
  return db.runTransaction(async (tx) => {
    const row = await tx.get(rowRef);
    if (!row.exists) return false;
    const openedAt = row.get("openedAt");
    if (openedAt instanceof Timestamp && openedAt.toMillis() > eventMs) return false;
    const code = row.get("code");
    const link = isLinkCode(code) ? await tx.get(linkRef(db, code)) : null;
    const keepRow =
      blocksOf(row.data()).length > 0 &&
      (
        await tx.getAll(
          userRef.collection(Collections.recipes).doc(recipeId),
          userRef.collection("trash").doc(recipeId),
        )
      ).some((doc) => doc.exists);
    if (keepRow) {
      tx.update(rowRef, { open: false });
      if (link?.exists) tx.update(link.ref, { open: false });
      return true;
    }
    tx.delete(rowRef);
    if (link?.exists) tx.delete(link.ref);
    return true;
  });
}

/**
 * Brings every link of [uid] in step with the account: stopped while a
 * moderator hides the profile, and while the account is being deleted. The
 * account is read again beside each link, so events that arrive in the wrong
 * order end on the account as it is.
 */
export async function syncLinksWithOwner(
  db: Firestore,
  uid: string,
  nowMs: number = Date.now(),
): Promise<number> {
  const profileRef = db.collection(Collections.publicProfiles).doc(uid);
  const rows = await db
    .collection(Collections.users)
    .doc(uid)
    .collection(Collections.recipeLinks)
    .select()
    .get();
  let changed = 0;
  for (const { ref } of rows.docs) {
    changed += await db.runTransaction(async (tx) => {
      const [profile, row, ...closing] = await tx.getAll(profileRef, ref, ...closingRefs(db, uid));
      if (!row.exists) return 0;
      const stops: Array<[LinkBlock, boolean]> = [
        ["profile_hidden", profile.get("isHidden") === true],
        ["account_closing", accountCloses(closing, nowMs)],
      ];
      const before = blocksOf(row.data());
      if (stops.every(([reason, on]) => before.includes(reason) === on)) return 0;
      const blockedBy = [
        ...before.filter((b) => !stops.some(([reason]) => reason === b)),
        ...stops.filter(([, on]) => on).map(([reason]) => reason),
      ];
      const code = row.get("code");
      const link = isLinkCode(code) ? await tx.get(linkRef(db, code)) : null;
      tx.update(ref, { blockedBy });
      if (link?.exists) tx.update(link.ref, { blockedBy });
      return 1;
    });
  }
  return changed;
}

const ERASE_PAGE = 500;

/** Erases the public half of [uid]'s links; the owner's rows go with `users/{uid}`. */
export async function deleteRecipeLinks(db: Firestore, uid: string): Promise<boolean> {
  for (;;) {
    const links = await db
      .collection(Collections.recipeLinks)
      .where("ownerId", "==", uid)
      .limit(ERASE_PAGE)
      .get();
    if (links.empty) return true;
    const batch = db.batch();
    for (const link of links.docs) batch.delete(link.ref);
    await batch.commit();
  }
}
