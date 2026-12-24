/**
 * S-91 (Malin 2026-12-20): server push reaches the mobile app only.
 *
 * `getActiveTokensForUser` is the token lookup every push send goes through
 * (`sendPushToUser` and the silent path in `send-notification.ts`). It must
 * leave out token rows stored with `platform: "web"` while keeping the query
 * itself as it was, so the filter costs no extra read and no new index.
 * The web rows it reads are deactivated, so a later push no longer reads them;
 * a failed deactivation leaves the push as it was. The deactivation logs name
 * the user by a uid prefix and an error by its name and code, not its text.
 *
 * BUT-2668: every push names the account it was sent to.
 *
 * Run with: npx ts-node src/__tests__/fcm-tokens.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { FieldValue } from "firebase-admin/firestore";
import type { Firestore } from "firebase-admin/firestore";
import type { MulticastMessage } from "firebase-admin/messaging";
import { logger } from "firebase-functions/logger";
import {
  deactivateStaleTokens,
  getActiveTokensForUser,
  sendPushToUser,
} from "../shared/fcm-tokens";

interface StoredRow {
  id: string;
  data: Record<string, unknown>;
}

interface QueryLog {
  collections: string[];
  wheres: Array<[string, string, unknown]>;
  gets: number;
  updates: Array<{ id: string; data: Record<string, unknown> }>;
  commits: number;
  failCommit: boolean;
}

// A long uid, so a prefix and the full value are told apart.
const LONG_UID = "uid-long-enough-to-tell-apart-0123456789";

function fakeDb(rows: StoredRow[], log: QueryLog): Firestore {
  const query = {
    where(field: string, op: string, value: unknown) {
      log.wheres.push([field, op, value]);
      return query;
    },
    doc(id: string) {
      return { id };
    },
    async get() {
      log.gets++;
      // Mirrors the two equality filters the production query sends, so a
      // row the query would not return cannot reach the in-memory filter.
      const matching = rows.filter((row) =>
        log.wheres.every(([field, , value]) => row.data[field] === value)
      );
      return {
        docs: matching.map((row) => ({
          id: row.id,
          ref: { id: row.id },
          data: () => row.data,
        })),
      };
    },
  };
  return {
    collection(name: string) {
      log.collections.push(name);
      return query;
    },
    batch() {
      const staged: Array<{ id: string; data: Record<string, unknown> }> = [];
      return {
        update(ref: { id: string }, data: Record<string, unknown>) {
          staged.push({ id: ref.id, data });
        },
        async commit() {
          log.commits++;
          // Lands a macrotask later, so a caller that does not await the
          // commit returns before the write shows up.
          await new Promise((resolve) => setImmediate(resolve));
          // Shaped like a Firestore error: the message names a document path,
          // which carries the uid, and the error has a numeric code.
          if (log.failCommit) {
            throw Object.assign(
              new Error(
                `5 NOT_FOUND: No document to update: user_fcm_tokens/${staged[0]?.id}`
              ),
              { code: 5 }
            );
          }
          log.updates.push(...staged);
        },
      };
    },
  } as unknown as Firestore;
}

function newLog(): QueryLog {
  return {
    collections: [],
    wheres: [],
    gets: 0,
    updates: [],
    commits: 0,
    failCommit: false,
  };
}

interface LogCall {
  level: "info" | "warn";
  args: unknown[];
}

async function captureLogs<T>(run: () => Promise<T>): Promise<{ result: T; calls: LogCall[] }> {
  const calls: LogCall[] = [];
  const target = logger as unknown as Record<"info" | "warn", (...a: unknown[]) => void>;
  const original = { info: target.info, warn: target.warn };
  target.info = (...args: unknown[]) => calls.push({ level: "info", args });
  target.warn = (...args: unknown[]) => calls.push({ level: "warn", args });
  try {
    return { result: await run(), calls };
  } finally {
    target.info = original.info;
    target.warn = original.warn;
  }
}

function payloadOf(call: LogCall | undefined): Record<string, unknown> {
  return (call?.args[1] ?? {}) as Record<string, unknown>;
}

function isServerTimestamp(value: unknown): boolean {
  return (
    value instanceof FieldValue &&
    value.isEqual(FieldValue.serverTimestamp())
  );
}

function sourceFiles(dir: string): string[] {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) return e.name === "__tests__" ? [] : sourceFiles(full);
    return e.name.endsWith(".ts") ? [full] : [];
  });
}

let total = 0;

function check(label: string, ok: boolean, detail?: unknown): number {
  total++;
  if (ok) {
    console.log(`  PASS ${label}`);
    return 0;
  }
  console.log(`  FAIL ${label}`, detail ?? "");
  return 1;
}

const rows: StoredRow[] = [
  { id: "u1_android", data: { userId: "u1", token: "tok-android", isActive: true, platform: "android" } },
  { id: "u1_ios", data: { userId: "u1", token: "tok-ios", isActive: true, platform: "ios" } },
  { id: "u1_web", data: { userId: "u1", token: "tok-web", isActive: true, platform: "web" } },
  { id: "u1_noplatform", data: { userId: "u1", token: "tok-noplatform", isActive: true } },
  { id: "u1_inactive", data: { userId: "u1", token: "tok-inactive", isActive: false, platform: "android" } },
  { id: "u2_android", data: { userId: "u2", token: "tok-other-user", isActive: true, platform: "android" } },
];

async function runTests(): Promise<void> {
  console.log("S-91: push tokens exclude web rows\n");
  let failed = 0;

  {
    const log = newLog();
    const result = await getActiveTokensForUser("u1", fakeDb(rows, log));
    const tokens = [...result.tokens].sort();

    failed += check(
      "web token is not returned",
      !result.tokens.includes("tok-web"),
      result.tokens
    );
    failed += check(
      "web row has no doc-id mapping, so stale cleanup never touches it",
      !result.tokenDocIds.has("tok-web"),
      [...result.tokenDocIds.keys()]
    );
    failed += check(
      "android, ios and a row without platform are kept",
      JSON.stringify(tokens) ===
        JSON.stringify(["tok-android", "tok-ios", "tok-noplatform"]),
      tokens
    );
    failed += check(
      "kept tokens map to their own doc ids",
      result.tokenDocIds.get("tok-android") === "u1_android" &&
        result.tokenDocIds.get("tok-ios") === "u1_ios" &&
        result.tokenDocIds.get("tok-noplatform") === "u1_noplatform",
      [...result.tokenDocIds.entries()]
    );
    failed += check(
      "one read, same collection and the same two filters (no platform filter, no new index)",
      log.gets === 1 &&
        JSON.stringify(log.collections) === JSON.stringify(["user_fcm_tokens"]) &&
        JSON.stringify(log.wheres) ===
          JSON.stringify([
            ["userId", "==", "u1"],
            ["isActive", "==", true],
          ]),
      log
    );
    const webUpdate = log.updates.find((u) => u.id === "u1_web");
    failed += check(
      "the web row is deactivated with reason web_platform_retired and a server time",
      webUpdate !== undefined &&
        webUpdate.data.isActive === false &&
        webUpdate.data.deactivationReason === "web_platform_retired" &&
        isServerTimestamp(webUpdate.data.deactivatedAt) &&
        Object.keys(webUpdate.data).length === 3,
      log.updates
    );
    failed += check(
      "mobile rows are not written, and the web row goes in one commit",
      JSON.stringify(log.updates.map((u) => u.id)) === JSON.stringify(["u1_web"]) &&
        log.commits === 1,
      log
    );
  }

  {
    const log = newLog();
    const webOnly: StoredRow[] = [
      { id: "u3_web", data: { userId: "u3", token: "tok-web-only", isActive: true, platform: "web" } },
    ];
    const result = await getActiveTokensForUser("u3", fakeDb(webOnly, log));
    failed += check(
      "a user with only a web token gets no tokens, so no send is attempted",
      result.tokens.length === 0 && result.tokenDocIds.size === 0,
      result
    );
    failed += check(
      "that user's web row is deactivated before the lookup returns",
      JSON.stringify(log.updates.map((u) => [u.id, u.data.deactivationReason])) ===
        JSON.stringify([["u3_web", "web_platform_retired"]]),
      log.updates
    );
  }

  {
    const log = newLog();
    log.failCommit = true;
    let result: Awaited<ReturnType<typeof getActiveTokensForUser>> | null = null;
    let thrown: unknown = null;
    try {
      result = await getActiveTokensForUser("u1", fakeDb(rows, log));
    } catch (err) {
      thrown = err;
    }
    failed += check(
      "premise: the deactivation commit was attempted and failed",
      log.commits === 1 && log.updates.length === 0,
      log
    );
    failed += check(
      "a failed deactivation does not fail the lookup and the mobile tokens still come back",
      thrown === null &&
        result !== null &&
        JSON.stringify([...result.tokens].sort()) ===
          JSON.stringify(["tok-android", "tok-ios", "tok-noplatform"]),
      thrown ?? result
    );
  }

  {
    const log = newLog();
    log.failCommit = true;
    const longRows: StoredRow[] = [
      { id: `${LONG_UID}_web`, data: { userId: LONG_UID, token: "tok-long-web", isActive: true, platform: "web" } },
    ];
    const { calls } = await captureLogs(() =>
      getActiveTokensForUser(LONG_UID, fakeDb(longRows, log))
    );
    const warns = calls.filter((c) => c.level === "warn");
    const payload = payloadOf(warns[0]);
    failed += check(
      "a failed web-row deactivation logs one structured warning",
      warns.length === 1 &&
        warns[0].args[0] === "[fcm-tokens] web token rows not deactivated" &&
        payload.uid_prefix === LONG_UID.slice(0, 6) &&
        payload.rows === 1 &&
        payload.errName === "Error" &&
        payload.errCode === 5,
      warns
    );
    failed += check(
      "that warning carries neither the full uid nor the error's document path",
      !JSON.stringify(calls).includes(LONG_UID) &&
        !JSON.stringify(calls).includes("user_fcm_tokens/"),
      JSON.stringify(calls)
    );
  }

  {
    const log = newLog();
    const tokenDocIds = new Map([["tok-a", `${LONG_UID}_android`]]);
    const { calls } = await captureLogs(() =>
      deactivateStaleTokens(["tok-a"], tokenDocIds, LONG_UID, fakeDb([], log))
    );
    const infos = calls.filter((c) => c.level === "info");
    failed += check(
      "stale-token deactivation logs the uid prefix and the count, not the uid",
      infos.length === 1 &&
        payloadOf(infos[0]).uid_prefix === LONG_UID.slice(0, 6) &&
        payloadOf(infos[0]).tokens === 1 &&
        !JSON.stringify(calls).includes(LONG_UID),
      JSON.stringify(calls)
    );
    failed += check(
      "premise: the stale row was deactivated with reason fcm_delivery_failure",
      JSON.stringify(log.updates.map((u) => [u.id, u.data.deactivationReason])) ===
        JSON.stringify([[`${LONG_UID}_android`, "fcm_delivery_failure"]]),
      log.updates
    );
  }

  {
    const log = newLog();
    log.failCommit = true;
    const tokenDocIds = new Map([["tok-a", `${LONG_UID}_android`]]);
    let thrown: unknown = null;
    const { calls } = await captureLogs(async () => {
      try {
        await deactivateStaleTokens(["tok-a"], tokenDocIds, LONG_UID, fakeDb([], log));
      } catch (err) {
        thrown = err;
      }
    });
    const warns = calls.filter((c) => c.level === "warn");
    const payload = payloadOf(warns[0]);
    failed += check(
      "a failed stale-token write is not thrown and logs one structured warning",
      thrown === null &&
        log.commits === 1 &&
        warns.length === 1 &&
        warns[0].args[0] === "[fcm-tokens] stale tokens not deactivated" &&
        payload.uid_prefix === LONG_UID.slice(0, 6) &&
        payload.tokens === 1 &&
        payload.errName === "Error" &&
        payload.errCode === 5,
      thrown ?? warns
    );
    failed += check(
      "that warning carries neither the full uid nor the error's document path",
      !JSON.stringify(calls).includes(LONG_UID) &&
        !JSON.stringify(calls).includes("user_fcm_tokens/"),
      JSON.stringify(calls)
    );
  }

  {
    // No Firebase app exists in this process, so resolving the default
    // Firestore before the empty-list return would reject here.
    let thrown: unknown = null;
    try {
      await deactivateStaleTokens([], new Map(), "u1");
    } catch (err) {
      thrown = err;
    }
    failed += check(
      "an empty stale-token list returns without resolving Firestore",
      thrown === null,
      thrown
    );
  }

  {
    const log = newLog();
    const mobileOnly = rows.filter((row) => row.data.platform !== "web");
    await getActiveTokensForUser("u1", fakeDb(mobileOnly, log));
    failed += check(
      "with no web rows nothing is committed",
      log.commits === 0 && log.updates.length === 0,
      log
    );
  }

  {
    const sent: MulticastMessage[] = [];
    await sendPushToUser(
      "u1",
      { title: "Hej", body: "Test" },
      { route: "/recipe", recipientUid: "someone-else" },
      {
        getTokens: async () => ({
          tokens: ["tok-android"],
          tokenDocIds: new Map([["tok-android", "u1_android"]]),
        }),
        send: async (message) => {
          sent.push(message);
          return {
            responses: [{ success: true }],
            successCount: 1,
            failureCount: 0,
          };
        },
      }
    );
    failed += check(
      "a push names its recipient, whatever the caller put there, and keeps the rest",
      sent.length === 1 &&
        JSON.stringify(sent[0].data) ===
          JSON.stringify({ route: "/recipe", recipientUid: "u1" }),
      sent
    );
  }

  {
    const root = path.resolve(__dirname, "..");
    const senders = sourceFiles(root)
      .map((file) => ({
        file: path.relative(root, file).split(path.sep).join("/"),
        text: fs.readFileSync(file, "utf8"),
      }))
      .filter(({ text }) => /firebase-admin\/messaging|\.messaging\(/.test(text));
    // A new sender belongs in sendPushToUser. If it cannot, give it a
    // withRecipient of its own before adding it here.
    failed += check(
      "only the two known files can hand a message to FCM",
      JSON.stringify(senders.map((s) => s.file).sort()) ===
        JSON.stringify(["notifications/send-notification.ts", "shared/fcm-tokens.ts"]),
      senders.map((s) => s.file)
    );
    for (const { file, text } of senders) {
      const messages = text.match(/: MulticastMessage = \{/g)?.length ?? 0;
      const named = text.match(/^ {4}data: withRecipient\(/gm)?.length ?? 0;
      failed += check(
        `${file}: every message built names its recipient`,
        messages === 1 && named === messages,
        { messages, named }
      );
    }
  }

  console.log(
    `\n${total - failed}/${total} passed` + (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
