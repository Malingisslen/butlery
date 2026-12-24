/**
 * BUT-1842: a server-side TEXT copy of what a report points at, so the
 * moderator still sees what was reported after its author edits or deletes it.
 *
 * Malin's call, 2026-10-09: the server keeps the copy, text only (no images).
 *
 * Every field the client wrote on the report is untrusted: `contentType`,
 * `contentId` and `contentOwnerId` choose WHICH document the Admin SDK reads.
 * So the copy is kept only when the reporter could have read that document
 * themselves under `firestore.rules` — otherwise a forged report would have the
 * server preserve somebody else's private text.
 *
 * The copy carries no `reporterId`.
 */

import { DocumentData, DocumentReference, FieldValue, Firestore, Timestamp, Transaction } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { Collections } from "../shared/collections";
import { isValidDocId } from "../shared/valid-doc-id";
import { COPY_SENDER_ID } from "../social/share-sender";
import { recipeCore, suggestionText, suggestsPhoto } from "./suggestion-evidence";
import { isClosedReportStatus, REPORTS } from "./report-status";

export const REPORT_EVIDENCE = "report_evidence";

/** Counted from capture — not extended by an erasure hold. */
export const EVIDENCE_RETENTION_DAYS = 180;

/**
 * Total budget for the copied text. Firestore refuses a document over 1 MiB,
 * and a refused write here would cost the copy entirely.
 */
export const MAX_EVIDENCE_TEXT_BYTES = 64 * 1024;

const MAX_LIST_ROWS = 200;

export type EvidenceOutcome =
  | "captured"
  | "missing"
  | "owner_mismatch"
  | "not_visible_to_reporter"
  | "unsupported_type"
  | "invalid_ref"
  | "capture_failed";

/** Why no copy was written at all. */
export type EvidenceSkip = "report_gone" | "report_closed" | "no_owner" | "already_captured";

type Data = DocumentData;

interface Source {
  ref: DocumentReference;
  /** Where the text lives inside the document, keyed by the name the copy uses. */
  textFields: Array<[name: string, path: string[]]>;
  /**
   * Where [textFields] start; the document itself when absent. Undefined
   * when the part that was reported is not in the document any more.
   */
  textRoot?: (data: Data) => Data | undefined;
  /** Facts the copy keeps beside the text, read from the whole document. */
  facts?: (data: Data, reporterId: string) => Data;
  /** The document's own author field, when its path does not already pin the owner. */
  authorField?: string;
  /** Mirrors the read rule for this collection, from the reporter's side. */
  reporterCanRead: (
    data: Data,
    reporterId: string,
    tx: Transaction,
  ) => Promise<boolean>;
}

function listHas(value: unknown, uid: string): boolean {
  return Array.isArray(value) && value.includes(uid);
}

function mapHas(value: unknown, uid: string): boolean {
  return typeof value === "object" && value !== null && !Array.isArray(value) &&
    Object.prototype.hasOwnProperty.call(value, uid);
}

/** Every dish in a share's `menuSnapshot` whose `id` is [dishId]. */
function menuDishes(data: Data, dishId: unknown): Data[] {
  if (typeof dishId !== "string" || dishId.length === 0) return [];
  const snapshot = data.menuSnapshot;
  if (typeof snapshot !== "object" || snapshot === null || Array.isArray(snapshot)) return [];
  return Object.values(snapshot as Data)
    .filter(Array.isArray)
    .flat()
    .filter((dish): dish is Data =>
      typeof dish === "object" && dish !== null && (dish as Data).id === dishId);
}

/** The first dish in a share's `menuSnapshot` whose `id` is [dishId]. */
export function findMenuDish(data: Data, dishId: unknown): Data | undefined {
  return menuDishes(data, dishId)[0];
}

const RECIPE_TEXT_FIELDS = ["title", "description", "yieldText", "ingredients", "instructions"]
  .map((f): [string, string[]] => [f, [f]]);

/**
 * The copy of the recipe the reporter was sent, the newest when there are
 * several. They cannot read the recipe itself, and the owner may have changed
 * it since, so the copy is what the report is about.
 */
async function sentCopy(
  db: Firestore,
  tx: Transaction,
  recipeId: string,
  ownerId: string,
  reporterId: string,
): Promise<Data | null> {
  // A block between the two moves the reporter to `blockHeldUserIds`, and
  // blocking first and reporting after is the common order.
  const pages = await Promise.all(["sharedToUserIds", "blockHeldUserIds"].map((field) =>
    tx.get(
      db.collection(Collections.sharedContent)
        .where(COPY_SENDER_ID, "==", ownerId)
        .where(field, "array-contains", reporterId),
    )));
  const sentAt = (d: Data) => d.sharedAt instanceof Timestamp ? d.sharedAt.toMillis() : 0;
  const copies = pages.flatMap((rows) => rows.docs).map((doc) => doc.data())
    .filter((d) => d.originalRecipeId === recipeId)
    .sort((a, b) => sentAt(b) - sentAt(a));
  return (copies[0]?.recipeCopy as Data | undefined) ?? null;
}

function resolveSource(
  db: Firestore,
  contentType: unknown,
  contentId: string,
  ownerId: string,
  dishId: unknown,
): Source | null {
  switch (contentType) {
    case "recipe":
      return {
        ref: db.collection("users").doc(ownerId).collection("recipes").doc(contentId),
        textFields: RECIPE_TEXT_FIELDS,
        textRoot: recipeCore,
        // A member of the recipe, someone invited to it, or a reader the rules let read its copy on
        // the owner's profile (steg 10E): the copy exists, the owner has not
        // blocked the reporter, and the profile is not hidden.
        reporterCanRead: async (d, uid, tx) => {
          if (mapHas((d.socialData as Data | undefined)?.memberPermissions, uid)) return true;
          const owner = db.collection("users").doc(ownerId);
          const [invited, copy, block, profile] = await Promise.all([
            tx.get(db.collection("users").doc(uid)
              .collection("invited_recipes").doc(`${ownerId}_${contentId}`)),
            tx.get(owner.collection("public_recipes").doc(contentId)),
            tx.get(db.collection("blocks").doc(`${ownerId}_${uid}`)),
            tx.get(db.collection("public_profiles").doc(ownerId)),
          ]);
          if (invited.exists) return true;
          return copy.exists && !block.exists && profile.get("isHidden") !== true;
        },
      };
    case "recipe_suggestion":
      // `ownerId` here is who suggested it; the document's own `ownerId` is
      // the recipe's owner, the one other person who can read it.
      return {
        ref: db.collection(Collections.recipeSuggestions).doc(contentId),
        textFields: [
          ...RECIPE_TEXT_FIELDS,
          ["headings", ["headings"]],
          ["sourceUrl", ["sourceUrl"]],
          ["tagsAdded", ["tagsAdded"]],
          ["tagsRemoved", ["tagsRemoved"]],
        ],
        textRoot: suggestionText,
        facts: (d) => ({ suggestedPhoto: suggestsPhoto(d, ownerId) }),
        authorField: "suggesterId",
        reporterCanRead: async (d, uid) => d.ownerId === uid,
      };
    case "comment":
      return {
        ref: db.collection("recipe_comments").doc(contentId),
        textFields: [["text", ["text"]]],
        authorField: "authorId",
        reporterCanRead: async (d, uid) =>
          d.recipeOwnerId === uid || listHas(d.sharedWithUserIds, uid),
      };
    case "message":
      return {
        ref: db.collection("messages").doc(contentId),
        textFields: [["content", ["content"]]],
        authorField: "senderId",
        reporterCanRead: async (d, uid, tx) => {
          if (!isValidDocId(d.conversationId)) return false;
          const conv = await tx.get(db.collection("conversations").doc(d.conversationId));
          return listHas(conv.get("participantIds"), uid);
        },
      };
    case "cook_snap":
      return {
        ref: db.collection("cook_snaps").doc(contentId),
        textFields: [["caption", ["caption"]]],
        authorField: "userId",
        reporterCanRead: async (d, uid, tx) => {
          if (d.visibility !== "sameAsRecipe") return false;
          const friend = await tx.get(
            db.collection("users").doc(ownerId).collection("friends").doc(uid),
          );
          return friend.exists;
        },
      };
    case "group":
      return {
        ref: db.collection("users").doc(ownerId).collection("friend_categories").doc(contentId),
        textFields: [
          ["name", ["name"]],
          ["description", ["description"]],
        ],
        reporterCanRead: async (d, uid) => listHas(d.friendUserIds, uid),
      };
    case "menu_dish":
      // BUT-2339. `ownerId` is the sharer; whoever wrote the dish is not
      // recorded, so the copy names nobody else. `createdBy` is reduced to
      // whether it named the reporter: the case is about a name on a dish, and
      // a third person's uid in the copy would be one no erasure reaches.
      return {
        ref: db.collection("shared_content").doc(contentId),
        textFields: [
          ["title", ["title"]],
          ["description", ["description"]],
        ],
        textRoot: (d) => findMenuDish(d, dishId),
        // Any copy of the dish, as the withdrawal strips every copy.
        facts: (d, uid) => ({
          claimedCreatorIsReporter: menuDishes(d, dishId).some((dish) => dish.createdBy === uid),
        }),
        authorField: "sharedByUserId",
        reporterCanRead: async (d, uid, tx) => {
          if (d.sharedByUserId === uid || listHas(d.sharedToUserIds, uid)) return true;
          const member = await tx.get(
            db.collection("shared_content").doc(contentId).collection("members").doc(uid),
          );
          return member.exists;
        },
      };
    case "profile":
      // Readable by every signed-in account, so only the id binding matters.
      if (contentId !== ownerId) return null;
      return {
        ref: db.collection("public_profiles").doc(contentId),
        textFields: [
          ["displayName", ["displayName"]],
          ["bio", ["bio"]],
        ],
        reporterCanRead: async () => true,
      };
    default:
      return null;
  }
}

function readPath(data: Data, path: string[]): unknown {
  let cur: unknown = data;
  for (const key of path) {
    if (typeof cur !== "object" || cur === null) return undefined;
    cur = (cur as Data)[key];
  }
  return cur;
}

/** Cuts [s] to at most [budget] UTF-8 bytes without splitting a code point. */
function cutToBytes(s: string, budget: number): string {
  if (Buffer.byteLength(s, "utf8") <= budget) return s;
  let out = "";
  let used = 0;
  for (const ch of s) {
    const n = Buffer.byteLength(ch, "utf8");
    if (used + n > budget) break;
    out += ch;
    used += n;
  }
  return out;
}

/** Copies only strings and lists of strings, inside [MAX_EVIDENCE_TEXT_BYTES]. */
export function extractText(
  data: Data,
  fields: Array<[string, string[]]>,
): { text: Record<string, string | string[]>; truncated: boolean } {
  const text: Record<string, string | string[]> = {};
  let budget = MAX_EVIDENCE_TEXT_BYTES;
  let truncated = false;

  const take = (s: string): string => {
    const cut = cutToBytes(s, budget);
    if (cut.length < s.length) truncated = true;
    budget -= Buffer.byteLength(cut, "utf8");
    return cut;
  };

  for (const [name, path] of fields) {
    const value = readPath(data, path);
    if (typeof value === "string") {
      text[name] = take(value);
    } else if (Array.isArray(value)) {
      const rows = value.filter((v): v is string => typeof v === "string");
      if (rows.length > MAX_LIST_ROWS) truncated = true;
      const kept: string[] = [];
      for (const row of rows.slice(0, MAX_LIST_ROWS)) {
        if (budget <= 0) {
          truncated = true;
          break;
        }
        kept.push(take(row));
      }
      text[name] = kept;
    }
  }
  return { text, truncated };
}

function expireAtFrom(now: Date): Timestamp {
  return Timestamp.fromDate(
    new Date(now.getTime() + EVIDENCE_RETENTION_DAYS * 24 * 60 * 60 * 1000),
  );
}

/**
 * Writes the copy for [reportId], once. Re-reads the report inside the same
 * transaction, so a report that was closed, deleted or anonymised before this
 * ran gets no copy — nothing would delete one written that late until the TTL.
 *
 * Never throws: `onReportCreated` has no `retry`, so a throw would only cost
 * the log line. An unexpected failure leaves a `capture_failed` row so the
 * moderator can tell it apart from content that was already gone.
 */
export async function captureReportEvidence(
  db: Firestore,
  reportId: string,
  now: Date = new Date(),
): Promise<EvidenceOutcome | EvidenceSkip> {
  const reportRef = db.collection(REPORTS).doc(reportId);
  const evidenceRef = db.collection(REPORT_EVIDENCE).doc(reportId);

  try {
    return await db.runTransaction(async (tx) => {
      const [report, existing] = await Promise.all([tx.get(reportRef), tx.get(evidenceRef)]);
      if (!report.exists) return "report_gone";
      if (isClosedReportStatus(report.get("status"))) return "report_closed";
      if (existing.exists) return "already_captured";

      const ownerId = report.get("contentOwnerId");
      if (typeof ownerId !== "string" || ownerId.length === 0) return "no_owner";
      const reporterId = report.get("reporterId");
      const contentType = report.get("contentType");
      const contentId = report.get("contentId");

      const base = {
        reportId,
        contentType: typeof contentType === "string" ? contentType : null,
        contentId: isValidDocId(contentId) ? contentId : null,
        contentOwnerId: ownerId,
        capturedAt: Timestamp.fromDate(now),
        expireAt: expireAtFrom(now),
      };
      const write = (outcome: EvidenceOutcome, extra: Data = {}): EvidenceOutcome => {
        tx.create(evidenceRef, { ...base, outcome, ...extra });
        return outcome;
      };

      if (!isValidDocId(ownerId) || !isValidDocId(contentId) || !isValidDocId(reporterId)) {
        return write("invalid_ref");
      }
      const source = resolveSource(db, contentType, contentId, ownerId, report.get("dishId"));
      if (!source) {
        return write(contentType === "profile" ? "owner_mismatch" : "unsupported_type");
      }

      const content = await tx.get(source.ref);
      const data = content.data();
      if (contentType === "recipe" && !(data && await source.reporterCanRead(data, reporterId, tx))) {
        const copy = await sentCopy(db, tx, contentId, ownerId, reporterId);
        if (copy) return write("captured", extractText(copy, source.textFields));
      }
      if (!data) return write("missing");
      if (source.authorField && data[source.authorField] !== ownerId) {
        return write("owner_mismatch");
      }
      if (!(await source.reporterCanRead(data, reporterId, tx))) {
        return write("not_visible_to_reporter");
      }

      const root = source.textRoot ? source.textRoot(data) : data;
      if (!root) return write("missing");
      const { text, truncated } = extractText(root, source.textFields);
      return write("captured", { text, truncated, ...(source.facts?.(data, reporterId) ?? {}) });
    });
  } catch (err) {
    // Error CODE only: a Firestore error message can echo a path with a uid in it.
    logger.error("report_evidence_capture_failed", {
      report_prefix: reportId.slice(0, 6),
      errCode: (err as { code?: number | string }).code ?? null,
    });
    try {
      await evidenceRef.create({
        reportId,
        outcome: "capture_failed",
        capturedAt: Timestamp.fromDate(now),
        expireAt: expireAtFrom(now),
      });
    } catch {
      // Already written by a racing delivery, or the database is unreachable;
      // either way the moderator view shows "no copy".
    }
    return "capture_failed";
  }
}

/**
 * Should a write to `reports/{id}` delete its copy? True when the report is
 * deleted, newly closed, or its `contentOwnerId` changes — the reported
 * person's erasure nulls that field, so the copy follows the report's own
 * anonymisation and is covered by whatever re-checks that.
 */
export function evidenceShouldGo(before: Data | undefined, after: Data | undefined): boolean {
  if (!before) return false;
  if (!after) return true;
  if (isClosedReportStatus(after.status) && !isClosedReportStatus(before.status)) return true;
  return after.contentOwnerId !== before.contentOwnerId;
}

/**
 * Facts on a copy that can point at the reporter rather than at the reported
 * person. A frozen copy outlives the reporter's report, and Malin's call
 * (BUT-2329, 2026-11-12) is that it does so without them.
 */
export const REPORTER_FACTS = ["claimedCreatorIsReporter"] as const;

export type EvidenceDeleteOutcome = "deleted" | "kept_frozen" | "absent";

export function isFrozenEvidence(data: Data | undefined): boolean {
  return typeof data?.frozen === "object" && data.frozen !== null;
}

/**
 * Deletes the copy unless a moderator has frozen it (BUT-2329). Read and
 * delete share one transaction: a freeze that commits between a plain read
 * and a plain delete would otherwise be lost.
 *
 * With [opts.reporterLeft], a frozen copy that is kept loses
 * [REPORTER_FACTS] instead.
 */
export async function deleteReportEvidence(
  db: Firestore,
  reportId: string,
  opts: { reporterLeft?: boolean } = {},
): Promise<EvidenceDeleteOutcome> {
  const ref = db.collection(REPORT_EVIDENCE).doc(reportId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return "absent";
    if (!isFrozenEvidence(snap.data())) {
      tx.delete(ref);
      return "deleted";
    }
    if (opts.reporterLeft) stageStripReporterFacts(tx, ref, snap.data());
    return "kept_frozen";
  });
}

function stageStripReporterFacts(
  tx: Transaction,
  ref: DocumentReference,
  data: Data | undefined,
): boolean {
  const present = REPORTER_FACTS.filter((f) => data && f in data);
  if (present.length === 0) return false;
  tx.update(ref, Object.fromEntries(
    present.map((f) => [f, FieldValue.delete()]),
  ));
  return true;
}

/**
 * Removes [REPORTER_FACTS] from a FROZEN copy. An unfrozen copy keeps them:
 * it still follows its report, which the moderator is deciding on.
 */
export async function stripReporterFactsIfFrozen(
  db: Firestore,
  reportId: string,
): Promise<boolean> {
  const ref = db.collection(REPORT_EVIDENCE).doc(reportId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || !isFrozenEvidence(snap.data())) return false;
    return stageStripReporterFacts(tx, ref, snap.data());
  });
}

/** True when the write took the reporter's uid off the report, or the report. */
export function reporterLeft(before: Data | undefined, after: Data | undefined): boolean {
  if (typeof before?.reporterId !== "string" || before.reporterId.length === 0) return false;
  return !after || after.reporterId !== before.reporterId;
}
