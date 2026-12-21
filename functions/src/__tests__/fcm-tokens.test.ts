/**
 * S-91 (Malin 2026-12-20): server push reaches the mobile app only.
 *
 * `getActiveTokensForUser` is the token lookup every push send goes through
 * (`sendPushToUser` and the silent path in `send-notification.ts`). It must
 * leave out token rows stored with `platform: "web"` while keeping the query
 * itself as it was, so the filter costs no extra read and no new index.
 *
 * Run with: npx ts-node src/__tests__/fcm-tokens.test.ts
 */

import type { Firestore } from "firebase-admin/firestore";
import { getActiveTokensForUser } from "../shared/fcm-tokens";

interface StoredRow {
  id: string;
  data: Record<string, unknown>;
}

interface QueryLog {
  collections: string[];
  wheres: Array<[string, string, unknown]>;
  gets: number;
}

function fakeDb(rows: StoredRow[], log: QueryLog): Firestore {
  const query = {
    where(field: string, op: string, value: unknown) {
      log.wheres.push([field, op, value]);
      return query;
    },
    async get() {
      log.gets++;
      // Mirrors the two equality filters the production query sends, so a
      // row the query would not return cannot reach the in-memory filter.
      const matching = rows.filter((row) =>
        log.wheres.every(([field, , value]) => row.data[field] === value)
      );
      return {
        docs: matching.map((row) => ({ id: row.id, data: () => row.data })),
      };
    },
  };
  return {
    collection(name: string) {
      log.collections.push(name);
      return query;
    },
  } as unknown as Firestore;
}

function newLog(): QueryLog {
  return { collections: [], wheres: [], gets: 0 };
}

function check(label: string, ok: boolean, detail?: unknown): number {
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
  }

  const total = 6;
  console.log(
    `\n${total - failed}/${total} passed` + (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
