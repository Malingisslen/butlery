/**
 * BUT-2169: the `shared_content` rules a block leans on.
 *
 *   - `blockHeldUserIds` / `blockHeld` are server-written: a client can neither
 *     create them nor change them, nor put a held person back into
 *     `sharedToUserIds`, nor give them a member row.
 *   - A share to someone who has blocked the sharer is refused through the
 *     sharer's block mirror, on create and whenever the recipient list gains
 *     someone. A list that only shrinks never consults the mirror.
 *
 * Prerequisite: Firestore emulator on 127.0.0.1:8080.
 * Run with: npx ts-node src/__tests__/shared-content-block-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { arrayRemove, arrayUnion, documentId, serverTimestamp } from "firebase/firestore";

const PROJECT_ID = "butlery-rules-shared-content-block";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");
const RUN = Date.now().toString(36);
const CLAIMS = { ageCompliant: true, email_verified: true };
const DAY_MS = 24 * 60 * 60 * 1000;

let env: RulesTestEnvironment;

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

function stamp(key: string): Record<string, unknown> {
  return {
    lastWrite: serverTimestamp(),
    expireAt: new Date(Date.now() + 2 * DAY_MS),
    lastDocId: key,
  };
}

async function seed(docPath: string, data: Record<string, unknown>): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(docPath).set(data);
  });
}

async function seedMirror(uid: string, blockedBy: string[]): Promise<void> {
  await seed(`users/${uid}/block_mirror/current`, {
    blockedByUserIds: blockedBy,
    sourceRev: 1,
    truncated: false,
  });
}

/** The create `BaseSharedContentRepository.createSharedContent` sends. */
async function share(
  uid: string,
  tag: string,
  recipients: string[],
  extra: Record<string, unknown> = {},
  id = `sc-${tag}-${RUN}`,
): Promise<void> {
  const db = env.authenticatedContext(uid, CLAIMS).firestore();
  const batch = db.batch();
  batch.set(db.doc(`shared_content/${id}`), {
    contentType: "menu",
    sharedByUserId: uid,
    sharedByDisplayName: "Anna",
    sharedAt: new Date(),
    sharedToUserIds: [uid, ...recipients],
    ...extra,
  });
  batch.set(db.doc(`users/${uid}/rate_limits/shared_content`), stamp(id), { merge: true });
  await batch.commit();
}

function u(name: string): string {
  return `${name}-${RUN}`;
}

// ---- create

test("create: a share to someone who has not blocked the sharer is allowed", async () => {
  const sharer = u("c1-sharer");
  await assertSucceeds(share(sharer, "c1", [u("c1-friend")]));
});

test("create: a share to someone who has blocked the sharer is denied", async () => {
  const sharer = u("c2-sharer");
  const blocker = u("c2-blocker");
  await seedMirror(sharer, [blocker]);
  await assertFails(share(sharer, "c2", [blocker]));
});

test("create: the same sharer with the same mirror may still share with someone else", async () => {
  const sharer = u("c3-sharer");
  await seedMirror(sharer, [u("c3-blocker")]);
  await assertSucceeds(share(sharer, "c3", [u("c3-friend")]));
});

test("create: a client cannot write blockHeldUserIds", async () => {
  const sharer = u("c4-sharer");
  await assertFails(share(sharer, "c4", [u("c4-friend")], { blockHeldUserIds: [] }));
});

test("create: a client cannot write blockHeld", async () => {
  const sharer = u("c5-sharer");
  await assertFails(share(sharer, "c5", [u("c5-friend")], { blockHeld: {} }));
});

// ---- update

async function seedRow(tag: string, sharer: string, recipients: string[], held: string[]): Promise<string> {
  const id = `row-${tag}-${RUN}`;
  await seed(`shared_content/${id}`, {
    contentType: "menu",
    sharedByUserId: sharer,
    sharedAt: new Date(),
    sharedToUserIds: [sharer, ...recipients],
    blockHeldUserIds: held,
    blockHeld: Object.fromEntries(held.map((h) => [h, { member: null }])),
    title: "Meny",
  });
  return id;
}

test("update: the sharer may edit the title of a row with a held person", async () => {
  const sharer = u("u1-sharer");
  const id = await seedRow("u1", sharer, [u("u1-friend")], [u("u1-held")]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertSucceeds(db.doc(`shared_content/${id}`).update({ title: "Ny" }));
});

test("update: the sharer cannot put a held person back in the recipient list", async () => {
  const sharer = u("u2-sharer");
  const held = u("u2-held");
  const id = await seedRow("u2", sharer, [u("u2-friend")], [held]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayUnion(held) }));
});

test("update: the sharer may add someone who is neither held nor blocking them", async () => {
  const sharer = u("u3-sharer");
  const id = await seedRow("u3", sharer, [u("u3-friend")], [u("u3-held")]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertSucceeds(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayUnion(u("u3-new")) }));
});

test("update: the sharer cannot release a held person by editing blockHeldUserIds", async () => {
  const sharer = u("u4-sharer");
  const held = u("u4-held");
  const id = await seedRow("u4", sharer, [u("u4-friend")], [held]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ blockHeldUserIds: arrayRemove(held) }));
});

test("update: the sharer cannot add someone who has blocked them", async () => {
  const sharer = u("u5-sharer");
  const blocker = u("u5-blocker");
  await seedMirror(sharer, [blocker]);
  const id = await seedRow("u5", sharer, [u("u5-friend")], []);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayUnion(blocker) }));
});

test("update: the sharer cannot rewrite what an unblock would restore", async () => {
  const sharer = u("u7-sharer");
  const held = u("u7-held");
  const id = await seedRow("u7", sharer, [u("u7-friend")], [held]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertFails(
    db.doc(`shared_content/${id}`).update({ [`blockHeld.${held}.recipePermission`]: "admin" }),
  );
});

test("update: a member leaves even when someone in the list has blocked them", async () => {
  const sharer = u("u6-sharer");
  const member = u("u6-member");
  await seedMirror(member, [sharer]);
  const id = await seedRow("u6", sharer, [member], []);
  await seed(`shared_content/${id}/members/${member}`, { userId: member, addedBy: sharer, addedAt: new Date() });
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertSucceeds(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(member) }));
});

// ---- BUT-1815: the sharer takes a revoked person off their own row

async function seedRecipeRow(tag: string, sharer: string, recipients: string[]): Promise<string> {
  const id = `row-${tag}-${RUN}`;
  await seed(`shared_content/${id}`, {
    contentType: "recipe",
    sharedByUserId: sharer,
    sharedAt: new Date(),
    sharedToUserIds: [sharer, ...recipients],
    recipeId: `recipe-${tag}`,
    originalRecipeId: `recipe-${tag}`,
  });
  for (const r of recipients) {
    await seed(`shared_content/${id}/members/${r}`, { userId: r, addedBy: sharer, addedAt: new Date() });
  }
  return id;
}

/** The batch `FirebaseSharedRecipeRepository.removeRecipientsFromOwnShares` sends. */
async function trim(actor: string, id: string, removed: string[]): Promise<void> {
  const db = env.authenticatedContext(actor, CLAIMS).firestore();
  const batch = db.batch();
  batch.update(db.doc(`shared_content/${id}`), { sharedToUserIds: arrayRemove(...removed) });
  for (const r of removed) batch.delete(db.doc(`shared_content/${id}/members/${r}`));
  await batch.commit();
}

test("trim: the sharer takes a revoked person off the row and drops their member row", async () => {
  const sharer = u("t1-sharer");
  const gone = u("t1-gone");
  const kept = u("t1-kept");
  const id = await seedRecipeRow("t1", sharer, [gone, kept]);
  await assertSucceeds(trim(sharer, id, [gone]));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const row = (await db.doc(`shared_content/${id}`).get()).data() as { sharedToUserIds: string[] };
    if (row.sharedToUserIds.includes(gone) || !row.sharedToUserIds.includes(kept)) {
      throw new Error(`unexpected recipients: ${row.sharedToUserIds.join(",")}`);
    }
    if ((await db.doc(`shared_content/${id}/members/${gone}`).get()).exists) throw new Error("member row survived");
    if (!(await db.doc(`shared_content/${id}/members/${kept}`).get()).exists) throw new Error("kept member lost");
  });
});

test("trim: a stranger cannot trim someone else's row", async () => {
  const sharer = u("t2-sharer");
  const gone = u("t2-gone");
  const id = await seedRecipeRow("t2", sharer, [gone]);
  await assertFails(trim(u("t2-stranger"), id, [gone]));
});

test("trim: a recipient cannot delete another recipient's member row", async () => {
  const sharer = u("t3-sharer");
  const gone = u("t3-gone");
  const other = u("t3-other");
  const id = await seedRecipeRow("t3", sharer, [gone, other]);
  const db = env.authenticatedContext(other, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}/members/${gone}`).delete());
});

test("trim: the sharer may take twenty-five people off one row in one batch", async () => {
  const sharer = u("t4-sharer");
  const gone = Array.from({ length: 25 }, (_, i) => u(`t4-gone-${i}`));
  const id = await seedRecipeRow("t4", sharer, gone);
  await assertSucceeds(trim(sharer, id, gone));
});

// ---- BUT-2442: a recipient changes the recipient list only by leaving it

test("recipients: a member cannot take another recipient off the row", async () => {
  const sharer = u("r1-sharer");
  const member = u("r1-member");
  const other = u("r1-other");
  const id = await seedRecipeRow("r1", sharer, [member, other]);
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(other) }));
});

test("recipients: the same member may take themselves off the row", async () => {
  const sharer = u("r2-sharer");
  const member = u("r2-member");
  const other = u("r2-other");
  const id = await seedRecipeRow("r2", sharer, [member, other]);
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertSucceeds(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(member) }));
});

test("recipients: a member cannot add someone to the row", async () => {
  const sharer = u("r3-sharer");
  const member = u("r3-member");
  const id = await seedRecipeRow("r3", sharer, [member]);
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayUnion(u("r3-stranger")) }));
});

test("recipients: a member may still edit the row without touching the recipient list", async () => {
  const sharer = u("r4-sharer");
  const member = u("r4-member");
  const id = await seedRecipeRow("r4", sharer, [member]);
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertSucceeds(db.doc(`shared_content/${id}`).update({ title: "Ny" }));
});

test("recipients: someone neither on the list nor a member cannot write the list", async () => {
  const sharer = u("r8-sharer");
  const stranger = u("r8-stranger");
  const id = await seedRecipeRow("r8", sharer, [u("r8-member")]);
  const db = env.authenticatedContext(stranger, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(stranger) }));
});

test("recipients: a member cannot add a duplicate entry to the list", async () => {
  const sharer = u("r9-sharer");
  const member = u("r9-member");
  const other = u("r9-other");
  const id = await seedRecipeRow("r9", sharer, [member, other]);
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: [sharer, member, other, other] }));
});

test("recipients: a member cannot swap their own place for someone else", async () => {
  const sharer = u("r10-sharer");
  const member = u("r10-member");
  const other = u("r10-other");
  const id = await seedRecipeRow("r10", sharer, [member, other]);
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: [sharer, other, u("r10-stranger")] }));
});

/** The two writes `BaseSharedContentRepository.removeMember` makes for a self-leave, in its order. */
async function leave(actor: string, id: string): Promise<void> {
  const db = env.authenticatedContext(actor, CLAIMS).firestore();
  await db.doc(`shared_content/${id}/members/${actor}`).delete();
  await db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(actor) });
}

test("recipients: a member leaves in removeMember's order (member row first, then the list)", async () => {
  const sharer = u("r5-sharer");
  const member = u("r5-member");
  const other = u("r5-other");
  const id = await seedRecipeRow("r5", sharer, [member, other]);
  await assertSucceeds(leave(member, id));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const row = (await ctx.firestore().doc(`shared_content/${id}`).get()).data() as { sharedToUserIds: string[] };
    if (row.sharedToUserIds.includes(member) || !row.sharedToUserIds.includes(other)) {
      throw new Error(`unexpected recipients: ${row.sharedToUserIds.join(",")}`);
    }
  });
});

test("recipients: a recipient without a member row cannot take another recipient off", async () => {
  const sharer = u("r6-sharer");
  const member = u("r6-member");
  const other = u("r6-other");
  const id = await seedRecipeRow("r6", sharer, [member, other]);
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`shared_content/${id}/members/${member}`).delete();
  });
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(other) }));
});

test("recipients: a recipient without a member row cannot change anything beside leaving", async () => {
  const sharer = u("r7-sharer");
  const member = u("r7-member");
  const id = await seedRecipeRow("r7", sharer, [member]);
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`shared_content/${id}/members/${member}`).delete();
  });
  const db = env.authenticatedContext(member, CLAIMS).firestore();
  await assertFails(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayRemove(member), title: "Ny" }));
});

// ---- members

test("members: the sharer may add a member row for someone not held", async () => {
  const sharer = u("m1-sharer");
  const friend = u("m1-friend");
  const id = await seedRow("m1", sharer, [friend], [u("m1-held")]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertSucceeds(
    db.doc(`shared_content/${id}/members/${friend}`).set({ userId: friend, addedBy: sharer, addedAt: new Date() }),
  );
});

test("members: the sharer cannot add a member row for someone who blocked them", async () => {
  const sharer = u("m3-sharer");
  const blocker = u("m3-blocker");
  await seedMirror(sharer, [blocker]);
  const id = await seedRow("m3", sharer, [], []);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertFails(
    db.doc(`shared_content/${id}/members/${blocker}`).set({ userId: blocker, addedBy: sharer, addedAt: new Date() }),
  );
});

test("members: the same sharer and mirror may add a member row for a friend", async () => {
  const sharer = u("m4-sharer");
  const friend = u("m4-friend");
  await seedMirror(sharer, [u("m4-blocker")]);
  const id = await seedRow("m4", sharer, [], []);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  // The order `BaseSharedContentRepository.addMember` writes in.
  await assertSucceeds(
    db.doc(`shared_content/${id}/members/${friend}`).set({ userId: friend, addedBy: sharer, addedAt: new Date() }),
  );
  await assertSucceeds(db.doc(`shared_content/${id}`).update({ sharedToUserIds: arrayUnion(friend) }));
});

test("members: the sharer cannot add a member row for a held person", async () => {
  const sharer = u("m2-sharer");
  const held = u("m2-held");
  const id = await seedRow("m2", sharer, [u("m2-friend")], [held]);
  const db = env.authenticatedContext(sharer, CLAIMS).firestore();
  await assertFails(
    db.doc(`shared_content/${id}/members/${held}`).set({ userId: held, addedBy: sharer, addedAt: new Date() }),
  );
});

// ---- a copy sent by `shareRecipeCopies` (BUT-2660)

async function seedCopy(tag: string, sender: string, recipient: string): Promise<string> {
  const id = `rc_${tag}-${RUN}`;
  await seed(`shared_content/${id}`, {
    contentType: "recipe",
    copySenderId: sender,
    sharedAt: new Date(),
    sharedToUserIds: [recipient],
    recipeTitle: "Lasagne",
    recipeCopy: { title: "Lasagne" },
  });
  await seed(`shared_content/${id}/members/${recipient}`, {
    userId: recipient, addedBy: sender, addedAt: new Date(),
  });
  return id;
}
const as = (uid: string) => env.authenticatedContext(uid, CLAIMS).firestore();

test("copy: the recipient opens it, lists it and finds their member row", async () => {
  const [sender, friend] = [u("k1-sender"), u("k1-friend")];
  const id = await seedCopy("k1", sender, friend);
  await assertSucceeds(as(friend).doc(`shared_content/${id}`).get());
  await assertSucceeds(as(friend).collection("shared_content")
    .where("contentType", "==", "recipe").where("sharedToUserIds", "array-contains", friend).get());
  await assertSucceeds(as(friend).collectionGroup("members").where("userId", "==", friend).get());
});

test("copy: the sender can neither open it, list it nor see its member row", async () => {
  const [sender, friend] = [u("k2-sender"), u("k2-friend")];
  const id = await seedCopy("k2", sender, friend);
  await assertFails(as(sender).doc(`shared_content/${id}`).get());
  await assertFails(as(sender).collection("shared_content").where("copySenderId", "==", sender).get());
  await assertFails(as(sender).doc(`shared_content/${id}/members/${friend}`).get());
  await assertFails(as(sender).collectionGroup("members").where("addedBy", "==", sender).get());
});

test("copy: the recipient changes nothing on it but their own place", async () => {
  const [sender, friend] = [u("k3-sender"), u("k3-friend")];
  const id = await seedCopy("k3", sender, friend);
  const ref = as(friend).doc(`shared_content/${id}`);
  await assertFails(ref.update({ recipeTitle: "Elak" }));
  await assertFails(ref.update({ "recipeCopy.title": "Elak" }));
  await assertFails(ref.update({ copySenderId: friend }));
  await assertFails(ref.update({ sharedByUserId: friend }));
  await assertFails(ref.update({ sharedToUserIds: arrayUnion(u("k3-other")) }));
  await assertFails(ref.delete());
  await assertSucceeds(ref.update({ sharedToUserIds: arrayRemove(friend) }));
});

test("copy: the recipient marks it viewed, saved and dismissed", async () => {
  const [sender, friend] = [u("k4-sender"), u("k4-friend")];
  const id = await seedCopy("k4", sender, friend);
  const row = as(friend).doc(`shared_content/${id}`);
  const mark = { userId: friend, timestamp: serverTimestamp() };
  await assertSucceeds(row.collection("views").doc(friend).set(mark));
  await assertSucceeds(row.collection("engagements").doc(friend).set({ ...mark, action: "import" }));
  await assertSucceeds(row.collection("dismissals").doc(friend).set(mark));
});

test("copy: a client cannot make one, or turn a share of its own into one", async () => {
  const sharer = u("k5-sharer");
  await assertFails(share(sharer, "k5a", [u("k5-friend")], { copySenderId: u("k5-victim") }));
  await assertFails(share(sharer, "k5b", [u("k5-friend")], { recipeCopy: { title: "x" } }));
  const id = await seedRow("k5", sharer, [u("k5-friend")], []);
  await assertFails(as(sharer).doc(`shared_content/${id}`).update({ copySenderId: u("k5-victim") }));
});

// The sender can work out the id of every copy they sent, so nothing they do
// there may answer differently when the copy exists and when it does not.
test("copy: the sender cannot create at a copy's id, whether or not it is there", async () => {
  const [sender, friend, skipped] = [u("k6-sender"), u("k6-friend"), u("k6-skipped")];
  const there = await seedCopy("k6", sender, friend);
  const absent = `rc_k6-absent-${RUN}`;
  await assertFails(share(sender, "k6", [friend], {}, there));
  await assertFails(share(sender, "k6", [skipped], {}, absent));
  await assertFails(share(sender, "k6", [], {}, absent));
  // The same write at another id is let in, so the id is what is refused.
  await assertSucceeds(share(sender, "k6", [skipped], {}, `rcx_k6-${RUN}`));
});

test("copy: no other client call tells the sender whether it is there", async () => {
  const [sender, friend] = [u("k7-sender"), u("k7-friend")];
  const there = await seedCopy("k7", sender, friend);
  const other = await seedCopy("k7b", u("k7-other"), u("k7-skipped"));
  const shares = as(sender).collection("shared_content");
  for (const person of [friend, u("k7-skipped")]) {
    await assertFails(shares.where("copySenderId", "==", sender)
      .where("sharedToUserIds", "array-contains", person).get());
  }
  for (const id of [there, other, `rc_k7-absent-${RUN}`]) {
    await assertFails(shares.where(documentId(), "==", id).get());
  }
  for (const id of [there, `rc_k7-absent-${RUN}`]) {
    const row = as(sender).doc(`shared_content/${id}`);
    await assertFails(row.get());
    await assertFails(row.update({ sharedToUserIds: [] }));
    await assertFails(row.set({ sharedToUserIds: [] }, { merge: true }));
    await assertFails(row.delete());
    const member = { userId: sender, addedBy: sender, addedAt: new Date(), joinedAt: new Date() };
    for (const part of ["members", "collaborators"]) {
      await assertFails(row.collection(part).doc(sender).set(member));
      await assertFails(row.collection(part).doc(friend).get());
      await assertFails(row.collection(part).get());
    }
    for (const part of ["views", "engagements", "dismissals"]) {
      await assertFails(row.collection(part).doc(friend).get());
      await assertFails(row.collection(part).get());
    }
  }
});

async function run(): Promise<void> {
  console.log("shared_content block rules tests\n");
  console.log("========================================\n");
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  // Suites share one long-lived emulator; leftovers from an earlier run
  // turn a create-only write into a denied update.
  await env.clearFirestore();
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(err);
    }
  }
  await env.cleanup();
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : ""),
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
