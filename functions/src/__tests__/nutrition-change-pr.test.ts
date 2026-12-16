/**
 * Admin view, tab Näring: the nutrition part of createIngredientChangePr.
 * Queued nutrition proposals become one rolling PR on their own branch whose
 * single commit writes the CSV, the review file and both generated files; the
 * statuses the tab reads are written back; a merged PR marks its proposals
 * applied at the next run; and a failure here never stops the ingredient PR.
 *
 * Run with: npx ts-node src/__tests__/nutrition-change-pr.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { Timestamp } from "firebase-admin/firestore";
import type { CallableRequest } from "firebase-functions/v2/https";
import { CSV_PATH, handleCreateIngredientChangePr, IngredientChangePrResult, MAX_QUEUE } from "../admin/create-ingredient-change-pr";
import { INGREDIENT_BOT_BRANCH, NUTRITION_BOT_BRANCH } from "../admin/github-app";
import { REJECTED_RETENTION_MS, REVIEW_RETENTION_MS } from "../admin/bot-pull-request";
import { APPLIED_RETENTION_MS, markAppliedProposals } from "../admin/mark-applied-core";
import { MAX_NUTRITION_QUEUE } from "../admin/nutrition-change-pr";
import { parseCsv } from "../admin/nutrition-rules";
import { REVIEW_DATA_PATH, REVIEW_PATH, rowKey, rowSig } from "../admin/nutrition-review-data";
import { NUTRITION_CSV_PATH, TABLE_PATH } from "../admin/nutrition-table";
import { csvRowToDoc, parseCsvFile } from "../admin/ingredient-csv-writer";
import { FakeRepo } from "./_fake-bot-repo";
import { FakeFirestore } from "./_fake-firestore";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const repoFile = (p: string) => fs.readFileSync(path.resolve(__dirname, "../../..", p), "utf-8");
const CSV = repoFile(CSV_PATH);
const ROWS = new Map(parseCsv(repoFile(NUTRITION_CSV_PATH)).map((r) => [rowKey(r), r]));
const NOW = new Date("2026-12-16T12:00:00Z");
const ADMIN = "admin-uid-1234567890";
const COL = "ingredient_change_requests";
const DAY = 24 * 60 * 60 * 1000;

const FILE = parseCsvFile(CSV);
const ING = FILE.rows[0].values[FILE.header.indexOf("id")];
const ING_NOTES = csvRowToDoc(FILE.header, FILE.rows[0].values).notesSv ?? "";

function assert(cond: boolean, msg: string): void {
  if (!cond) throw new Error(msg);
}

function request(uid: string): CallableRequest<unknown> {
  return { auth: { uid, token: { admin: true } }, data: {} } as unknown as CallableRequest<unknown>;
}

function world() {
  const store = new FakeFirestore({ now: Timestamp.fromDate(NOW) });
  store.seed(`admins/${ADMIN}`, { addedAt: 1 });
  const repo = new FakeRepo({ [CSV_PATH]: CSV });
  let run = 0;
  const deps = {
    db: store.db,
    rateLimit: async () => undefined,
    connect: async () => repo,
    now: () => NOW,
    runId: () => `run-${++run}`,
  };
  const call = () => handleCreateIngredientChangePr(request(ADMIN), deps) as Promise<IngredientChangePrResult>;
  return { store, repo, call };
}

let seq = 0;
function seedRow(store: FakeFirestore, id: string, key: string, action: string, extra: Record<string, unknown> = {}) {
  const row = ROWS.get(key);
  store.seed(`${COL}/${id}`, {
    kind: "nutrition", rowKey: key, sig: row ? rowSig(row) : "000000000000", action, status: "pending",
    createdBy: ADMIN, createdAt: Timestamp.fromMillis(NOW.getTime() - DAY + ++seq), ...extra,
  });
}

function seedIngredient(store: FakeFirestore, id: string, next: string) {
  store.seed(`${COL}/${id}`, {
    ingredientId: ING, changes: { notes_sv: { old: ING_NOTES, new: next } }, status: "pending", createdBy: ADMIN,
    createdAt: Timestamp.fromMillis(NOW.getTime() - DAY + ++seq),
  });
}

const doc = (store: FakeFirestore, id: string) => store.read(`${COL}/${id}`)!;
const expireMs = (store: FakeFirestore, id: string) => (doc(store, id).expireAt as Timestamp).toMillis() - NOW.getTime();

const cases: UnitCase[] = [
  {
    name: "with no nutrition proposal and no nutrition branch, the nutrition part stops after looking up its branch",
    fn: async () => {
      const w = world();
      seedIngredient(w.store, "i1", "Ny anteckning.");
      const r = await w.call();
      assert(w.repo.log.every((l) => !l.includes(NUTRITION_BOT_BRANCH)), w.repo.log.join());
      const nutritionReads = w.repo.reads.filter((l) => l.includes(NUTRITION_BOT_BRANCH) || l.startsWith("getPull:"));
      assertEqual(nutritionReads.join(), `getRefSha:${NUTRITION_BOT_BRANCH}`, "only the branch lookup");
      assertEqual(r.nutrition?.prNumber ?? null, null, "no nutrition PR");
      assertEqual(r.nutritionError, null, "no error");
    },
  },
  {
    name: "nutrition proposals get their own branch and PR, all four files in one commit",
    fn: async () => {
      const w = world();
      seedRow(w.store, "n1", "baguette", "edit", {
        edit: { foodId: "200", state: "-", gPerDl: "", units: "st:250;skiva:30" }, comment: "egen mätning",
      });
      seedRow(w.store, "n2", "beer", "fel", { comment: "fel livsmedel" });
      const r = await w.call();
      assertEqual(
        w.repo.log.join(","),
        `commit:Butlery_Ingredients_NUTRITION.csv+nutrition_malin_review.csv+naring_matchning.json+naring_granskning.json,create-branch:${NUTRITION_BOT_BRANCH},create-pull:${NUTRITION_BOT_BRANCH}`,
        "calls",
      );
      const head = w.repo.head(NUTRITION_BOT_BRANCH);
      assert(head.files[NUTRITION_CSV_PATH].includes(",st:250;skiva:30,"), "edit written");
      assert(head.files[REVIEW_PATH].includes("beer,") && head.files[REVIEW_PATH].includes("fel livsmedel"), "verdict written");
      assert(head.files[TABLE_PATH] !== repoFile(TABLE_PATH) && head.files[REVIEW_DATA_PATH] !== repoFile(REVIEW_DATA_PATH), "rebuilt");
      assertEqual(r.nutrition?.applied, 2, "applied");
      for (const id of ["n1", "n2"]) {
        const d = doc(w.store, id);
        assert(d.status === "inReview" && d.prNumber === r.nutrition?.prNumber && d.prHeadSha === w.repo.refs.get(NUTRITION_BOT_BRANCH), JSON.stringify(d));
        assertEqual(expireMs(w.store, id), REVIEW_RETENTION_MS, "inReview 90 d");
      }
      const pull = w.repo.pulls.find((p) => p.branch === NUTRITION_BOT_BRANCH)!;
      assert(!pull.body.includes(ADMIN) && !/createdBy|uid/i.test(pull.body), "no identity in the PR body");
      assert(pull.body.includes("Claude rättar de 1 rader"), "a Fel row asks for a fix");
    },
  },
  {
    name: "a stale signature is a conflict naming main's signature, and a bad proposal is rejected for a year",
    fn: async () => {
      const w = world();
      seedRow(w.store, "stale", "beer", "ok", { sig: "abcdefabcdef" });
      seedRow(w.store, "bad", "milk-semi-skimmed", "fel");
      await w.call();
      const s = doc(w.store, "stale");
      assert(s.status === "conflict" && s.reason === "row-changed" &&
        JSON.stringify(s.csvValue) === JSON.stringify({ beer: rowSig(ROWS.get("beer")!) }), JSON.stringify(s));
      assertEqual(expireMs(w.store, "stale"), REVIEW_RETENTION_MS, "conflict 90 d");
      const b = doc(w.store, "bad");
      assert(b.status === "rejected" && b.reason === "missing-comment", JSON.stringify(b));
      assertEqual(expireMs(w.store, "bad"), REJECTED_RETENTION_MS, "rejected 365 d");
      assert(w.repo.log.every((l) => !l.includes(NUTRITION_BOT_BRANCH)), "nothing to publish");
    },
  },
  {
    name: "a merged PR marks its proposals applied at the next run; a closed one hands them back",
    fn: async () => {
      const w = world();
      seedRow(w.store, "n1", "beer", "ok");
      const first = await w.call();
      w.repo.merge(first.nutrition!.prNumber!);
      await w.call();
      const d = doc(w.store, "n1");
      assertEqual(d.status, "applied", "applied");
      assertEqual(expireMs(w.store, "n1"), APPLIED_RETENTION_MS, "applied 365 d");

      const v = world();
      seedRow(v.store, "n2", "beer", "ok");
      const r = await v.call();
      await v.repo.closePull(r.nutrition!.prNumber!);
      await v.call();
      const e = doc(v.store, "n2");
      assert(e.status === "inReview" && e.prNumber !== r.nutrition!.prNumber, "back in a new PR");

      // Merged with a head the proposal was not published at: never "applied" on that merge.
      const u = world();
      seedRow(u.store, "n3", "beer", "ok");
      const p = await u.call();
      const head = u.repo.refs.get(NUTRITION_BOT_BRANCH)!;
      const later = await u.repo.commitFiles({ parent: head, baseTree: `t-${head}`, files: [{ path: "x.txt", text: "x" }], message: "later" });
      u.repo.refs.set(NUTRITION_BOT_BRANCH, later.commitSha);
      u.repo.merge(p.nutrition!.prNumber!);
      await u.call();
      const g = doc(u.store, "n3");
      assert(g.status !== "applied" && g.prNumber !== p.nutrition!.prNumber, JSON.stringify(g));
    },
  },
  {
    name: "the ingredient sync leaves nutrition proposals to their own merge",
    fn: async () => {
      const w = world();
      seedRow(w.store, "n1", "beer", "ok");
      await w.call();
      await markAppliedProposals(w.store.db, NOW);
      assertEqual(doc(w.store, "n1").status, "inReview", "untouched by the sync");
    },
  },
  {
    name: "a failing nutrition part does not stop the ingredient PR, and reports its own code",
    fn: async () => {
      const w = world();
      seedIngredient(w.store, "i1", "Ny anteckning.");
      seedRow(w.store, "n1", "beer", "ok");
      w.repo.failOn = `createBotBranch:${NUTRITION_BOT_BRANCH}`;
      const r = await w.call();
      assert(r.prNumber !== null, "ingredient PR built");
      assertEqual(r.nutritionError, "internal-error", "code");
      assertEqual(doc(w.store, "n1").status, "pending", "untouched");
      const run = w.store.read(w.store.childPaths("ingredient_change_runs")[0])!;
      assertEqual(run.nutritionErrorCode, "internal-error", "run record");
    },
  },
  {
    name: "the ingredient PR is refused, not published stale, when the nutrition files it rebuilds cannot be read",
    fn: async () => {
      const w = world();
      seedIngredient(w.store, "i1", "Ny anteckning.");
      w.repo.failOn = `getFile:${REVIEW_PATH}`;
      let code: string | null = null;
      try {
        await w.call();
      } catch (e) {
        code = (e as { code?: string }).code ?? String(e);
      }
      assertEqual(code, "internal", "the call fails");
      assert(w.repo.refs.get(INGREDIENT_BOT_BRANCH) === undefined, "no ingredient branch");
      assertEqual(w.repo.pulls.length, 0, "no PR");
    },
  },
  {
    name: "nutrition proposals do not count toward the ingredient cap; too many is refused, not truncated",
    fn: async () => {
      const w = world();
      for (let i = 0; i < MAX_NUTRITION_QUEUE; i++) seedRow(w.store, `n${i}`, "beer", "ok");
      for (let i = 0; i < MAX_QUEUE; i++) seedIngredient(w.store, `i${i}`, `Anteckning ${i}.`);
      const r = await w.call();
      assert(r.prNumber !== null, "ingredient PR built");
      assertEqual(r.nutritionError, null, "nutrition part ran");
      const v = world();
      for (let i = 0; i <= MAX_NUTRITION_QUEUE; i++) seedRow(v.store, `n${i}`, "beer", "ok");
      const s = await v.call();
      assertEqual(s.nutritionError, "too-many-proposals", "refused");
    },
  },
  {
    name: "the nutrition branch is refused unless it is the bot's own",
    fn: async () => {
      const w = world();
      seedRow(w.store, "n1", "beer", "ok");
      w.repo.commits.set("h1", { parents: ["m0"], tree: "t-h1", files: {}, author: "someone", committer: "web-flow", verified: true });
      w.repo.refs.set(NUTRITION_BOT_BRANCH, "h1");
      const r = await w.call();
      assertEqual(r.nutritionError, "foreign-commits", "refused");
      assertEqual(doc(w.store, "n1").status, "pending", "no status write");
      assert(w.repo.log.every((l) => !l.includes(NUTRITION_BOT_BRANCH)), "no write");
      assert(!w.repo.refs.has(INGREDIENT_BOT_BRANCH), "the ingredient branch is untouched");
    },
  },
];

void runTests("nutrition-change-pr (admin-vy Näring)", cases);
