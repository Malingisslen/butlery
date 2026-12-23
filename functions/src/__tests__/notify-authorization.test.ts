/**
 * Who may push to whom (`mayNotify`), and that both callables ask.
 *
 * The caller can write a row in their OWN friend list, so only the target's
 * list counts.
 *
 * Run with: npx ts-node src/__tests__/notify-authorization.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { Firestore } from "firebase-admin/firestore";
import { mayNotify } from "../notifications/notify-authorization";
import type { NotifiableRequestType } from "../notifications/client-notification-types";

const ME = "caller";
const YOU = "target";

/** Holds existing document paths and `from>to:status:type` requests. */
function fakeDb(paths: string[], requests: string[] = []): Firestore {
  const docRef = (p: string) => ({
    get: async () => ({ exists: paths.includes(p) }),
    collection: (sub: string) => collectionRef(`${p}/${sub}`),
  });
  const queryRef = (filters: Record<string, string>) => ({
    where: (field: string, op: string, value: string) => {
      if (op !== "==") throw new Error(`unexpected op ${op}`);
      return queryRef({ ...filters, [field]: value });
    },
    limit: () => queryRef(filters),
    get: async () => ({
      empty: !requests.some((r) => {
        const [pair, status, type] = r.split(":");
        return (
          pair === `${filters.fromUserId}>${filters.toUserId}` &&
          (filters.status === undefined || status === filters.status) &&
          (filters.type === undefined || type === filters.type)
        );
      }),
    }),
  });
  const collectionRef = (p: string) => ({
    doc: (id: string) => docRef(`${p}/${id}`),
    ...queryRef({}),
  });
  return { collection: collectionRef } as unknown as Firestore;
}

const FRIEND = `users/${YOU}/friends/${ME}`;

type Case = [string, NotifiableRequestType | undefined, string[], string[], boolean];

const PENDING = `${ME}>${YOU}:pending:friend`;

const cases: Case[] = [
  ["the target has the caller as a friend", undefined, [FRIEND], [], true],
  ["a stranger", "friend", [], [], false],
  ["only the caller's own list names the target", undefined,
    [`users/${ME}/friends/${YOU}`], [], false],
  ["the caller sent a friend request", "friend", [], [PENDING], true],
  ["the caller sent a recipe share request", "recipeShareRequest", [],
    [`${ME}>${YOU}:pending:recipeShareRequest`], true],
  ["a pending friend request, for a friends-only type", undefined, [], [PENDING], false],
  ["a pending friend request, for a recipe share request", "recipeShareRequest",
    [], [PENDING], false],
  ["a pending group invitation", "friend", [],
    [`${ME}>${YOU}:pending:groupInvitation`], false],
  ["a pending list invitation", "recipeShareRequest", [],
    [`${ME}>${YOU}:pending:listInvitation`], false],
  ["the target rejected the caller's request", "friend", [],
    [`${ME}>${YOU}:rejected:friend`], false],
  ["no longer friends, the caller's accepted request left", "friend", [],
    [`${ME}>${YOU}:accepted:friend`], false],
  ["only the target asked the caller", "friend", [],
    [`${YOU}>${ME}:pending:friend`], false],
  ["a friend the target has blocked", undefined, [FRIEND, `blocks/${YOU}_${ME}`], [], false],
  ["a friend the caller has blocked", undefined, [FRIEND, `blocks/${ME}_${YOU}`], [], false],
  ["a request across a block", "friend", [`blocks/${YOU}_${ME}`], [PENDING], false],
];

async function run(): Promise<void> {
  let failed = 0;
  const report = (name: string, ok: boolean) => {
    if (!ok) failed++;
    console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}`);
  };

  for (const [name, request, paths, requests, expected] of cases) {
    const got = await mayNotify(ME, YOU, request, fakeDb(paths, requests));
    report(`${name}: ${expected ? "allowed" : "refused"}`, got === expected);
  }

  const nested = `x/friends/${ME}`;
  report("a target id with a slash: refused",
    !(await mayNotify(ME, nested, undefined, fakeDb([`users/${nested}/friends/${ME}`]))));

  const source = fs.readFileSync(
    path.resolve(__dirname, "../notifications/send-notification.ts"),
    "utf8"
  );
  const [single, batch] = source.split("export const sendNotificationBatch");
  report("sendNotification asks before it sends",
    /!\(await mayNotify\(callerUid, targetUserId, spec\.request\)\)[\s\S]*permission-denied[\s\S]*dispatchNotification\(\{/.test(single));
  report("sendNotificationBatch asks before it sends",
    /mayNotify\(callerUid, n\.targetUserId, spec\.request\)[\s\S]*!\(await allowed\(\)\)[\s\S]*permission-denied[\s\S]*sendNotificationInternal\(/.test(batch));

  const total = cases.length + 3;
  console.log(`\n${total - failed}/${total} passed` + (failed ? `, ${failed} failed` : ""));
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
