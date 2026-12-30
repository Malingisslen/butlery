/**
 * BUT-1633, rewritten for BUT-1838 — emulator-backed integration test for the
 * minor-membership BACKSTOP.
 *
 * The trigger changed shape completely, so the fixtures had to. It now fires on
 * `onDocumentWritten("chat_groups/{groupId}")` rather than on the CREATE of
 * `conversations/{id}`, judges each member against `memberAddedBy[uid]` — whoever
 * actually seated THEM — rather than against one creator, and evicts through
 * `stageMemberRemoval`, which writes the group and the conversation from one
 * value.
 *
 * What it still exists to prove is unchanged: the destructive-I/O branches the
 * unit suites cannot reach. The reads hit real emulator documents
 * (`users/{uid}.isMinor`, `users/{minor}/friends/{adder}`), so this covers the
 * batched `getAll` wiring end to end, not just the pure filter.
 *
 * **Cases deliberately NOT carried over**, each because the behaviour it pinned
 * no longer exists in this file:
 *  - *"padded 1:1: a junk entry does not let a non-friend DM a minor slip the
 *    gate"*. That case existed because `firestore.rules` applied
 *    `passesMinorDmGate` at RAW `participantIds.size() == 2`, so the trigger had
 *    to size itself on the raw list or a padded conversation fell between two
 *    layers. Rules do read `chat_groups.memberIds` — the group's read gates on
 *    it — but never for a SIZE decision, and membership is server-written, so
 *    there is no second layer to stay in step with and the trigger now judges
 *    the sanitised list. The equivalent protection moved to
 *    the gate, BEFORE the write (`minor-membership-gate.test.ts`).
 *  - *"delete branch: collapsing below 2 members deletes the conversation"*.
 *    This trigger no longer owns a conversation's lifecycle: it cuts membership
 *    and nothing else. The collapse-and-delete decision moved to
 *    `removeChatGroupMember` and is pinned there (`chat-group-callables.test.ts`).
 *
 * Skip gate (local machines without the emulator / Java): if 8080 doesn't
 * answer, print SKIP and exit 0 — unless CI is set, where a missing emulator
 * is a hard failure (the CI lane starts it explicitly).
 *
 * Run: npx ts-node src/__tests__/enforce-group-minor-membership.integration.test.ts
 * Local prerequisite: bash .claude/hooks/ensure-firestore-emulator.sh
 */

import { requireEmulatorsOrSkip } from "./integration-gate";

const PROJECT_ID = "demo-test";
const FIRESTORE_HOST = "127.0.0.1:8080";

// MUST be set before firebase-admin / firebase-functions are imported.
process.env.FIRESTORE_EMULATOR_HOST = FIRESTORE_HOST;
process.env.GCLOUD_PROJECT = PROJECT_ID;
process.env.FIREBASE_CONFIG = JSON.stringify({ projectId: PROJECT_ID });

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";

const RUN = Date.now().toString(36);

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}
function assert(cond: boolean, msg: string): void {
  if (!cond) throw new Error(msg);
}

async function run(): Promise<void> {
  console.log("BUT-1838: enforceGroupMinorMembership INTEGRATION tests (firestore emulator)");
  console.log("==========================================================================\n");

  await requireEmulatorsOrSkip(
    [{ name: "Firestore", hostPort: FIRESTORE_HOST }],
    "bash .claude/hooks/ensure-firestore-emulator.sh",
  );

  if (!getApps().length) {
    initializeApp({ projectId: PROJECT_ID });
  }
  const db = getFirestore();
  // Import AFTER initializeApp so the module's getFirestore() binds to the
  // emulator-configured default app.
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const {
    enforceGroupMinorMembership,
    MAX_GROUP_PARTICIPANTS,
  } = require("../messaging/enforce-group-minor-membership");

  const userRef = (uid: string) => db.collection("users").doc(uid);
  const groupRef = (id: string) => db.collection("chat_groups").doc(id);
  const convRef = (id: string) => db.collection("conversations").doc(id);
  const rosterRowCount = async (convId: string): Promise<number> =>
    (await convRef(convId).collection("participants").listDocuments()).length;

  const seededGroups: string[] = [];
  const seededPlans: string[] = [];
  const seededUsers = new Set<string>();

  async function seedUser(uid: string, isMinor: boolean): Promise<void> {
    seededUsers.add(uid);
    await userRef(uid).set({ isMinor });
  }

  /** The directional friend edge the gate checks: users/{minor}/friends/{adder}. */
  async function seedFriend(minorUid: string, adderUid: string): Promise<void> {
    seededUsers.add(minorUid);
    await userRef(minorUid).collection("friends").doc(adderUid).set({
      createdAt: Timestamp.now(),
    });
  }

  /**
   * Seeds the documents a real group is made of — written the way
   * `stageGroupCreation` writes them, from one timestamp.
   */
  async function seedGroup(
    groupId: string,
    members: string[],
    addedBy: Record<string, string>,
    overrides: Record<string, unknown> = {},
  ): Promise<string> {
    seededGroups.push(groupId);
    const convId = groupId;
    const now = Timestamp.now();
    const perUid = <T>(value: T): Record<string, T> =>
      Object.fromEntries(members.map((uid) => [uid, value]));

    await groupRef(groupId).set({
      name: "Familjen",
      memberIds: members,
      adminIds: [members[0]],
      memberDisplayNames: Object.fromEntries(members.map((u) => [u, u.slice(0, 8)])),
      memberAvatarUrls: perUid<string | null>(null),
      memberAddedBy: addedBy,
      conversationId: convId,
      createdBy: members[0],
      createdAt: now,
      updatedAt: now,
      ...overrides,
    });
    await convRef(convId).set({
      participantIds: members,
      participantDisplayNames: Object.fromEntries(
        members.map((u) => [u, u.slice(0, 8)]),
      ),
      participantAvatarUrls: perUid("http://x/a.png"),
      lastReadTimestamps: perUid(now),
      perUserSettings: {},
      memberSince: perUid(now),
      groupId,
      isGroup: true,
      title: "Familjen",
      createdAt: now,
      updatedAt: now,
    });
    return convId;
  }

  /**
   * Fires the REAL trigger with the event shape onDocumentWritten delivers:
   * `{ params: { groupId }, data: { before, after } }`. `afterSnapshot` runs
   * between reading the snapshot and running the handler — the only way to stage
   * a document that vanishes mid-flight.
   *
   * `before` is a missing document, so the event is the group's CREATE, which
   * is how `seedGroup` wrote it. A `before` equal to `after` is a write that
   * changed no membership, and the trigger returns on that before reading
   * (BUT-2490); `fireUnchanged` sends that shape.
   */
  async function fire(
    groupId: string,
    afterSnapshot?: () => Promise<void>,
  ): Promise<void> {
    const before = await groupRef(`never-written-${RUN}`).get();
    const snap = await groupRef(groupId).get();
    if (afterSnapshot) await afterSnapshot();
    await enforceGroupMinorMembership.run({
      params: { groupId },
      data: { before, after: snap },
    });
  }

  async function fireUnchanged(groupId: string): Promise<void> {
    const snap = await groupRef(groupId).get();
    await enforceGroupMinorMembership.run({
      params: { groupId },
      data: { before: snap, after: snap },
    });
  }

  const creator = `creator-${RUN}`;
  const adult = `adult-${RUN}`;

  // 1. The update branch: a minor seated by someone who is not their friend is
  //    stripped from every copy of the membership.
  test("strips a non-friend-added minor from the group and the conversation", async () => {
    const gid = `grp-update-${RUN}`;
    const minor = `minor-strip-${RUN}`;
    await seedUser(creator, false);
    await seedUser(adult, false);
    await seedUser(minor, true);
    // No friend doc for (minor, creator) → the adder is not their friend.
    const conv = await seedGroup(gid, [creator, adult, minor], {
      [creator]: creator,
      [adult]: creator,
      [minor]: creator,
    });

    await fire(gid);

    const group = (await groupRef(gid).get()).data()!;
    const memberIds = group.memberIds as string[];
    assert(
      !memberIds.includes(minor),
      `minor must be removed from memberIds, got ${JSON.stringify(memberIds)}`,
    );
    assert(
      memberIds.includes(creator) && memberIds.includes(adult),
      "creator and adult must remain",
    );
    for (const map of ["memberDisplayNames", "memberAvatarUrls", "memberAddedBy"]) {
      const m = (group[map] ?? {}) as Record<string, unknown>;
      assert(!(minor in m), `chat_groups.${map}.<minor> must be deleted`);
    }

    const convo = (await convRef(conv).get()).data()!;
    const ids = convo.participantIds as string[];
    assert(!ids.includes(minor), "minor must lose conversation membership too");
    for (const map of [
      "participantDisplayNames",
      "participantAvatarUrls",
      "lastReadTimestamps",
      "perUserSettings",
      "memberSince",
    ]) {
      const m = (convo[map] ?? {}) as Record<string, unknown>;
      assert(!(minor in m), `conversations.${map}.<minor> must be deleted`);
    }
    // The history cut-off is the one that must not linger: a stale `memberSince`
    // would silently pin an old cut-off if the person were ever re-added.
    const names = convo.participantDisplayNames as Record<string, unknown>;
    assert(adult in names, "the adult's entries must survive the dot-path deletes");

    assert(
      (await rosterRowCount(conv)) === 0,
      "the eviction must write no row under conversations/<id>/participants",
    );
  });

  // 2. THE CASE THE OLD TRIGGER COULD NOT EXPRESS, and the reason BUT-1838
  //    exists. Two minors in one group seated by two different people: the one
  //    whose own adder is their friend stays, the one added later by a stranger
  //    goes. A trigger keyed on a single creator had to give both the same
  //    answer, which is why anyone added after creation was checked by nobody.
  test("judges each minor against whoever actually seated them", async () => {
    const gid = `grp-per-member-${RUN}`;
    const otherAdmin = `admin2-${RUN}`;
    const minorOk = `minor-ok-${RUN}`;
    const minorLater = `minor-later-${RUN}`;
    await seedUser(creator, false);
    await seedUser(otherAdmin, false);
    await seedUser(minorOk, true);
    await seedUser(minorLater, true);
    // minorOk is a friend of the creator, who added them.
    await seedFriend(minorOk, creator);
    // minorLater is a friend of the CREATOR too — but otherAdmin added them,
    // and it is the adder the gate has to ask about. Without the per-member
    // lookup this fixture would keep them.
    await seedFriend(minorLater, creator);

    await seedGroup(gid, [creator, otherAdmin, minorOk, minorLater], {
      [creator]: creator,
      [otherAdmin]: creator,
      [minorOk]: creator,
      [minorLater]: otherAdmin,
    });

    await fire(gid);

    const memberIds = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(
      memberIds.includes(minorOk),
      `a minor added by their own friend must stay, got ${JSON.stringify(memberIds)}`,
    );
    assert(
      !memberIds.includes(minorLater),
      `a minor added by a non-friend must go, got ${JSON.stringify(memberIds)}`,
    );
  });

  // 3. Keep path: a real friend doc means no removal at all, and no write.
  test("a minor whose adder is their friend is not removed", async () => {
    const gid = `grp-keep-${RUN}`;
    const friendMinor = `minor-friend-${RUN}`;
    await seedUser(creator, false);
    await seedUser(adult, false);
    await seedUser(friendMinor, true);
    await seedFriend(friendMinor, creator);
    await seedGroup(gid, [creator, adult, friendMinor], {
      [creator]: creator,
      [adult]: creator,
      [friendMinor]: creator,
    });

    await fire(gid);

    const memberIds = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(memberIds.includes(friendMinor), "a friend-added minor must be kept");
    assert(memberIds.length === 3, `no one should be removed, got ${JSON.stringify(memberIds)}`);
  });

  // 4. CONVERGENCE. The eviction write re-fires this same trigger, so the second
  //    pass must find nothing to do. Without that property a `retry:true`
  //    trigger that always writes is an infinite, billed loop.
  test("re-firing on the post-eviction state removes nothing", async () => {
    const gid = `grp-converge-${RUN}`;
    const minor = `minor-converge-${RUN}`;
    await seedUser(creator, false);
    await seedUser(adult, false);
    await seedUser(minor, true);
    await seedGroup(gid, [creator, adult, minor], {
      [creator]: creator,
      [adult]: creator,
      [minor]: creator,
    });

    await fire(gid);
    const first = await groupRef(gid).get();
    const afterFirst = first.data()!;
    await fire(gid);
    const second = await groupRef(gid).get();
    const afterSecond = second.data()!;
    assert(
      second.updateTime?.isEqual(first.updateTime!) === true,
      "the whole group stays at the same revision after eviction",
    );

    assert(
      !(afterFirst.memberIds as string[]).includes(minor),
      "the first pass must remove the minor",
    );
    assert(
      JSON.stringify(afterSecond.memberIds) === JSON.stringify(afterFirst.memberIds),
      "the second pass must change nothing",
    );
    assert(
      (afterSecond.updatedAt as Timestamp).isEqual(
        afterFirst.updatedAt as Timestamp,
      ),
      "the second pass must not even stamp updatedAt — it wrote nothing",
    );
  });

  // 5. An implausible membership refuses the read fan-out rather than paying an
  //    unbounded, retry-replayed read bill. Only reachable if something wrote
  //    the document without asking the callables — which is the case this
  //    trigger exists for, so the refusal is deliberately LOUD and inert rather
  //    than a partial check.
  test("an implausibly large group refuses the fan-out and writes nothing", async () => {
    const gid = `grp-huge-${RUN}`;
    const minor = `minor-huge-${RUN}`;
    await seedUser(minor, true);
    const filler = Array.from(
      { length: MAX_GROUP_PARTICIPANTS },
      (_, i) => `filler-${i}-${RUN}`,
    );
    // Written directly rather than through `seedGroup`: no user documents
    // for the filler uids, because the guard must
    // return BEFORE any read. A fixture that needed them seeded would be
    // measuring the reads instead of the refusal — and would litter the shared
    // demo-test namespace with 100 unswept users.
    seededGroups.push(gid);
    await groupRef(gid).set({
      name: "Seeded",
      memberIds: [...filler, minor],
      adminIds: [filler[0]],
      memberAddedBy: { [minor]: filler[0] },
      conversationId: gid,
      createdBy: filler[0],
    });

    await fire(gid);

    const memberIds = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(
      memberIds.length === MAX_GROUP_PARTICIPANTS + 1 && memberIds.includes(minor),
      `the fan-out must be refused, not partially applied, got ${memberIds.length} members`,
    );
  });

  // 6. The group is deleted between the event and the write. `tx.get` finds
  //    nothing, so the eviction is a no-op rather than a resurrection — a
  //    `tx.update` on a missing document would otherwise recreate nothing but
  //    throw, and under retry:true that throw repeats forever.
  test("a group deleted mid-flight is a no-op, not a resurrection", async () => {
    const gid = `grp-gone-${RUN}`;
    const minor = `minor-gone-${RUN}`;
    await seedUser(creator, false);
    await seedUser(adult, false);
    await seedUser(minor, true);
    await seedGroup(gid, [creator, adult, minor], {
      [creator]: creator,
      [adult]: creator,
      [minor]: creator,
    });

    await fire(gid, async () => {
      await groupRef(gid).delete();
    });

    assert(
      !(await groupRef(gid).get()).exists,
      "the deleted group must not be recreated by the eviction write",
    );
  });

  // 7. The conversation is deleted mid-flight, so the transaction's update
  //    against it throws NOT_FOUND (grpc 5). That is DETERMINISTIC: rethrowing
  //    it would hand a retry:true trigger an error to loop on forever, re-billing
  //    the read fan-out each time. The handler must swallow exactly that code.
  test("a conversation deleted mid-flight does not become a retry loop", async () => {
    const gid = `grp-race-${RUN}`;
    const minor = `minor-race-${RUN}`;
    await seedUser(creator, false);
    await seedUser(adult, false);
    await seedUser(minor, true);
    const conv = await seedGroup(gid, [creator, adult, minor], {
      [creator]: creator,
      [adult]: creator,
      [minor]: creator,
    });

    let threw = "";
    try {
      await fire(gid, async () => {
        await convRef(conv).delete();
      });
    } catch (e) {
      threw = (e as Error).message;
    }
    assert(threw === "", `the handler must not rethrow NOT_FOUND, got ${threw}`);
  });

  // 8. A group with members and no usable conversation id: nothing to cut access
  //    to and no path to build. It must refuse loudly rather than splice a junk
  //    id into a document path.
  test("a group with no usable conversationId writes nothing", async () => {
    const gid = `grp-noconv-${RUN}`;
    const minor = `minor-noconv-${RUN}`;
    await seedUser(creator, false);
    await seedUser(adult, false);
    await seedUser(minor, true);
    await seedGroup(
      gid,
      [creator, adult, minor],
      { [creator]: creator, [adult]: creator, [minor]: creator },
      { conversationId: "a/b" },
    );

    await fire(gid);

    const memberIds = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(
      memberIds.includes(minor),
      "with no conversation to cut, the group is left untouched rather than half-written",
    );
  });

  // 9. The group document itself is gone by the time the trigger runs — the
  //    delete half of onDocumentWritten. Nothing left to protect.
  test("a deleted group snapshot is ignored", async () => {
    const gid = `grp-deleted-${RUN}`;
    const snap = await groupRef(gid).get(); // never written
    await enforceGroupMinorMembership.run({
      params: { groupId: gid },
      data: { before: snap, after: snap },
    });
    assert(!(await groupRef(gid).get()).exists, "nothing is created for a missing group");
  });

  // 10. BUT-2005: the menu access cut, pinned at THIS CALL SITE rather than on
  //     the shared function. `cutGroupMenuPlanAccess` has its own unit cases in
  //     `chat-group-callables.test.ts`, and passing `[]` instead of `toRemove`
  //     at the call site reddens this case and none of those.
  //     A minor evicted for their own protection keeping write access to the
  //     group's menu is what this guards.
  test("an evicted minor loses their group weekly menu plan access", async () => {
    const gid = `grp-menu-cut-${RUN}`;
    const minor = `minor-menu-${RUN}`;
    await seedUser(creator, false);
    await seedUser(minor, true);
    // No friend doc for (minor, creator) → the adder is not their friend.
    await seedGroup(gid, [creator, minor], {
      [creator]: creator,
      [minor]: creator,
    });

    // `group_weekly_menu_plans.groupId` stores the CONVERSATION id, and
    // `seedGroup` mints the conversation under the group's own id.
    const planId = `${gid}_2026-W37`;
    seededPlans.push(planId);
    await db.collection("group_weekly_menu_plans").doc(planId).set({
      groupId: gid,
      participants: [
        { userId: creator, permission: "admin" },
        { userId: minor, permission: "edit" },
      ],
      participantUserIds: [creator, minor],
      memberPermissions: { [creator]: "admin", [minor]: "edit" },
    });

    await fire(gid);

    const plan = (
      await db.collection("group_weekly_menu_plans").doc(planId).get()
    ).data()!;
    const ids = (plan.participants as { userId: string }[]).map((r) => r.userId);
    assert(!ids.includes(minor), "the minor is off the plan roster");
    assert(ids.includes(creator), "the remaining member is untouched");
    // The two fields `firestore.rules` actually reads. The roster above is what
    // the Dart model recomputes them from, so a cut that missed these would be
    // handed straight back on the next client save.
    assert(
      !(plan.participantUserIds as string[]).includes(minor),
      "…and off participantUserIds",
    );
    assert(
      !(minor in (plan.memberPermissions as Record<string, unknown>)),
      "…and out of memberPermissions",
    );
  });

  async function seedMenuPlan(gid: string, uids: string[]): Promise<string> {
    const planId = `${gid}_2026-W37`;
    seededPlans.push(planId);
    await db.collection("group_weekly_menu_plans").doc(planId).set({
      groupId: gid,
      participants: uids.map((userId, i) => ({
        userId,
        permission: i === 0 ? "admin" : "edit",
      })),
      participantUserIds: uids,
      memberPermissions: Object.fromEntries(
        uids.map((u, i) => [u, i === 0 ? "admin" : "edit"]),
      ),
    });
    return planId;
  }

  async function onMenuPlan(planId: string, uid: string): Promise<boolean> {
    const plan = (
      await db.collection("group_weekly_menu_plans").doc(planId).get()
    ).data()!;
    return uid in (plan.memberPermissions as Record<string, unknown>);
  }

  async function seedMenuCutCase(name: string) {
    const gid = `grp-${name}-${RUN}`;
    const minor = `minor-${name}-${RUN}`;
    await seedUser(creator, false);
    await seedUser(minor, true);
    const conv = await seedGroup(gid, [creator, minor], {
      [creator]: creator,
      [minor]: creator,
    });
    return { gid, minor, conv, planId: await seedMenuPlan(gid, [creator, minor]) };
  }

  // The trigger is `retry: true`: an instance that dies between the eviction
  // and the menu cut is handed the same event again, on a group the minor has
  // already left.
  test("a redelivered event still cuts the menus after the eviction", async () => {
    const { gid, minor, planId } = await seedMenuCutCase("replay");
    await fire(gid, async () => {
      await groupRef(gid).update({
        memberIds: [creator],
        memberAddedBy: { [creator]: creator },
      });
    });
    assert(!(await onMenuPlan(planId, minor)), "the minor is off the menu plan");
    assert(await onMenuPlan(planId, creator), "the creator stays on it");
  });

  test("the menus are cut also when the conversation is gone", async () => {
    const { gid, minor, conv, planId } = await seedMenuCutCase("noconvo");
    await fire(gid, async () => {
      await convRef(conv).delete();
    });
    assert(!(await onMenuPlan(planId, minor)), "the minor is off the menu plan");
  });

  test("a seat an erasure has rewritten since the event keeps group and menus", async () => {
    const { gid, minor, planId } = await seedMenuCutCase("rewritten");
    await fire(gid, async () => {
      await groupRef(gid).update({ [`memberAddedBy.${minor}`]: "deleted" });
    });
    const memberIds = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(memberIds.includes(minor), "the child stays in the group");
    assert(await onMenuPlan(planId, minor), "the child keeps the menus");
  });

  // 11. BUT-2490: a write that leaves `memberIds` and `memberAddedBy` as they
  //     were is not judged again, through the real wrapper and real emulator
  //     snapshots. The minor below WOULD be evicted by the full check (case 1's
  //     fixture), so this pins the accepted deviation, not an accident.
  test("a write that changes no membership does not re-judge the group", async () => {
    const gid = `grp-unchanged-${RUN}`;
    const minor = `minor-unchanged-${RUN}`;
    await seedUser(creator, false);
    await seedUser(minor, true);
    await seedGroup(gid, [creator, minor], {
      [creator]: creator,
      [minor]: creator,
    });

    await fireUnchanged(gid);

    const memberIds = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(memberIds.includes(minor), "the unchanged-membership event evicts nobody");

    await fire(gid);

    const after = (await groupRef(gid).get()).data()!.memberIds as string[];
    assert(!after.includes(minor), "control: the same group as a create event is judged");
  });

  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(`        ${(err as Error).message}`);
    }
  }

  // Cleanup the shared demo-test namespace.
  await Promise.all(
    seededGroups.map(async (gid) => {
      await convRef(gid).delete().catch(() => undefined);
      await groupRef(gid).delete().catch(() => undefined);
    }),
  );
  for (const planId of seededPlans) {
    await db
      .collection("group_weekly_menu_plans")
      .doc(planId)
      .delete()
      .catch(() => undefined);
  }
  for (const uid of seededUsers) {
    const friends = await userRef(uid).collection("friends").get();
    await Promise.all(friends.docs.map((d) => d.ref.delete()));
    await userRef(uid).delete().catch(() => undefined);
  }

  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : ""),
  );
  process.exit(failed > 0 ? 1 : 0);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
