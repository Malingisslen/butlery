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

const ME = "caller";
const YOU = "target";

/** Holds existing document paths and `from>to:status` requests. */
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
      empty: !requests.some(
        (r) =>
          r.startsWith(`${filters.fromUserId}>${filters.toUserId}:`) &&
          (filters.status === undefined || r.endsWith(`:${filters.status}`))
      ),
    }),
  });
  const collectionRef = (p: string) => ({
    doc: (id: string) => docRef(`${p}/${id}`),
    ...queryRef({}),
  });
  return { collection: collectionRef } as unknown as Firestore;
}

const FRIEND = `users/${YOU}/friends/${ME}`;

const cases: [string, string[], string[], boolean][] = [
  ["the target has the caller as a friend", [FRIEND], [], true],
  ["a stranger", [], [], false],
  ["only the caller's own list names the target", [`users/${ME}/friends/${YOU}`], [], false],
  ["the caller sent a friend request", [], [`${ME}>${YOU}:pending`], true],
  ["the target rejected the caller's request", [], [`${ME}>${YOU}:rejected`], false],
  ["no longer friends, the caller's accepted request left", [], [`${ME}>${YOU}:accepted`], false],
  ["the target sent a friend request", [], [`${YOU}>${ME}:pending`], true],
  ["no longer friends, the target's accepted request left", [], [`${YOU}>${ME}:accepted`], false],
  ["the target's request, rejected since", [], [`${YOU}>${ME}:rejected`], false],
  ["a friend the target has blocked", [FRIEND, `blocks/${YOU}_${ME}`], [], false],
  ["a friend the caller has blocked", [FRIEND, `blocks/${ME}_${YOU}`], [], false],
  ["a request across a block", [`blocks/${YOU}_${ME}`], [`${ME}>${YOU}:pending`], false],
];

async function run(): Promise<void> {
  let failed = 0;
  const report = (name: string, ok: boolean) => {
    if (!ok) failed++;
    console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}`);
  };

  for (const [name, paths, requests, expected] of cases) {
    const got = await mayNotify(ME, YOU, fakeDb(paths, requests));
    report(`${name}: ${expected ? "allowed" : "refused"}`, got === expected);
  }

  const nested = `x/friends/${ME}`;
  report("a target id with a slash: refused",
    !(await mayNotify(ME, nested, fakeDb([`users/${nested}/friends/${ME}`]))));

  const source = fs.readFileSync(
    path.resolve(__dirname, "../notifications/send-notification.ts"),
    "utf8"
  );
  const [single, batch] = source.split("export const sendNotificationBatch");
  report("sendNotification asks before it sends",
    /!\(await mayNotify\(callerUid, targetUserId\)\)[\s\S]*permission-denied[\s\S]*dispatchNotification\(\{/.test(single));
  report("sendNotificationBatch asks before it sends",
    /!\(await mayNotify\(callerUid, targetId\)\)[\s\S]*permission-denied[\s\S]*sendNotificationInternal\(/.test(batch));

  const total = cases.length + 3;
  console.log(`\n${total - failed}/${total} passed` + (failed ? `, ${failed} failed` : ""));
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
