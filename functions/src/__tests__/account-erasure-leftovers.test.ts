/**
 * BUT-2514, BUT-2527, BUT-2564: a rewrite that fails during account erasure is
 * reported and finished by the next run, and no id is left in other people's
 * weekly menus, in households the user left or on chats they founded.
 *
 * Run with: npx ts-node src/__tests__/account-erasure-leftovers.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { QueryDocumentSnapshot } from "firebase-admin/firestore";
import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  UID,
  asDb,
  check,
  finishSuite,
} from "./_account-deletion-cascade-test-seeds";
import { ChunkCommitError } from "../shared/batch-update";
import { deleteChatGroupMemberships } from "../account/cascade/chat-groups";
import { deleteCommentsAndRatings } from "../account/cascade/comments-ratings";
import { eraseConversationIdentity } from "../account/cascade/conversation-identity";
import { DeletionResult, scrubRows, updateWith } from "../account/cascade/core";
import { eraseUidFromFormerHouseholdRows } from "../account/cascade/former-household-rows";
import { deleteMessages } from "../account/cascade/messages";
import {
  deleteModerationRecord,
  deleteModerationSystemEvents,
  deleteReportHistoryByReporter,
} from "../account/cascade/moderation-history";
import { deleteUserReports } from "../account/cascade/moderation";
import {
  OTHERS_WEEK_UID_FIELDS,
  eraseUidFromOthersWeeklyMenus,
  probeOthersWeeklyMenus,
} from "../account/cascade/others-weekly-menu-plans";
import { deleteMenus } from "../account/cascade/own-content";
import {
  deleteRealtimeMenus,
  deleteRealtimeResources,
} from "../account/cascade/realtime";
import { probeFamilyData } from "../account/cascade/residual-probe-family";
import { probeResidualData } from "../account/cascade/residual-probe";
import { removeFromSharedContent } from "../account/cascade/shared-content";
import { deleteWeeklyMenuPlans } from "../account/cascade/weekly-menu-plans";

const THIRD = "third-user-uid";
const UNAVAILABLE = 14;

type Doc = Record<string, unknown>;

/** The step's outcome as `runStep` reads it: a throw is a failure too. */
async function outcome(step: () => Promise<unknown>): Promise<boolean> {
  try {
    return (await step()) !== false;
  } catch {
    return false;
  }
}

function names(db: FakeFirestore, docPath: string): boolean {
  return JSON.stringify(db.get(docPath) ?? null).includes(UID);
}

/**
 * What someone else shared with the erased user: a copy made for them alone
 * goes whole, while a share others also read stays, without them.
 */
async function scenario_receivedCopyGoesAndSharedRowStays(): Promise<void> {
  const db = new FakeFirestore();
  db.set("shared_content/rc_copy", { copySenderId: OTHER, sharedToUserIds: [UID] });
  db.set(`shared_content/rc_copy/members/${UID}`, { userId: UID });
  db.set("shared_content/share", { sharedByUserId: OTHER, sharedToUserIds: [UID, THIRD] });
  db.set("shared_content/share/members/third", { userId: THIRD });

  check("shares from others: the step succeeds", await removeFromSharedContent(asDb(db), UID));
  check(
    "a copy sent to the user goes whole",
    !db.has("shared_content/rc_copy") && !db.has(`shared_content/rc_copy/members/${UID}`),
  );
  check(
    "a share others read stays, without the user",
    JSON.stringify(db.get("shared_content/share")?.sharedToUserIds) === JSON.stringify([THIRD]) &&
      db.has("shared_content/share/members/third"),
    JSON.stringify(db.get("shared_content/share")),
  );
}

/**
 * One rewrite per step fails. The step must report it and leave the row naming
 * the user, and a second run must finish it.
 */
async function scenario_everyRewriteStepReportsAFailure(): Promise<void> {
  const cases: Array<{
    name: string;
    seed: Record<string, Doc>;
    fails: string;
    step: (db: FakeFirestore) => Promise<unknown>;
  }> = [
    {
      name: "own recipe comment",
      seed: { "recipe_comments/c1": { authorId: UID, text: "x" } },
      fails: "recipe_comments/c1",
      step: (db) => deleteCommentsAndRatings(asDb(db), UID),
    },
    {
      name: "own chat message",
      seed: { "messages/m1": { senderId: UID, content: "x" } },
      fails: "messages/m1",
      step: (db) => deleteMessages(asDb(db), UID),
    },
    {
      name: "system message about the user",
      seed: {
        "messages/s1": {
          senderId: "system",
          content: "Anna har lämnat gruppen",
          metadata: { subjectUserId: UID },
        },
      },
      fails: "messages/s1",
      step: (db) => deleteMessages(asDb(db), UID),
    },
    {
      name: "menu shared with the user",
      seed: { "menus/in": { sharedByUserId: OTHER, sharedToUserIds: [UID, OTHER] } },
      fails: "menus/in",
      step: (db) => deleteMenus(asDb(db), UID),
    },
    {
      name: "group week",
      seed: {
        "group_weekly_menu_plans/g1": {
          participantUserIds: [UID, OTHER],
          participants: [{ userId: UID }, { userId: OTHER }],
          memberPermissions: { [UID]: "edit", [OTHER]: "admin" },
          contributorUserIds: [UID],
        },
      },
      fails: "group_weekly_menu_plans/g1",
      step: (db) => deleteWeeklyMenuPlans(asDb(db), UID),
    },
    {
      name: "share with the user",
      seed: {
        "shared_content/s1": { sharedByUserId: OTHER, sharedToUserIds: [UID, OTHER] },
      },
      fails: "shared_content/s1",
      step: (db) => removeFromSharedContent(asDb(db), UID),
    },
    {
      name: "share found through its member row",
      seed: {
        "shared_content/s2": { sharedByUserId: OTHER, sharedToUserIds: [UID, OTHER] },
        [`shared_content/s2/members/${UID}`]: { userId: UID },
      },
      fails: "shared_content/s2",
      step: (db) => removeFromSharedContent(asDb(db), UID),
    },
    {
      name: "participant of a realtime menu",
      seed: {
        "realtime_menus/r1": { ownerId: OTHER, participantIds: [UID, OTHER] },
      },
      fails: "realtime_menus/r1",
      step: (db) => deleteRealtimeMenus(asDb(db), UID),
    },
    {
      name: "participant of a live menu",
      seed: {
        "realtime_resources/r2": { ownerId: OTHER, participantIds: [UID, OTHER] },
      },
      fails: "realtime_resources/r2",
      step: (db) => deleteRealtimeResources(asDb(db), UID),
    },
    {
      name: "vote on a realtime menu",
      seed: {
        "realtime_menus/r3": { ownerId: OTHER, participantIds: [UID, OTHER] },
        "realtime_menus/r3/votes/v1": { votes: { [UID]: "a", [OTHER]: "b" } },
      },
      fails: "realtime_menus/r3/votes/v1",
      step: (db) => deleteRealtimeMenus(asDb(db), UID),
    },
    {
      name: "founder of a chat",
      seed: { "conversations/k1": { metadata: { creatorId: UID } } },
      fails: "conversations/k1",
      step: (db) => eraseConversationIdentity(asDb(db), UID),
    },
    {
      name: "verdict entered in a household the user left",
      seed: {
        "family_ratings/f1": { householdId: "h", memberId: OTHER, enteredByUid: UID },
      },
      fails: "family_ratings/f1",
      step: (db) => eraseUidFromFormerHouseholdRows(asDb(db), UID),
    },
    {
      name: "moderation event about the user",
      seed: { "system_events/e1": { details: { contentOwnerId: UID } } },
      fails: "system_events/e1",
      step: (db) => deleteModerationSystemEvents(asDb(db), UID),
    },
    {
      name: "threshold alert about the user",
      seed: { "system_events/e2": { details: { userId: UID } } },
      fails: "system_events/e2",
      step: (db) => deleteModerationSystemEvents(asDb(db), UID),
    },
    {
      name: "moderation record row",
      seed: {
        [`user_moderation/${UID}/report_history/r1`]: { reporterId: OTHER, about: UID },
      },
      fails: `user_moderation/${UID}/report_history/r1`,
      step: (db) => deleteModerationRecord(asDb(db), UID),
    },
    {
      name: "row as reporter",
      seed: { [`user_moderation/${OTHER}/report_history/r2`]: { reporterId: UID } },
      fails: `user_moderation/${OTHER}/report_history/r2`,
      step: (db) => deleteReportHistoryByReporter(asDb(db), UID),
    },
  ];
  for (const c of cases) {
    const db = new FakeFirestore();
    for (const [p, data] of Object.entries(c.seed)) db.set(p, data);
    db.batchFailures.set(c.fails, UNAVAILABLE);
    const first = await outcome(() => c.step(db));
    check(`${c.name}: a failed write fails the step`, first === false);
    check(`${c.name}: …and the row is left for the retry`, names(db, c.fails));
    db.batchFailures.clear();
    const second = await outcome(() => c.step(db));
    check(`${c.name}: the retry succeeds`, second === true);
    check(`${c.name}: …and the name is gone`, !names(db, c.fails));
  }
}

async function scenario_failedVoteKeepsTheRosterEntry(): Promise<void> {
  const db = new FakeFirestore();
  db.set("realtime_menus/r", { ownerId: OTHER, participantIds: [UID, OTHER] });
  db.set("realtime_menus/r/votes/v", { votes: { [UID]: "a" } });
  db.set("realtime_menus/ok", { ownerId: OTHER, participantIds: [UID, OTHER] });
  db.batchFailures.set("realtime_menus/r/votes/v", UNAVAILABLE);
  await deleteRealtimeMenus(asDb(db), UID);
  check("a menu whose vote is left keeps the participant", names(db, "realtime_menus/r"));
  check("…and another menu is still left", !names(db, "realtime_menus/ok"));
}

/** A kept report is still in the notice when another report's write failed. */
async function scenario_keptReportsSurviveAFailure(): Promise<void> {
  const db = new FakeFirestore();
  db.set("reports/open", { reporterId: UID, status: "pending" });
  db.batchFailures.set("reports/open", UNAVAILABLE);
  const result = await deleteUserReports(asDb(db), UID);
  check("a failed report write is not ok", result.ok === false);
  check("…and the kept report is still counted", result.keptOpen === 1);
}

/** Rows one batch rejects with NOT_FOUND, others with the given codes. */
function rowsDb(codes: Record<string, number>, written: Set<string>) {
  return {
    batch: () => {
      const ids: string[] = [];
      return {
        update: (ref: { id: string }) => ids.push(ref.id),
        commit: async () => {
          for (const id of ids) {
            if (codes[id]) throw Object.assign(new Error("x"), { code: codes[id] });
          }
          ids.forEach((id) => written.add(id));
        },
      };
    },
  };
}

async function scenario_scrubRowsToleratesOnlyMissingRows(): Promise<void> {
  const rows = Array.from({ length: 520 }, (_, i) => ({
    ref: { id: `d${i}` },
  })) as unknown as QueryDocumentSnapshot[];
  const run = async (codes: Record<string, number>) => {
    const written = new Set<string>();
    let error: unknown = null;
    try {
      await scrubRows(rowsDb(codes, written) as never, rows, updateWith({ a: 1 }), "t");
    } catch (err) {
      error = err;
    }
    return { written: written.size, error };
  };
  const gone = await run({ d3: 5 });
  check(
    "one row deleted by someone else does not cost the rest of its chunk",
    gone.written === 519 && gone.error === null,
    JSON.stringify(gone),
  );
  const mixed = await run({ d3: 5, d4: 7 });
  check(
    "a refused row beside it is reported, the rest written",
    mixed.written === 518 && mixed.error instanceof ChunkCommitError,
    `${mixed.written} ${String(mixed.error)}`,
  );
  const down = await run({ d3: UNAVAILABLE });
  check(
    "a chunk refused for another reason is reported and the next still written",
    down.written === 20 && down.error instanceof ChunkCommitError,
    `${down.written} ${String(down.error)}`,
  );
}

function setPath(target: Doc, dotted: string, value: unknown): void {
  const keys = dotted.split(".");
  let node = target;
  for (const key of keys.slice(0, -1)) {
    node[key] = (node[key] as Doc | undefined) ?? {};
    node = node[key] as Doc;
  }
  node[keys[keys.length - 1]] = value;
}

async function scenario_othersWeeklyMenus(): Promise<void> {
  check("77 places in a week can name the user", new Set(OTHERS_WEEK_UID_FIELDS).size === 77);
  const db = new FakeFirestore();
  // One week per place, so each query has to find its own.
  OTHERS_WEEK_UID_FIELDS.forEach((field, i) => {
    const week: Doc = { userId: OTHER, revId: `old-${i}` };
    setPath(week, field, [UID, THIRD]);
    // Beside the first place, which is presence at a meal, a saved count.
    if (i === 0) setPath(week, field.replace("presenceBySlot", "eaterCounts"), 5);
    db.set(`weekly_menu_plans/w${i}`, week);
  });
  db.set("weekly_menu_plans/untouched", { userId: OTHER, revId: "keep" });
  check("the probe sees every place", (await probeOthersWeeklyMenus(asDb(db), UID)) === 77);
  check("the step succeeds", (await eraseUidFromOthersWeeklyMenus(asDb(db), UID)) === true);
  const left = OTHERS_WEEK_UID_FIELDS.filter((_, i) => names(db, `weekly_menu_plans/w${i}`));
  check("no week names the user", left.length === 0, left.join(", "));
  const kept = OTHERS_WEEK_UID_FIELDS.filter(
    (_, i) => !JSON.stringify(db.get(`weekly_menu_plans/w${i}`)).includes(THIRD),
  );
  check("everybody else stays", kept.length === 0, kept.join(", "));
  const week = db.get("weekly_menu_plans/w0") as Doc;
  check(
    "a rewritten week gets a new revision on top of the old",
    week.revId !== "old-0" && week.baseRevId === "old-0",
  );
  check(
    "the saved count follows, and the week's own fields stay",
    JSON.stringify(week.eaterCounts) === JSON.stringify({ mon: { lunch: 4 } }) &&
      week.userId === OTHER,
    JSON.stringify(week),
  );
  check(
    "a week without the user is not rewritten",
    (db.get("weekly_menu_plans/untouched") as Doc).revId === "keep",
  );
  check("the probe reads zero", (await probeOthersWeeklyMenus(asDb(db), UID)) === 0);
}

async function scenario_formerHouseholds(): Promise<void> {
  const db = new FakeFirestore();
  db.set("households/left", { memberUserIds: [OTHER, THIRD], createdBy: THIRD });
  db.set("households/failed", { memberUserIds: [UID, OTHER], createdBy: OTHER });
  db.set("family_ratings/own", { householdId: "left", memberId: UID, stars: 4 });
  db.set("family_ratings/proxy", {
    householdId: "left",
    memberId: "child",
    enteredByUid: UID,
    stars: 5,
  });
  db.set("diner_profiles/kid", { householdId: "left", createdBy: UID });
  db.set("diner_profiles/orphan", { householdId: "gone", createdBy: UID });
  db.set("diner_profiles/waits", { householdId: "failed", createdBy: UID });

  check("the step succeeds", (await eraseUidFromFormerHouseholdRows(asDb(db), UID)) === true);
  check("own verdict is deleted", !db.has("family_ratings/own"));
  const proxy = db.get("family_ratings/proxy") as Doc;
  check(
    "a verdict entered for a child stays without the name",
    proxy?.enteredByUid === "deleted" && proxy?.stars === 5,
  );
  check(
    "a diner profile goes to the household's owner",
    (db.get("diner_profiles/kid") as Doc).createdBy === THIRD,
  );
  check(
    "a profile in a household that is gone has no owner",
    (db.get("diner_profiles/orphan") as Doc).createdBy === "deleted",
  );
  check(
    "a profile where the user is still a member waits for the retry",
    (db.get("diner_profiles/waits") as Doc).createdBy === UID,
  );
  check("…and the probe reports it", (await probeFamilyData(asDb(db), UID)) >= 1);
}

async function scenario_foundedChats(): Promise<void> {
  const db = new FakeFirestore();
  db.set("conversations/left", {
    participantIds: [OTHER, THIRD],
    metadata: { creatorId: UID },
    lastMessage: { senderId: UID, senderDisplayName: "Anna", content: "hej" },
  });
  db.set("conversations/theirs", {
    participantIds: [OTHER, THIRD],
    metadata: { creatorId: OTHER },
    lastMessage: { senderId: OTHER, senderDisplayName: "Bo", content: "hej" },
  });
  db.set("chat_groups/admin", {
    createdBy: UID,
    memberIds: [OTHER, THIRD],
    adminIds: [THIRD],
    conversationId: "left",
  });
  db.set("chat_groups/noadmin", { createdBy: UID, memberIds: [OTHER], adminIds: [] });
  db.set("chat_groups/empty", { createdBy: UID, memberIds: [], adminIds: [] });

  check("the chat step succeeds", (await eraseConversationIdentity(asDb(db), UID)) === true);
  const left = db.get("conversations/left") as Doc;
  const last = left.lastMessage as Doc;
  check("founder is gone from a left chat", (left.metadata as Doc).creatorId === "deleted");
  check(
    "sender, name and text are gone from its preview",
    last.senderId === "deleted" &&
      last.senderDisplayName === "[Raderad användare]" &&
      last.content !== "hej",
  );
  check(
    "another person's chat is untouched",
    ((db.get("conversations/theirs") as Doc).lastMessage as Doc).content === "hej",
  );

  check("the group step succeeds", (await deleteChatGroupMemberships(asDb(db), UID)) === true);
  const founder = (id: string) => (db.get(`chat_groups/${id}`) as Doc).createdBy;
  check("a left group goes to an admin", founder("admin") === THIRD);
  check("…or a member", founder("noadmin") === OTHER);
  check("…or nobody", founder("empty") === "deleted");
}

/** Each field the new steps clear has a leg that catches it when they do not. */
async function scenario_theProbeSeesEachNewField(): Promise<void> {
  const seeds: Record<string, Doc> = {
    "weekly_menu_plans/w": { userId: OTHER, lunchboxes: { mon: { takerIds: [UID] } } },
    "family_ratings/a": { householdId: "h", memberId: UID },
    "family_ratings/b": { householdId: "h", memberId: OTHER, enteredByUid: UID },
    "diner_profiles/d": { householdId: "h", createdBy: UID },
    "conversations/c": { metadata: { creatorId: UID } },
    "conversations/p": { lastMessage: { senderId: UID } },
    "chat_groups/g": { createdBy: UID },
  };
  for (const [docPath, data] of Object.entries(seeds)) {
    const flagged = async (withRow: boolean) => {
      const db = new FakeFirestore();
      if (withRow) db.set(docPath, data);
      const result: DeletionResult = {
        deletedCollections: [],
        failedCollections: [],
        errors: [],
        retained: [],
      };
      await probeResidualData(asDb(db), UID, result);
      return result.failedCollections.includes("residual_data_detected");
    };
    check(
      `the probe reports ${docPath}`,
      (await flagged(true)) && !(await flagged(false)),
    );
  }
}

/**
 * `commitInChunks` swallows a failed chunk unless told otherwise. In the
 * erasure every call must say what it does, and only a loop that checks for
 * itself may swallow.
 */
function scenario_noSilentChunkInTheCascade(): void {
  const dir = path.join(__dirname, "../account/cascade");
  const ownCheck = "ingredient-change-requests.ts";
  const bad: string[] = [];
  let calls = 0;
  for (const file of fs.readdirSync(dir).filter((f) => f.endsWith(".ts"))) {
    const source = fs
      .readFileSync(path.join(dir, file), "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "")
      .replace(/^\s*\/\/.*$/gm, "");
    for (const match of source.matchAll(/\bcommitInChunks(?:<[^(]*>)?\(/g)) {
      calls++;
      let end = match.index + match[0].length;
      for (let depth = 1; depth > 0 && end < source.length; end++) {
        if (source[end] === "(") depth++;
        if (source[end] === ")") depth--;
      }
      const call = source.slice(match.index, end);
      const loud = /\bstrict:\s*(true|"attempt-all")/.test(call);
      if (!loud && file !== ownCheck) bad.push(file);
    }
  }
  check("the scan found the cascade's writes", calls > 10, String(calls));
  check("no erasure write swallows a failed chunk", bad.length === 0, bad.join(", "));
}

async function main(): Promise<void> {
  await scenario_receivedCopyGoesAndSharedRowStays();
  await scenario_everyRewriteStepReportsAFailure();
  await scenario_failedVoteKeepsTheRosterEntry();
  await scenario_keptReportsSurviveAFailure();
  await scenario_scrubRowsToleratesOnlyMissingRows();
  await scenario_othersWeeklyMenus();
  await scenario_formerHouseholds();
  await scenario_foundedChats();
  await scenario_theProbeSeesEachNewField();
  scenario_noSilentChunkInTheCascade();

  finishSuite("Account erasure leftovers");
}

main().catch((err) => {
  console.error("Test runner crashed:", err);
  process.exit(1);
});
