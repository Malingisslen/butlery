/**
 * BUT-2424: tests for the staging journeys. Plain Node + node:assert, run by
 * `npm run test:script-staging-journeys`. No network: Firestore and Auth are
 * in-memory fakes, and the backend functions are stand-ins that either do their
 * job or fail in one named way.
 */
const assert = require("assert");
const { spawnSync } = require("child_process");
const path = require("path");
const { FieldValue } = require("firebase-admin/firestore");
const journeys = require("../staging-journeys.js");

const results = [];
async function test(name, fn) {
  try { await fn(); results.push({ name, ok: true }); } catch (err) { results.push({ name, ok: false, err }); }
}

function makeEnv() {
  const docs = new Map();
  const users = new Map();
  let n = 0;
  const ref = (p) => ({
    get: async () => ({ exists: docs.has(p), data: () => docs.get(p) }),
    update: async (v) => { docs.set(p, { ...docs.get(p), ...v }); },
    set: async (v) => { docs.set(p, v); },
    delete: async () => { docs.delete(p); },
    collection: (c) => ({ doc: (id) => ref(`${p}/${c}/${id}`), _path: `${p}/${c}` }),
    _path: p,
  });
  const db = {
    collection: (c) => ({ doc: (id) => ref(`${c}/${id}`), _path: c }),
    recursiveDelete: async (r) => { for (const k of [...docs.keys()]) if (k.startsWith(r._path)) docs.delete(k); },
  };
  const auth = {
    createUser: async ({ email }) => { const uid = `uid${++n}`; users.set(uid, { uid, email, customClaims: {} }); return { uid }; },
    getUser: async (uid) => {
      if (!users.has(uid)) { const e = new Error("gone"); e.code = "auth/user-not-found"; throw e; }
      return users.get(uid);
    },
    deleteUser: async (uid) => { users.delete(uid); },
  };
  return { db, auth, docs, users };
}

const goodDeletion = (env) => ({
  requestsCollection: "account_deletion_requests",
  claim: "deletionScheduledFor",
  schedule: async ({ db, auth }, uid) => {
    const at = 123;
    await db.collection("account_deletion_requests").doc(uid).set({ at });
    (await auth.getUser(uid)).customClaims.deletionScheduledFor = at;
    return { scheduledFor: at };
  },
  cancel: async ({ db, auth }, uid) => {
    await db.collection("account_deletion_requests").doc(uid).delete();
    delete (await auth.getUser(uid)).customClaims.deletionScheduledFor;
    return { cancelled: true };
  },
});
const goodErasure = {
  erase: async ({ db, auth }, uid) => {
    await db.recursiveDelete(db.collection("users").doc(uid));
    await auth.deleteUser(uid);
    return { success: true, failedCollections: [], errors: [] };
  },
};
const run = (env, over = {}) =>
  journeys.runJourneys({ db: env.db, auth: env.auth, storage: {}, runId: "r1", injectFailure: false,
    deletion: goodDeletion(env), erasure: goodErasure, ...over });

// A tiny Auth world: sessions refresh until the account is revoked after they were issued.
function makeSessions({ revokeWorks = true } = {}) {
  let revokedAt = 0, clock = 0, n = 0;
  const issued = new Map();
  const fetchFn = async (url, init) => {
    if (url.includes("signInWithPassword")) {
      const id = ++n;
      issued.set(`r${id}`, ++clock);
      return { ok: true, json: async () => ({ idToken: `i${id}`, refreshToken: `r${id}` }) };
    }
    const rt = /refresh_token=([^&]+)/.exec(init.body)[1];
    const ok = issued.get(rt) > revokedAt;
    return { ok, status: ok ? 200 : 400, json: async () => (ok ? {} : { error: { message: "TOKEN_EXPIRED" } }) };
  };
  const revokeNow = () => { if (revokeWorks) revokedAt = ++clock; };
  return { fetchFn, revokeNow, isRevoked: (idToken) => issued.get(`r${idToken.slice(1)}`) <= revokedAt };
}
const sessionsFor = (env, w, over = {}) => ({
  pauseMs: 0, pollMs: 0, apiKey: "k", fetchFn: w.fetchFn,
  revoke: async (deps, caller) => { await deps.revokeRefreshTokens(caller.uid); await deps.markRevoked(caller.uid); return { customToken: "ct" }; },
  ...over,
});
const withAuth = (env, w) => Object.assign(env.auth, {
  updateUser: async () => {},
  revokeRefreshTokens: async () => w.revokeNow(),
  verifyIdToken: async (t) => { if (w.isRevoked(t)) { const e = new Error("revoked"); e.code = "auth/id-token-revoked"; throw e; } return {}; },
});

(async () => {
  await test("refuses any project but staging before contacting anything", () => {
    for (const args of [["--project", "butlery-prod"], []]) {
      const r = spawnSync(process.execPath, [path.resolve(__dirname, "../staging-journeys.js"), ...args],
        { encoding: "utf8", env: { PATH: process.env.PATH } });
      assert.notStrictEqual(r.status, 0);
      assert.match(r.stderr, /REFUSED/);
    }
  });

  await test("refuses when an emulator host is set", () => {
    const r = spawnSync(process.execPath, [path.resolve(__dirname, "../staging-journeys.js"), "--project", "butlery-app-staging"],
      { encoding: "utf8", env: { PATH: process.env.PATH, FIRESTORE_EMULATOR_HOST: "localhost:8080" } });
    assert.notStrictEqual(r.status, 0);
    assert.match(r.stderr, /REFUSED/);
  });

  await test("all green, and nothing is left behind", async () => {
    const env = makeEnv();
    const out = await run(env);
    assert.strictEqual(out.length, 2);
    assert.ok(out.every((r) => r.ok), JSON.stringify(out));
    assert.strictEqual(env.users.size, 0);
    assert.strictEqual(env.docs.size, 0);
  });

  await test("an erasure that leaves the profile behind is red and named", async () => {
    const env = makeEnv();
    const out = await run(env, { erasure: { erase: async ({ auth }, uid) => { await auth.deleteUser(uid); return { success: true }; } } });
    const r = out.find((x) => x.name === "erasure");
    assert.strictEqual(r.ok, false);
    assert.match(r.detail, /profile document still exists/);
    assert.match(r.detail, /recipe document still exists/);
    assert.strictEqual(env.docs.size, 0, "cleanup removes what the failed journey left");
  });

  await test("an erasure that keeps the Auth user is red", async () => {
    const env = makeEnv();
    const out = await run(env, { erasure: { erase: async ({ db }, uid) => {
      await db.recursiveDelete(db.collection("users").doc(uid)); return { success: true }; } } });
    assert.match(out.find((x) => x.name === "erasure").detail, /Auth user still exists/);
  });

  await test("a reported failure from the erasure is red", async () => {
    const env = makeEnv();
    const out = await run(env, { erasure: { erase: async () => ({ success: false, failedCollections: ["blocks"], errors: ["x"] }) } });
    assert.match(out.find((x) => x.name === "erasure").detail, /blocks/);
  });

  await test("a cancel that leaves the claim is red", async () => {
    const env = makeEnv();
    const d = goodDeletion(env);
    d.cancel = async ({ db }, uid) => { await db.collection("account_deletion_requests").doc(uid).delete(); return { cancelled: true }; };
    const out = await run(env, { deletion: d });
    assert.match(out.find((x) => x.name === "deletion-grace").detail, /claim left after cancel/);
  });

  await test("a journey that throws is red and its account is still removed", async () => {
    const env = makeEnv();
    const d = goodDeletion(env);
    d.schedule = async () => { throw new Error("boom"); };
    const out = await run(env, { deletion: d });
    assert.match(out.find((x) => x.name === "deletion-grace").detail, /boom/);
    assert.strictEqual(env.users.size, 0);
  });


  await test("revoke-other-sessions: green when the old session dies and the new one lives", async () => {
    const env = makeEnv(), w = makeSessions(); withAuth(env, w);
    const out = await run(env, { sessions: sessionsFor(env, w) });
    const r = out.find((x) => x.name === "revoke-other-sessions");
    assert.ok(r.ok, r.detail);
  });

  await test("revoke-other-sessions: red when the revoke does nothing", async () => {
    const env = makeEnv(), w = makeSessions({ revokeWorks: false }); withAuth(env, w);
    const out = await run(env, { sessions: sessionsFor(env, w) });
    const r = out.find((x) => x.name === "revoke-other-sessions");
    assert.strictEqual(r.ok, false);
    assert.match(r.detail, /second session still refreshes/);
  });

  // BUT-2574: [onPatch] stands in for the deployed trigger, run on the REST save.
  const triggerWorld = (env, onPatch) => {
    Object.assign(env.auth, { updateUser: async () => {}, setCustomUserClaims: async () => {} });
    return async (url, init) => {
      if (url.includes("signInWithPassword")) return { ok: true, json: async () => ({ idToken: "tok", refreshToken: "r" }) };
      assert.strictEqual(init.method, "PATCH");
      assert.match(url, /updateMask\.fieldPaths=/);
      await onPatch(url, JSON.parse(init.body));
      return { ok: true, status: 200, text: async () => "" };
    };
  };
  const pairArgs = (env, fetchFn) => ({ db: env.db, auth: env.auth, fetchFn, apiKey: "k", runId: "r1", pollMs: 0, maxPolls: 2 });

  await test("report-close-moderator: green when the close records its moderator, nothing left", async () => {
    const env = makeEnv();
    const fetchFn = triggerWorld(env, async () => {
      await env.db.collection("moderation_decisions").doc("e2e-report-r1").set({ moderatorId: "mod1" });
    });
    const r = await journeys.journeyReportCloseModerator({ ...pairArgs(env, fetchFn),
      moderator: { uid: "mod1", email: "m" }, reporter: { uid: "rep1", email: "r" } });
    assert.ok(r.ok, r.detail);
    assert.strictEqual(env.docs.size, 0, [...env.docs.keys()].join(","));
  });

  await test("report-close-moderator: red, without the uid, when the record names nobody", async () => {
    const env = makeEnv();
    const fetchFn = triggerWorld(env, async () => {
      await env.db.collection("moderation_decisions").doc("e2e-report-r1").set({ moderatorId: null });
    });
    const r = await journeys.journeyReportCloseModerator({ ...pairArgs(env, fetchFn),
      moderator: { uid: "mod1", email: "m" }, reporter: { uid: "rep1", email: "r" } });
    assert.strictEqual(r.ok, false);
    assert.match(r.detail, /moderator recorded: none/);
    assert.doesNotMatch(r.detail, /mod1/);
  });

  // The deployed triggers and the reopen, each able to fail in one named way.
  const expiryWorld = (env, fault) => {
    const stamp = () => { const ms = Date.now() + 365 * 86400000; return { toMillis: () => ms }; };
    const reports = env.db.collection("reports");
    const collection = env.db.collection;
    env.db.collection = (c) => ({ ...collection(c), doc: (id) => {
      const ref = collection(c).doc(id);
      return c !== "reports" ? ref : { ...ref, delete: async () => {
        await ref.delete();
        if (fault !== "event") await collection("system_events").doc(`content_report_${id}`).delete();
      } };
    } });
    const fetchFn = triggerWorld(env, async (url) => {
      const id = /reports\/([^?]+)/.exec(url)[1];
      const expireAt = stamp();
      await collection("moderation_decisions").doc(id).set({ expireAt });
      const { expireAt: _old, ...rest } = (await reports.doc(id).get()).data();
      const dated = fault === "disowned" || (fault !== "close" && rest.reason !== "misattribution");
      await reports.doc(id).set({ ...rest, status: "closed", ...(dated ? { expireAt } : {}) });
    });
    const reopen = async (db, uid, id) => {
      const { expireAt, ...rest } = (await reports.doc(id).get()).data();
      await reports.doc(id).set({ ...rest, status: "actioned", ...(fault === "reopen" ? { expireAt } : {}) });
    };
    return { fetchFn, reopen };
  };
  const runExpiry = (env, fault) => {
    const { fetchFn, reopen } = expiryWorld(env, fault);
    return journeys.journeyClosedReportExpiry({ ...pairArgs(env, fetchFn), reopen,
      moderator: { uid: "mod1", email: "m" }, reporter: { uid: "rep1", email: "r" } });
  };

  await test("closed-report-expiry: green when every step holds, nothing left", async () => {
    const env = makeEnv();
    const r = await runExpiry(env);
    assert.ok(r.ok, r.detail);
    assert.strictEqual(env.docs.size, 0, [...env.docs.keys()].join(","));
  });

  for (const [fault, says] of [["close", /never got its decision's expiry/], ["reopen", /reopened report still has/],
    ["disowned", /misattribution report got an expiry/], ["event", /event row outlived/]]) {
    await test(`closed-report-expiry: red when "${fault}" fails`, async () => {
      const r = await runExpiry(makeEnv(), fault);
      assert.strictEqual(r.ok, false);
      assert.match(r.detail, says);
    });
  }

  // A stand-in for syncPublicRecipe that runs after each write to a recipe;
  // [fault] leaves out one of its parts. [config] is what staging had before.
  const runPublished = async (fault, { config = { aiEnabled: true }, projectId = "butlery-app-staging" } = {}) => {
    const env = makeEnv();
    const { docs } = env;
    env.db.projectId = projectId;
    if (config) docs.set("system/config", { ...config });
    const switchWrites = [];
    env.auth.setCustomUserClaims = async () => {};
    const [mine, copy, saves, row] = ["users/o1/recipes/e2e-published", "users/o1/public_recipes/e2e-published",
      "users/o1/public_recipe_stats/saves", "activity_events/published_o1"];
    const sync = () => {
      const shown = docs.has(mine) && docs.get(mine).core.showOnProfile;
      if (shown && fault !== "publish") docs.set(copy, { publishedAt: 1 });
      if (!shown && fault !== "hide") docs.delete(copy);
      if (docs.has("users/s1/recipes/e2e-saved")) {
        if (fault !== "count") docs.set(saves, { "e2e-published": 1 });
      } else if (fault !== "uncount") docs.delete(saves);
      const feedOn = (docs.get("system/config") || {}).publishedFeedEnabled === true;
      if (shown && feedOn && fault !== "no row") docs.set(row, { actorId: "o1" });
      if (shown && feedOn && fault === "two rows") docs.set(`${row}_b`, { actorId: "o1" });
      if (!shown && fault !== "stale row") docs.delete(row);
    };
    const collection = env.db.collection;
    env.db.doc = (path) => {
      const [first, ...rest] = path.split("/");
      const ref = rest.slice(1).reduce((at, part, i) => (i % 2 ? at.doc(part) : at.collection(part)), collection(first).doc(rest[0]));
      return {
        ...ref,
        set: async (v) => {
          assert.notStrictEqual(path, "system/config", "the config document is never replaced whole");
          if (path === mine && fault === "throw") throw new Error("write refused");
          await ref.set(v);
          sync();
        },
        update: async (v) => {
          if (path === "system/config") {
            assert.deepStrictEqual(Object.keys(v), ["publishedFeedEnabled"]);
            switchWrites.push(v.publishedFeedEnabled);
            if (fault === "restore" && switchWrites.length === 2) throw new Error("restore refused");
            const next = { ...docs.get(path), ...v };
            if (FieldValue.delete().isEqual(v.publishedFeedEnabled)) delete next.publishedFeedEnabled;
            docs.set(path, next);
            return;
          }
          assert.deepStrictEqual(v, { "core.showOnProfile": false });
          docs.get(path).core.showOnProfile = false;
          sync();
        },
        delete: async () => { await ref.delete(); sync(); },
      };
    };
    env.db.collection = (c) => ({ ...collection(c), where: () => ({ get: async () => {
      const found = [...docs.keys()].filter((k) => k.startsWith(`${c}/`));
      return { size: found.length, docs: found.map((k) => ({ ref: collection(c).doc(k.split("/")[1]) })) };
    } }) });
    const r = await journeys.journeyPublishedRecipe({ db: env.db, auth: env.auth, pollMs: 0, maxPolls: 2,
      owner: { uid: "o1" }, saver: { uid: "s1" } }).catch((err) => ({ ok: false, detail: `threw: ${err.message}` }));
    return { r, switchWrites, config: docs.get("system/config"),
      left: [...docs.keys()].filter((k) => !k.startsWith("users/") && k !== "system/config") };
  };

  // The deployed page as `recipe-link-page` asks for it; [fault] breaks one part.
  const runLinkPage = async (fault) => {
    const env = makeEnv();
    const { docs } = env;
    env.db.projectId = "butlery-app-staging";
    docs.set("system/config", { aiEnabled: true });
    const config = env.db.collection("system").doc("config");
    env.db.doc = () => ({ ...config, update: async (v) => {
      const next = { ...docs.get("system/config"), ...v };
      if (FieldValue.delete().isEqual(v.recipeLinksEnabled)) delete next.recipeLinksEnabled;
      docs.set("system/config", next);
    } });
    const files = new Set();
    const storage = { bucket: () => ({ file: (name) => ({
      name, save: async () => { files.add(name); }, delete: async () => { files.delete(name); },
    }) }) };
    const code = "c".repeat(22);
    const links = {
      open: async (db) => { await db.collection("recipe_links").doc(code).set({ open: true }); return { code }; },
      close: async (db) => {
        if (fault === "close throws") throw new Error("close refused");
        if (fault !== "stays open") await db.collection("recipe_links").doc(code).set({ open: false });
      },
    };
    const fetchFn = async (url) => {
      const answer = (status, text, headers = {}) => ({ status, text: async () => text, headers: new Map(Object.entries(headers)) });
      const path = url.split("recipePage")[1];
      if (path.includes("?")) return answer(302, "", { location: `/r/${code}` });
      if (!path.includes(code) || !docs.get(`recipe_links/${code}`).open) return answer(404, "gone");
      if (path.endsWith("/bild")) return fault === "no photo" ? answer(404, "gone") : answer(200, "", { "content-type": "image/jpeg" });
      return answer(200, `E2E &lt;b&gt;bullar&lt;/b&gt;${fault === "names owner" ? "e2e-secret-name" : ""}`);
    };
    const r = await journeys.journeyRecipeLinkPage({ db: env.db, storage, uid: "o1", fetchFn, links, pollMs: 0, maxPolls: 1 })
      .catch((err) => ({ ok: false, detail: `threw: ${err.message}` }));
    return { r, config: docs.get("system/config"), files: files.size,
      left: [...docs.keys()].filter((k) => !k.startsWith("users/") && k !== "system/config") };
  };

  for (const [fault, says] of [[null, "shown"], ["no photo", "photo answered 404"], ["names owner", "names the owner"],
    ["stays open", "closed answered 200"], ["close throws", "threw: close refused"]]) {
    await test(`recipe-link-page: ${fault || "green"}, and nothing is left behind`, async () => {
      const out = await runLinkPage(fault);
      assert.strictEqual(out.r.ok, fault === null, out.r.detail);
      assert.ok(out.r.detail.includes(says), out.r.detail);
      assert.deepStrictEqual([out.config, out.files, out.left], [{ aiEnabled: true }, 0, []]);
    });
  }

  await test("published-recipe: green with the switch turned on, and put back as it was", async () => {
    for (const [config, was] of [
      [{ aiEnabled: true }, "missing"],
      [{ aiEnabled: true, publishedFeedEnabled: false }, "false"],
      [{ aiEnabled: true, publishedFeedEnabled: true }, "true"],
    ]) {
      const out = await runPublished(null, { config });
      assert.ok(out.r.ok, out.r.detail);
      assert.ok(out.r.detail.startsWith(`feed switch on for the publishing (before and after: ${was})`), out.r.detail);
      assert.strictEqual(out.switchWrites[0], true);
      assert.deepStrictEqual(out.config, config);
      assert.deepStrictEqual(out.left, []);
    }
  });

  await test("published-recipe: refuses any project but staging, nothing written to the switch", async () => {
    for (const projectId of ["butlery-prod", ""]) {
      const { r, switchWrites, config } = await runPublished(null, { projectId });
      assert.strictEqual(r.ok, false);
      assert.match(r.detail, /REFUSED: the feed switch is only changed in butlery-app-staging/);
      assert.deepStrictEqual(switchWrites, []);
      assert.deepStrictEqual(config, { aiEnabled: true });
    }
  });

  await test("published-recipe: red when system/config is missing, and it is not created", async () => {
    const { r, switchWrites, config } = await runPublished(null, { config: null });
    assert.match(r.detail, /system\/config is missing/);
    assert.deepStrictEqual(switchWrites, []);
    assert.strictEqual(config, undefined);
  });

  await test("published-recipe: red when the switch could not be put back", async () => {
    const { r } = await runPublished("restore");
    assert.strictEqual(r.ok, false);
    assert.match(r.detail, /restore refused/);
  });

  for (const [fault, says] of [
    ["publish", /never reached the profile/],
    ["count", /was not counted/],
    ["uncount", /still counted/],
    ["no row", /0 feed rows with the switch on/],
    ["two rows", /2 feed rows with the switch on/],
    ["throw", /write refused/],
    ["hide", /stayed on the profile/],
    ["stale row", /outlived its recipe/],
  ]) {
    await test(`published-recipe: red on "${fault}", nothing left and the switch put back`, async () => {
      const { r, left, config } = await runPublished(fault);
      assert.strictEqual(r.ok, false);
      assert.match(r.detail, says);
      assert.deepStrictEqual(left, []);
      assert.deepStrictEqual(config, { aiEnabled: true });
    });
  }

  // Stands in for trackUnmatchedIngredients and handleSubmit; [fault] breaks one part.
  const runFood = async (fault, { on = false } = {}) => {
    const env = makeEnv();
    const { docs } = env;
    docs.set("system/config", { llm: true, foodCorrectionsEnabled: on });
    env.auth.setCustomUserClaims = async () => {};
    const may = (uid) => (fault === "switch" || docs.get("system/config").foodCorrectionsEnabled) &&
      (fault === "choice" || !docs.has(`users/${uid}/settings/preferences`));
    const day = { firstSeenDay: "d", lastSeenDay: "d" };
    const set = docs.set.bind(docs);
    docs.set = (key, value) => {
      const [, uid, kind] = key.split("/");
      if (kind === "recipes" && fault !== "trigger" && may(uid)) {
        const [food] = value.core.tagResult.unknownIngredients;
        set(`analytics/ingredients/unmatched/${food}`, { name: food, count: 1, ...day, ...(fault === "sender" ? { uid } : {}) });
      }
      return set(key, value);
    };
    const food = {
      correctionId: () => "c1",
      mayCollectFrom: async (_db, uid) => may(uid),
      submit: async ({ auth, data }, deps) => {
        if (!(await deps.mayCollect(auth.uid))) return { counted: false };
        const at = "analytics/ingredients/food_corrections/c1";
        const count = fault === "count" ? 1 : ((docs.get(at) || {}).count || 0) + 1;
        set(at, { ...data, count, ...day });
        return { counted: true };
      },
    };
    const r = await journeys.journeyFoodCounting({ db: env.db, auth: env.auth, runId: "m1x2", food, pollMs: 0, maxPolls: 2,
      fetchFn: async () => ({ status: fault === "open" ? 200 : 401 }), sender: { uid: "s1" }, refuser: { uid: "r1" } });
    return { r, config: docs.get("system/config"), left: [...docs.keys()].filter((k) => k.startsWith("analytics/")) };
  };

  await test("food-counting: green, the switch left as it was, nothing left", async () => {
    for (const on of [false, true]) {
      const { r, config, left } = await runFood(null, { on });
      assert.ok(r.ok, r.detail);
      assert.deepStrictEqual(config, { llm: true, foodCorrectionsEnabled: on });
      assert.deepStrictEqual(left, []);
    }
  });

  for (const [fault, says] of [
    ["open", /answered 200/],
    ["switch", /with the switch off/],
    ["trigger", /never counted/],
    ["choice", /name was counted from someone who had turned it off/],
    ["sender", /the counted name holds .*uid/],
    ["count", /counted 1 times/],
  ]) {
    await test(`food-counting: red on "${fault}", nothing left`, async () => {
      const { r, config, left } = await runFood(fault);
      assert.strictEqual(r.ok, false);
      assert.match(r.detail, says);
      assert.strictEqual(config.foodCorrectionsEnabled, false);
      assert.deepStrictEqual(left, []);
    });
  }

  // [fault] is what the stand-in for `onHouseholdWritten` leaves undone.
  const runLastAdult = async (fault) => {
    const env = makeEnv();
    const { docs } = env;
    const set = docs.set.bind(docs);
    const hid = "households/e2e-la-r1";
    docs.set = (key, value) => {
      set(key, value);
      if (key !== hid || value.memberUserIds.length !== 1) return docs;
      for (const [k, week] of docs) {
        if (!k.startsWith(`${hid}/weeks/`) || fault === "weeks") continue;
        const kept = fault === "teen" ? [] : value.memberUserIds;
        set(k, { ...week, presenceBySlot: { wed: { middag: kept } } });
      }
      if (fault !== "profile") docs.delete("diner_profiles/e2e-child-r1");
      return docs;
    };
    const r = await journeys.journeyLastAdultLeaves({ db: env.db, runId: "r1", pollMs: 0, maxPolls: 2,
      adult: { uid: "adult1" }, teen: { uid: "teen1" }, readLogs: async () => "log-text" });
    return { r, left: [...docs.keys()].filter((k) => !k.startsWith("users/")) };
  };

  await test("last-adult-leaves: green when the weeks and the profile follow, nothing left", async () => {
    const { r, left } = await runLastAdult(null);
    assert.ok(r.ok, r.detail);
    assert.deepStrictEqual(left, []);
  });

  for (const [fault, says] of [
    ["profile", /profile is still there.*log-text/],
    ["weeks", /adult is still in a household week/],
    ["teen", /teen was taken out/],
  ]) {
    await test(`last-adult-leaves: red on "${fault}", without a uid, nothing left`, async () => {
      const { r, left } = await runLastAdult(fault);
      assert.strictEqual(r.ok, false);
      assert.match(r.detail, says);
      assert.ok(!/adult1|teen1/.test(r.detail));
      assert.deepStrictEqual(left, []);
    });
  }

  await test("menu-forged-creator: green when only the forged name goes, nothing left", async () => {
    const env = makeEnv();
    const fetchFn = triggerWorld(env, async () => {
      await env.db.collection("shared_content").doc("e2e-menu-r1").update({ menuSnapshot: { Middag: [
        { id: "e2e-forged", title: "E2E Gryta" }, { id: "e2e-own", createdBy: "sharer1", title: "E2E Egen" }] } });
    });
    const r = await journeys.journeyMenuForgedCreator({ ...pairArgs(env, fetchFn),
      sharer: { uid: "sharer1", email: "s" }, named: { uid: "named1", email: "n" } });
    assert.ok(r.ok, r.detail);
    assert.strictEqual(env.docs.size, 0);
  });

  await test("menu-forged-creator: red when the forged name stays", async () => {
    const env = makeEnv();
    const fetchFn = triggerWorld(env, async (url, body) => {
      const dishes = body.fields.menuSnapshot.mapValue.fields.Middag.arrayValue.values.map((v) =>
        Object.fromEntries(Object.entries(v.mapValue.fields).map(([k, x]) => [k, x.stringValue])));
      await env.db.collection("shared_content").doc("e2e-menu-r1").update({ menuSnapshot: { Middag: dishes } });
    });
    const r = await journeys.journeyMenuForgedCreator({ ...pairArgs(env, fetchFn),
      sharer: { uid: "sharer1", email: "s" }, named: { uid: "named1", email: "n" } });
    assert.strictEqual(r.ok, false);
    assert.match(r.detail, /forged name still on the menu/);
  });

  const teenFor = (env, { hides = true, releasesAt = 19 } = {}) => {
    const year = new Date().getFullYear();
    const mark = async (uid, v) => {
      const user = env.db.collection("users").doc(uid);
      await user.update(v);
      await user.collection("settings").doc("preferences").update(v);
    };
    return {
      hashUid: (uid) => `h-${uid}`,
      verifyAge: async (uid, birthYear) => {
        await mark(uid, { birthYear, isMinor: true });
        if (hides) await env.db.collection("public_profiles").doc(uid).update({ isSearchable: false });
        await env.db.collection("audit_logs").doc(`consent_age_verification_h-${uid}`).set({});
        return { compliant: true, isMinor: true };
      },
      releaseGrownUps: async () => {
        for (const uid of env.users.keys()) {
          const { birthYear } = env.docs.get(`users/${uid}`);
          if (year - birthYear >= releasesAt) await mark(uid, { isMinor: false });
        }
      },
    };
  };
  const teenRun = async (over) => {
    const env = makeEnv();
    const out = await run(env, { teen: teenFor(env, over) });
    return { env, r: out.find((x) => x.name === "teen-profile") };
  };

  await test("teen-profile: green when hidden and released a year later, nothing left", async () => {
    const { env, r } = await teenRun();
    assert.ok(r.ok, r.detail);
    assert.strictEqual(env.docs.size, 0, [...env.docs.keys()].join());
  });

  await test("teen-profile: red when the profile stays searchable", async () => {
    const { r } = await teenRun({ hides: false });
    assert.strictEqual(r.ok, false);
    assert.match(r.detail, /still searchable/);
  });

  await test("teen-profile: red when released too early or never", async () => {
    assert.match((await teenRun({ releasesAt: 18 })).r.detail, /before the year was over/);
    assert.match((await teenRun({ releasesAt: 20 })).r.detail, /still a minor on the account/);
  });

  await test("--inject-failure ends red even when everything else is green", async () => {
    const out = await run(makeEnv(), { injectFailure: true });
    assert.ok(out.some((r) => !r.ok));
  });

  await test("synthetic accounts use a reserved .invalid address", () => {
    assert.match(journeys.syntheticEmail("abc"), /^e2e-abc@staging-e2e\.invalid$/);
  });

  const failed = results.filter((r) => !r.ok);
  for (const r of results) { console.log(`${r.ok ? "PASS" : "FAIL"} ${r.name}`); if (!r.ok) console.log(r.err); }
  console.log(`${results.length - failed.length}/${results.length} passed`);
  process.exit(failed.length ? 1 : 0);
})();
