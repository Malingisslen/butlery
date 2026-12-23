/**
 * Emulator-backed integration test for the pre-release-audit B1
 * `acceptFriendRequest` callable core (`acceptFriendRequestWithDeps`).
 *
 * Runs against a REAL Firestore emulator so the transaction semantics —
 * mutual friend-doc writes, request status flip, and `friendsCount`
 * increment-only-when-both-created — are exercised for real, including the
 * idempotency guarantee (re-accept does NOT double-count).
 *
 * The Admin SDK bypasses rules, so seeding is plain writes. Pointing Admin at
 * the emulator only needs `FIRESTORE_EMULATOR_HOST` set BEFORE
 * `initializeApp`.
 *
 * Prerequisite: Firestore emulator running locally
 * (`bash .claude/hooks/ensure-firestore-emulator.sh`).
 *
 * Run: npx ts-node src/__tests__/accept-friend-request.integration.test.ts
 */

const PROJECT_ID = "butlery-accept-friend-integration";
const EMULATOR_HOST = "127.0.0.1:8080";

process.env.FIRESTORE_EMULATOR_HOST = EMULATOR_HOST;
process.env.GCLOUD_PROJECT = PROJECT_ID;

// eslint-disable-next-line @typescript-eslint/no-require-imports
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) {
  initializeApp({ projectId: PROJECT_ID });
}
const db = getFirestore();

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  acceptFriendRequestWithDeps,
} = require("../social/accept-friend-request");

// Per-run suffix so re-runs against a non-wiped emulator don't collide.
const RUN = Date.now().toString(36);

let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: string): void {
  run++;
  if (ok) {
    console.log(`  PASS  ${name}`);
  } else {
    failed++;
    console.log(`  FAIL  ${name}`);
    if (detail) console.log(`        ${detail}`);
  }
}

async function expectThrows(
  name: string,
  fn: () => Promise<unknown>,
  codeIncludes?: string,
): Promise<void> {
  try {
    await fn();
    check(name, false, "expected a throw, but it resolved");
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    const code = (err as { code?: string }).code ?? "";
    const ok = codeIncludes ? code.includes(codeIncludes) : true;
    check(name, ok, ok ? undefined : `wrong error: code=${code} msg=${msg}`);
  }
}

async function seedRequest(
  requestId: string,
  fromUserId: string,
  toUserId: string,
  status: string,
  type = "friend",
): Promise<void> {
  await db.collection("social_requests").doc(requestId).set({
    type,
    fromUserId,
    toUserId,
    status,
    sentAt: FieldValue.serverTimestamp(),
  });
}

async function seedProfile(uid: string, displayName: string): Promise<void> {
  await db.collection("public_profiles").doc(uid).set({
    displayName,
    friendsCount: 0,
  });
}

async function friendsCount(uid: string): Promise<number> {
  const snap = await db.collection("public_profiles").doc(uid).get();
  return (snap.data()?.friendsCount as number | undefined) ?? -1;
}

async function friendDocExists(ownerUid: string, friendUid: string): Promise<boolean> {
  const snap = await db
    .collection("users").doc(ownerUid)
    .collection("friends").doc(friendUid)
    .get();
  return snap.exists;
}

async function requestStatus(requestId: string): Promise<unknown> {
  const snap = await db.collection("social_requests").doc(requestId).get();
  return snap.data()?.status;
}

/** Two people with an accepted request, who became friends through it. */
async function seedFriends(tag: string): Promise<{
  from: string; to: string; reqId: string;
}> {
  const from = `from-${tag}-${RUN}`;
  const to = `to-${tag}-${RUN}`;
  const reqId = `req-${tag}-${RUN}`;
  await seedProfile(from, "Alice");
  await seedProfile(to, "Bob");
  await seedRequest(reqId, from, to, "pending");
  await acceptFriendRequestWithDeps(db, to, reqId);
  return { from, to, reqId };
}

/** What the app's `removeMutualFriends` does to the friend docs. */
async function endFriendship(a: string, b: string): Promise<void> {
  await db.doc(`users/${a}/friends/${b}`).delete();
  await db.doc(`users/${b}/friends/${a}`).delete();
}

async function run_(): Promise<void> {
  console.log("acceptFriendRequest integration tests (pre-release audit B1)\n");
  console.log("=============================\n");

  // ── Happy path: recipient accepts a pending request ──
  {
    const from = `from-happy-${RUN}`;
    const to = `to-happy-${RUN}`;
    const reqId = `req-happy-${RUN}`;
    await seedProfile(from, "Alice");
    await seedProfile(to, "Bob");
    await seedRequest(reqId, from, to, "pending");

    const res = await acceptFriendRequestWithDeps(db, to, reqId);
    check("happy: returns success, not alreadyFriends", res.success === true && res.alreadyFriends === false,
      JSON.stringify(res));
    check("happy: from→to friend doc created", await friendDocExists(from, to));
    check("happy: to→from friend doc created", await friendDocExists(to, from));
    const reqSnap = await db.collection("social_requests").doc(reqId).get();
    check("happy: request marked accepted", reqSnap.data()?.status === "accepted");
    check("happy: from friendsCount incremented to 1", (await friendsCount(from)) === 1);
    check("happy: to friendsCount incremented to 1", (await friendsCount(to)) === 1);

    // ── Idempotency: re-accepting must NOT double-count ──
    const res2 = await acceptFriendRequestWithDeps(db, to, reqId);
    check("idempotent: reports alreadyFriends", res2.alreadyFriends === true);
    check("idempotent: from friendsCount still 1", (await friendsCount(from)) === 1);
    check("idempotent: to friendsCount still 1", (await friendsCount(to)) === 1);
  }

  // ── Only the recipient may accept ──
  {
    const from = `from-perm-${RUN}`;
    const to = `to-perm-${RUN}`;
    const reqId = `req-perm-${RUN}`;
    await seedProfile(from, "Alice");
    await seedProfile(to, "Bob");
    await seedRequest(reqId, from, to, "pending");
    // The SENDER tries to accept their own outbound request.
    await expectThrows(
      "rejects acceptance by a non-recipient (sender)",
      () => acceptFriendRequestWithDeps(db, from, reqId),
      "permission-denied",
    );
    check("non-recipient: no friend doc created", !(await friendDocExists(from, to)));
  }

  // ── Non-pending request is rejected ──
  {
    const from = `from-stale-${RUN}`;
    const to = `to-stale-${RUN}`;
    const reqId = `req-stale-${RUN}`;
    await seedProfile(from, "Alice");
    await seedProfile(to, "Bob");
    await seedRequest(reqId, from, to, "rejected");
    await expectThrows(
      "rejects a rejected/expired request",
      () => acceptFriendRequestWithDeps(db, to, reqId),
      "failed-precondition",
    );
  }

  // ── BUT-2623: a request is consent once ──
  {
    const { from, to, reqId } = await seedFriends("ended");
    await endFriendship(from, to);
    await expectThrows(
      "ended friendship: the spent request is refused",
      () => acceptFriendRequestWithDeps(db, to, reqId),
      "failed-precondition",
    );
    check("ended friendship: sender's friend doc not recreated", !(await friendDocExists(from, to)));
    check("ended friendship: recipient's friend doc not recreated", !(await friendDocExists(to, from)));

    // The rules let the removed person write the row in their OWN list.
    await db.doc(`users/${to}/friends/${from}`).set({ displayNameLower: "alice" });
    await expectThrows(
      "ended friendship: a self-written half does not revive it",
      () => acceptFriendRequestWithDeps(db, to, reqId),
      "failed-precondition",
    );
    check("self-written half: sender's friend doc not recreated", !(await friendDocExists(from, to)));
    await db.doc(`users/${to}/friends/${from}`).delete();

    // A new request makes them friends again, beside the old spent row.
    await seedRequest(`${reqId}-new`, from, to, "pending");
    const again = await acceptFriendRequestWithDeps(db, to, `${reqId}-new`);
    check("a new request makes them friends again",
      again.alreadyFriends === false &&
        (await friendDocExists(from, to)) && (await friendDocExists(to, from)));
  }

  // ── BUT-2623: accepting closes the pair's other unanswered requests ──
  {
    const from = `from-dup-${RUN}`;
    const to = `to-dup-${RUN}`;
    await seedProfile(from, "Alice");
    await seedProfile(to, "Bob");
    await seedRequest(`dup-1-${RUN}`, from, to, "pending");
    await seedRequest(`dup-2-${RUN}`, from, to, "pending");
    await seedRequest(`dup-crossed-${RUN}`, to, from, "pending");
    await seedRequest(`dup-group-${RUN}`, from, to, "pending", "groupInvitation");
    await acceptFriendRequestWithDeps(db, to, `dup-1-${RUN}`);
    check("duplicates: the accepted one is accepted", (await requestStatus(`dup-1-${RUN}`)) === "accepted");
    check("duplicates: a second one the same way is closed", (await requestStatus(`dup-2-${RUN}`)) === "expired");
    check("duplicates: a crossed one is closed", (await requestStatus(`dup-crossed-${RUN}`)) === "expired");
    check("duplicates: a group invitation is left alone", (await requestStatus(`dup-group-${RUN}`)) === "pending");
    await endFriendship(from, to);
    await expectThrows(
      "duplicates: the closed one cannot revive the friendship",
      () => acceptFriendRequestWithDeps(db, to, `dup-2-${RUN}`),
      "failed-precondition",
    );
    await expectThrows(
      "duplicates: nor can the crossed one",
      () => acceptFriendRequestWithDeps(db, from, `dup-crossed-${RUN}`),
      "failed-precondition",
    );
  }

  // ── BUT-2623: only a friend request is consent to a friendship ──
  for (const type of ["groupInvitation", "recipeShareRequest", "listInvitation"]) {
    const from = `from-${type}-${RUN}`;
    const to = `to-${type}-${RUN}`;
    await seedRequest(`req-${type}-${RUN}`, from, to, "pending", type);
    await expectThrows(
      `a ${type} is refused`,
      () => acceptFriendRequestWithDeps(db, to, `req-${type}-${RUN}`),
      "failed-precondition",
    );
    check(`${type}: no friend doc created`,
      !(await friendDocExists(from, to)) && !(await friendDocExists(to, from)));
  }

  // ── BUT-2623: a block either way refuses, with a spent request's answer ──
  for (const side of ["sender", "recipient"]) {
    const from = `from-block-${side}-${RUN}`;
    const to = `to-block-${side}-${RUN}`;
    await seedRequest(`req-block-${side}-${RUN}`, from, to, "pending");
    const id = side === "sender" ? `${from}_${to}` : `${to}_${from}`;
    await db.collection("blocks").doc(id).set({});
    let message = "";
    try {
      await acceptFriendRequestWithDeps(db, to, `req-block-${side}-${RUN}`);
    } catch (err) {
      message = (err as Error).message;
    }
    check(`blocked by the ${side}: refused without naming the block`,
      message === "Friend request is no longer pending.", message);
    check(`blocked by the ${side}: no friend doc created`,
      !(await friendDocExists(from, to)) && !(await friendDocExists(to, from)));
  }

  // ── BUT-2661: an account being erased makes no new friend, either way ──
  for (const side of ["sender", "recipient"]) {
    const from = `from-erasing-${side}-${RUN}`;
    const to = `to-erasing-${side}-${RUN}`;
    await seedRequest(`req-erasing-${side}-${RUN}`, from, to, "pending");
    const marker = db.collection("erasures_in_progress").doc(side === "sender" ? from : to);
    await marker.set({ startedAtMs: Date.now() });
    let message = "";
    try {
      await acceptFriendRequestWithDeps(db, to, `req-erasing-${side}-${RUN}`);
    } catch (err) {
      message = (err as Error).message;
    }
    check(`${side} being erased: refused as no longer pending`,
      message === "Friend request is no longer pending.", message);
    check(`${side} being erased: no friend doc created`,
      !(await friendDocExists(from, to)) && !(await friendDocExists(to, from)));
    await marker.delete();
    await acceptFriendRequestWithDeps(db, to, `req-erasing-${side}-${RUN}`);
    check(`${side} not being erased: accepted`, await friendDocExists(from, to));
  }

  // ── Missing request is rejected ──
  {
    await expectThrows(
      "rejects a missing request",
      () => acceptFriendRequestWithDeps(db, `nobody-${RUN}`, `ghost-${RUN}`),
      "not-found",
    );
  }

  console.log(`\n${run - failed}/${run} passed` + (failed ? `, ${failed} failed` : ""));
  if (failed > 0) process.exit(1);
}

run_().catch((err) => {
  console.error(err);
  process.exit(1);
});
