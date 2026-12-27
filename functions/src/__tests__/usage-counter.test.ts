/**
 * What `countUsage` may store and say: totals per day for a consenting
 * account, and nothing that shows who asked or what the question was about.
 *
 * Run: npx ts-node src/__tests__/usage-counter.test.ts
 */

import * as assert from "node:assert/strict";
import { FieldValue, Firestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { CallableRequest, HttpsError } from "firebase-functions/v2/https";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-usage-counter" });
}

// eslint-disable-next-line @typescript-eslint/no-require-imports
const counter = require("../analytics/usage-counter");
// The callable looks this up at call time, so replacing the export steers it.
// eslint-disable-next-line @typescript-eslint/no-require-imports
const admin = require("firebase-admin/firestore");
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { runTests } = require("./_unit-runner");

const UID = "user-1";
const NOW = Date.UTC(2026, 11, 27, 23, 30);
const DAY = "analytics/allergyQuestions/daily/2026-12-27";

interface Write {
  path: string;
  data: Record<string, unknown>;
  options: unknown;
}

function fakeDb(consent: Record<string, unknown> | undefined) {
  const writes: Write[] = [];
  const ref = (path: string): unknown => ({
    get: async () => ({
      data: () => (path === `users/${UID}/consent/current` ? consent : undefined),
    }),
    set: async (data: Record<string, unknown>, options: unknown) => {
      writes.push({ path, data, options });
    },
    collection: (name: string) => ({
      doc: (id: string) => ref(`${path}/${name}/${id}`),
    }),
  });
  const db = {
    doc: ref,
    collection: (name: string) => ({
      doc: (id: string) => ref(`${name}/${id}`),
    }),
  };
  return { writes, db: db as unknown as Firestore };
}

const CONSENTED = { purposes: { analytics: true } };

async function count(
  answer: string,
  consent: Record<string, unknown> | undefined,
): Promise<Write[]> {
  const { writes, db } = fakeDb(consent);
  await counter.countUsageWithDeps(
    db,
    UID,
    counter.parseUsageAnswer({ question: "allergyDoubt", answer }),
    NOW,
  );
  return writes;
}

/** Runs the deployed callable against a fake store. */
async function call(
  auth: unknown,
  data: unknown,
  consent: Record<string, unknown> = CONSENTED,
  broken = false,
) {
  const { writes, db } = fakeDb(consent);
  const realStore = Object.getOwnPropertyDescriptor(admin, "getFirestore")!;
  Object.defineProperty(admin, "getFirestore", {
    configurable: true,
    enumerable: true,
    value: () => {
      if (broken) throw Object.assign(new Error("down"), { code: 14 });
      return db;
    },
  });
  try {
    const result = await counter.countUsage.run({
      auth,
      data,
    } as unknown as CallableRequest<unknown>);
    return { result, writes, code: undefined };
  } catch (e) {
    return { result: undefined, writes, code: (e as HttpsError).code };
  } finally {
    Object.defineProperty(admin, "getFirestore", realStore);
  }
}

const YES = { question: "allergyDoubt", answer: "yes" };
const signedIn = { uid: UID, token: {} };

void (async () => {
  await runTests("countUsage", [
    {
      name: "a yes adds one asked and one yes, and stores nothing else",
      fn: async () => {
        assert.deepEqual(await count("yes", CONSENTED), [
          {
            path: DAY,
            data: {
              date: "2026-12-27",
              asked: FieldValue.increment(1),
              yes: FieldValue.increment(1),
            },
            options: { merge: true },
          },
        ]);
      },
    },
    {
      name: "a no adds one asked and one no",
      fn: async () => {
        const [write] = await count("no", CONSENTED);
        assert.deepEqual(Object.keys(write.data).sort(), ["asked", "date", "no"]);
      },
    },
    {
      name: "a question closed without an answer adds one asked only",
      fn: async () => {
        const [write] = await count("none", CONSENTED);
        assert.deepEqual(Object.keys(write.data).sort(), ["asked", "date"]);
      },
    },
    {
      name: "nothing is stored without a clear yes to analytics",
      fn: async () => {
        for (const consent of [
          undefined,
          {},
          { purposes: {} },
          { purposes: { analytics: false } },
          { purposes: { analytics: "true" } },
          { purposes: { analytics: 1 } },
          { purposes: { marketing: true } },
        ]) {
          assert.deepEqual(await count("yes", consent), []);
        }
      },
    },
    {
      name: "anything but the fixed values is refused before a write",
      fn: async () => {
        for (const data of [
          undefined,
          null,
          "yes",
          [],
          {},
          { question: "allergyDoubt" },
          { question: "allergyDoubt", answer: "maybe" },
          { question: "allergyDoubt", answer: true },
          { question: "allergyDoubt", answer: ["yes"] },
          { question: "toString", answer: "yes" },
          { question: "nötter", answer: "yes" },
          { ...YES, word: "nötter" },
        ]) {
          const { code, writes } = await call(signedIn, data);
          assert.equal(code, "invalid-argument", JSON.stringify(data));
          assert.deepEqual(writes, []);
        }
      },
    },
    {
      name: "a signed-out caller and a guest are refused",
      fn: async () => {
        const out = await call(undefined, YES);
        assert.equal(out.code, "unauthenticated");
        assert.deepEqual(out.writes, []);
        const guest = await call(
          { uid: UID, token: { firebase: { sign_in_provider: "anonymous" } } },
          YES,
        );
        assert.equal(guest.code, "permission-denied");
        assert.deepEqual(guest.writes, []);
      },
    },
    {
      name: "an account past its cap adds nothing until the next day, and others still do",
      fn: async () => {
        const eager = { uid: "eager", token: {} };
        let stored = 0;
        const { writes, db } = fakeDb(undefined);
        const consenting = {
          ...db,
          doc: () => ({ get: async () => ({ data: () => CONSENTED }) }),
        };
        const real = Object.getOwnPropertyDescriptor(admin, "getFirestore")!;
        Object.defineProperty(admin, "getFirestore", {
          configurable: true,
          enumerable: true,
          value: () => consenting,
        });
        const realNow = Date.now;
        const run = (auth: unknown) =>
          counter.countUsage.run({ auth, data: YES } as never);
        try {
          for (let i = 0; i < counter.DAILY_CAP + 5; i++) {
            assert.deepEqual(await run(eager), {});
          }
          stored = writes.length;
          await run({ uid: "other", token: {} });
          Date.now = () => realNow() + 24 * 60 * 60 * 1000;
          await run(eager);
        } finally {
          Date.now = realNow;
          Object.defineProperty(admin, "getFirestore", real);
        }
        assert.equal(stored, counter.DAILY_CAP);
        assert.equal(writes.length, counter.DAILY_CAP + 2);
        // Totals only: no bucket or other document names the account.
        for (const w of writes) {
          assert.match(w.path, /^analytics\/allergyQuestions\/daily\//);
        }
      },
    },
    {
      name: "the reply is the same whatever was answered or counted",
      fn: async () => {
        for (const answer of ["yes", "no", "none"]) {
          const { result } = await call(signedIn, { ...YES, answer });
          assert.deepEqual(result, {});
        }
        const refused = await call(signedIn, YES, {});
        assert.deepEqual(refused.result, {});
        assert.deepEqual(refused.writes, []);
      },
    },
    {
      name: "a failed store gives the same reply and a log line about nobody",
      fn: async () => {
        const lines: string[] = [];
        const streams = [process.stdout, process.stderr];
        const real = streams.map((s) => s.write);
        for (const s of streams) {
          s.write = ((line: string) => lines.push(String(line)) > 0) as never;
        }
        let down;
        try {
          down = await call(signedIn, YES, CONSENTED, true);
        } finally {
          streams.forEach((s, i) => (s.write = real[i]));
        }
        assert.deepEqual(down.result, {});
        assert.equal(lines.length, 1);
        assert.deepEqual(JSON.parse(lines[0]), {
          severity: "WARNING",
          message: "[countUsage] a count was not stored",
          code: 14,
        });
      },
    },
  ]);
})();
