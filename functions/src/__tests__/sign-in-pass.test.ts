/**
 * BUT-2590 — `issueSignInPass`, DI-core tests against fakes. The single-use
 * consume against real Firestore is in `signup-allowlist.integration.test.ts`.
 *
 * Run: npx ts-node src/__tests__/sign-in-pass.test.ts
 */

import * as assert from "assert";
import { HttpsError } from "firebase-functions/v2/https";
import {
  PassAccount,
  SIGN_IN_PASS_RATE_LIMIT_KEY,
  passAccountOf,
  runIssueSignInPass,
  signInPassRef,
} from "../account/sign-in-pass";
import type { Firestore } from "firebase-admin/firestore";

const SIGNED_IN_SEC = 1_800_000_000;

function setup(account: Partial<PassAccount> = {}, limited = false) {
  const written: string[] = [];
  const deps = {
    getAccount: async () => ({
      emailVerified: false,
      disabled: false,
      tokensValidAfterMs: SIGNED_IN_SEC * 1000,
      ...account,
    }),
    enforceRateLimit: async () => {
      if (limited) throw new HttpsError("resource-exhausted", "limit");
    },
    writePass: async (uid: string) => {
      written.push(uid);
    },
    now: () => SIGNED_IN_SEC * 1000,
  };
  const call = (token: Record<string, unknown> = {}) =>
    runIssueSignInPass(deps, {
      uid: "u1",
      token: {
        auth_time: SIGNED_IN_SEC,
        firebase: { sign_in_provider: "password" },
        ...token,
      },
    });
  return { written, call };
}

async function codeOf(p: Promise<unknown>): Promise<string> {
  try {
    await p;
  } catch (err) {
    return (err as { code?: string }).code ?? "no code";
  }
  return "no error";
}

const tests: Array<[string, () => Promise<void>]> = [
  ["an unverified password session gets a pass", async () => {
    const t = setup();
    assert.deepStrictEqual(await t.call(), { issued: true });
    assert.deepStrictEqual(t.written, ["u1"]);
  }],
  ["a verified account needs none and nothing is written", async () => {
    const t = setup({ emailVerified: true });
    assert.deepStrictEqual(await t.call(), { issued: false });
    assert.deepStrictEqual(t.written, []);
  }],
  ["a session from before a revoke gets none", async () => {
    const t = setup({ tokensValidAfterMs: (SIGNED_IN_SEC + 1) * 1000 });
    assert.strictEqual(await codeOf(t.call()), "unauthenticated");
    assert.deepStrictEqual(t.written, []);
  }],
  ["the account's revoke time is read as the Admin SDK writes it", async () => {
    const at = new Date(SIGNED_IN_SEC * 1000).toUTCString();
    assert.deepStrictEqual(
      passAccountOf({ emailVerified: false, disabled: false, tokensValidAfterTime: at }),
      { emailVerified: false, disabled: false, tokensValidAfterMs: SIGNED_IN_SEC * 1000 });
  }],
  ["a disabled account or a missing sign-in time gets none", async () => {
    const off = setup({ disabled: true });
    assert.strictEqual(await codeOf(off.call()), "unauthenticated");
    const bare = setup();
    assert.strictEqual(await codeOf(bare.call({ auth_time: undefined })), "unauthenticated");
    assert.deepStrictEqual([...off.written, ...bare.written], []);
  }],
  ["a guest, Google or custom-token session gets none", async () => {
    for (const p of ["anonymous", "google.com", "custom", undefined]) {
      const t = setup();
      const code = await codeOf(t.call({ firebase: { sign_in_provider: p } }));
      assert.strictEqual(code, "permission-denied", String(p));
      assert.deepStrictEqual(t.written, []);
    }
  }],
  ["a caller over the limit gets none", async () => {
    const t = setup({}, true);
    assert.strictEqual(await codeOf(t.call()), "resource-exhausted");
    assert.deepStrictEqual(t.written, []);
  }],
  ["the pass is not the limiter's own bucket", async () => {
    let id = "";
    const db = { collection: () => ({ doc: (d: string) => { id = d; } }) };
    signInPassRef(db as unknown as Firestore, "u1");
    assert.notStrictEqual(id, `u1_${SIGN_IN_PASS_RATE_LIMIT_KEY}`);
    assert.ok(id.startsWith("u1_"), "erasure finds it on the uid prefix");
  }],
];

async function run(): Promise<void> {
  let failed = 0;
  for (const [name, fn] of tests) {
    try {
      await fn();
      console.log(`  PASS  ${name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${name}: ${(err as Error).message}`);
    }
  }
  console.log(`\n${tests.length - failed}/${tests.length} passed`);
  process.exit(failed ? 1 : 0);
}

void run();
