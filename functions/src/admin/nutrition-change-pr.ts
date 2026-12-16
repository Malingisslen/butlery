/**
 * Admin view, tab Näring: turns the queued nutrition proposals (`kind:
 * nutrition`) into one rolling pull request on `bot/nutrition-changes`. One
 * commit writes the nutrition CSV, Malin's review file and both generated
 * files, so the PR runs one CI build and needs no key in GitHub Actions
 * (ADR-0050). Runs inside createIngredientChangePr, after the ingredient and
 * word-list parts and under the same lock, on its own branch and PR.
 *
 * As with the word lists, a merged PR is the change: a proposal whose PR was
 * merged with the commit it was last written into (`prHeadSha`) becomes
 * `applied` at the next run, and the ingredient sync leaves it alone. A PR
 * closed unmerged, or merged with a different commit, hands its proposals
 * back to `pending`.
 */

import { HttpsError } from "firebase-functions/v2/https";
import { FieldValue, Firestore, QueryDocumentSnapshot, Timestamp } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { NUTRITION_BOT_BRANCH, RepoClient } from "./github-app";
import {
  namedPulls,
  publishBotPull,
  pullState,
  readBotBranch,
  REJECTED_RETENTION_MS,
  REVIEW_RETENTION_MS,
  writeIfStatus,
} from "./bot-pull-request";
import { APPLIED_RETENTION_MS } from "./mark-applied-core";
import { NUTRITION_KIND, NutritionPlan, planNutritionChanges, QueuedNutritionProposal } from "./nutrition-change-plan";
import { buildNutritionPrBody, NUTRITION_PR_TITLE } from "./nutrition-pr-body";
import { buildReviewData, REFS_PATH, REVIEW_DATA_PATH, REVIEW_PATH, USES_PATH } from "./nutrition-review-data";
import { buildNutritionTable, encodeTable, FOODS_PATH, INGREDIENTS_CSV_PATH, NUTRITION_CSV_PATH, TABLE_PATH } from "./nutrition-table";

// One review sitting: Malin goes through about 370 rows before launch
// (the flagged ones and the most used ones).
export const MAX_NUTRITION_QUEUE = 400;

export interface NutritionChangePrResult {
  prNumber: number | null;
  prUrl: string | null;
  applied: number;
  conflicts: number;
  rejected: number;
  reopened: number;
  // Proposals whose PR was merged, marked `applied` in this run.
  merged: number;
  skipped: number;
}

async function nutritionByStatus(db: Firestore, status: string) {
  const snap = await db.collection(Collections.ingredientChangeRequests)
    .where("status", "==", status)
    .where("kind", "==", NUTRITION_KIND)
    .limit(MAX_NUTRITION_QUEUE + 1)
    .get();
  return snap.docs;
}

function toQueued(doc: QueryDocumentSnapshot): QueuedNutritionProposal {
  const createdAt = doc.get("createdAt") as Timestamp | undefined;
  return {
    id: doc.id,
    rowKey: doc.get("rowKey"),
    sig: doc.get("sig"),
    action: doc.get("action"),
    comment: doc.get("comment"),
    edit: doc.get("edit"),
    status: doc.get("status") === "inReview" ? "inReview" : "pending",
    createdAtMs: typeof createdAt?.toMillis === "function" ? createdAt.toMillis() : 0,
  };
}

export async function runNutritionChangePr(
  db: Firestore,
  github: RepoClient,
  now: Date,
): Promise<NutritionChangePrResult> {
  const inReview = await nutritionByStatus(db, "inReview");
  const pending = await nutritionByStatus(db, "pending");
  const result: NutritionChangePrResult = {
    prNumber: null, prUrl: null, applied: 0, conflicts: 0, rejected: 0, reopened: 0, merged: 0, skipped: 0,
  };
  // Nothing queued and no branch left to tidy: stop after the branch lookup.
  if (inReview.length === 0 && pending.length === 0 && await github.getRefSha(NUTRITION_BOT_BRANCH) === null) {
    return result;
  }

  const branch = await readBotBranch(github, NUTRITION_BOT_BRANCH);
  const pulls = await namedPulls(github, inReview);
  const stateOf = (d: QueryDocumentSnapshot) => {
    const pull = pulls.get(d.get("prNumber"));
    return pull ? pullState(pull) : undefined;
  };
  const del = FieldValue.delete();
  const isMergedWithIt = (d: QueryDocumentSnapshot) => {
    const head = pulls.get(d.get("prNumber"))?.headSha;
    return stateOf(d) === "merged" && typeof head === "string" && d.get("prHeadSha") === head;
  };
  const merged = inReview.filter(isMergedWithIt);
  const mergedSkipped = await writeIfStatus(db, merged.map((d) => ({
    id: d.id,
    expected: "inReview",
    data: {
      status: "applied",
      appliedAt: FieldValue.serverTimestamp(),
      expireAt: Timestamp.fromMillis(now.getTime() + APPLIED_RETENTION_MS),
    },
  })));
  const closed = inReview.filter((d) => stateOf(d) === "closed" || (stateOf(d) === "merged" && !isMergedWithIt(d)));
  const reopenSkipped = await writeIfStatus(db, closed.map((d) => ({
    id: d.id,
    expected: "inReview",
    data: { status: "pending", prNumber: del, prHeadSha: del, expireAt: del },
  })));
  result.merged = merged.length - mergedSkipped;
  result.reopened = closed.length - reopenSkipped;

  const queue = [
    ...(await nutritionByStatus(db, "pending")),
    ...(await nutritionByStatus(db, "inReview")).filter((d) => stateOf(d) !== "merged"),
  ];
  if (queue.length > MAX_NUTRITION_QUEUE) throw new HttpsError("failed-precondition", "too-many-proposals");
  const queued = queue.map(toQueued);

  const main = await github.getCommitTree(branch.mainSha);
  const read = async (path: string) => (await github.getFile(path, branch.mainSha)).text;
  const plan = planNutritionChanges({
    nutritionCsv: await read(NUTRITION_CSV_PATH),
    ingredientsCsv: await read(INGREDIENTS_CSV_PATH),
    foodsJson: await read(FOODS_PATH),
    refsCsv: await read(REFS_PATH),
    reviewCsv: await read(REVIEW_PATH),
    usesCsv: await read(USES_PATH),
  }, queued, now);

  let headSha: string | null = null;
  if (plan.files === null) {
    if (branch.openPull) await github.closePull(branch.openPull.number);
  } else {
    const pull = await publishBotPull(github, {
      branch: NUTRITION_BOT_BRANCH,
      state: branch,
      mainTreeSha: main.treeSha,
      files: [
        { path: NUTRITION_CSV_PATH, text: plan.files.nutritionCsv },
        { path: REVIEW_PATH, text: plan.files.reviewCsv },
        { path: TABLE_PATH, text: plan.files.tableJson },
        { path: REVIEW_DATA_PATH, text: plan.files.reviewDataJson },
      ],
      title: NUTRITION_PR_TITLE,
      body: buildNutritionPrBody(plan.order.map((id) => plan.outcomes.get(id)!)),
      message: `${NUTRITION_PR_TITLE}\n\n${plan.appliedIds.length} rader.`,
    });
    result.prNumber = pull.number;
    result.prUrl = pull.url;
    headSha = pull.headSha;
  }

  const expected = new Map(queued.map((q) => [q.id, q.status]));
  result.skipped = await writeIfStatus(db, plan.order.map((id) => ({
    id,
    expected: expected.get(id) as string,
    data: outcomeWrite(plan, id, result.prNumber, headSha, now),
  })));
  for (const o of plan.outcomes.values()) {
    if (o.kind === "apply") result.applied++;
    if (o.kind === "conflict") result.conflicts++;
    if (o.kind === "rejected") result.rejected++;
  }
  return result;
}

function outcomeWrite(
  plan: NutritionPlan,
  id: string,
  prNumber: number | null,
  prHeadSha: string | null,
  now: Date,
): Record<string, unknown> {
  const del = FieldValue.delete();
  const o = plan.outcomes.get(id)!;
  const review = Timestamp.fromMillis(now.getTime() + REVIEW_RETENTION_MS);
  if (o.kind === "apply") {
    return { status: "inReview", prNumber, prHeadSha, csvValue: del, reason: del, expireAt: review };
  }
  if (o.kind === "conflict") {
    // The row's signature on main now; the tab shows "Raden har ändrats
    // sedan du såg den" and offers the row as it is.
    return { status: "conflict", reason: "row-changed", csvValue: { [o.rowKey]: o.currentSig }, prNumber: del, prHeadSha: del, expireAt: review };
  }
  return {
    status: "rejected",
    reason: o.reason,
    csvValue: del,
    prNumber: del,
    prHeadSha: del,
    expireAt: Timestamp.fromMillis(now.getTime() + REJECTED_RETENTION_MS),
  };
}

/**
 * Both generated nutrition files as they must read once [ingredientsCsv]
 * replaces main's ingredient list, for the ingredient PR; only the ones that
 * change. A list the nutrition build refuses adds none, so the PR's
 * freshness check names the problem instead of the button failing.
 */
export async function rebuiltNutritionFiles(
  github: RepoClient,
  mainSha: string,
  ingredientsCsv: string,
): Promise<Array<{ path: string; text: string }>> {
  const read = async (path: string) => (await github.getFile(path, mainSha)).text;
  const nutritionCsv = await read(NUTRITION_CSV_PATH);
  const table = buildNutritionTable(nutritionCsv, ingredientsCsv, await read(FOODS_PATH));
  if (table.errors.length > 0) return [];
  const next = [
    { path: TABLE_PATH, text: encodeTable(table.json) },
    { path: REVIEW_DATA_PATH, text: buildReviewData(nutritionCsv, ingredientsCsv, await read(REFS_PATH), await read(REVIEW_PATH), await read(USES_PATH)) },
  ];
  const out: Array<{ path: string; text: string }> = [];
  for (const f of next) if (f.text !== await read(f.path)) out.push(f);
  return out;
}
