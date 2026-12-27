#!/usr/bin/env node
/**
 * BUT-2424: end-to-end journeys against the STAGING project with synthetic
 * accounts. Where staging-smoke.js only reads, this writes: each journey makes
 * its own throwaway account, runs real backend code against real Firestore and
 * Auth, and asserts what is left.
 *
 * Never production: the project gate (BUT-2419) refuses anything but
 * butlery-app-staging, and an emulator host variable is refused because it
 * would redirect the writes. Accounts are named `e2e-<runId>@staging-e2e.invalid`
 * and deleted in a `finally`, also when a journey fails.
 *
 * Usage (from functions/, after `npm ci && npm run build`):
 *   node scripts/staging-journeys.js --project butlery-app-staging
 */
"use strict";

const STAGING_PROJECT = "butlery-app-staging";
const STORAGE_BUCKET = "butlery-app-staging.firebasestorage.app";
// The web client key is public and already shipped in the app; read it from there instead of copying it.
function stagingWebApiKey() {
  const src = require("fs").readFileSync(require("path").join(__dirname, "../../lib/firebase_options_staging.dart"), "utf8");
  const m = /FirebaseOptions web = FirebaseOptions\(\s*apiKey: '([^']+)'/.exec(src);
  if (!m) throw new Error("web apiKey not found in firebase_options_staging.dart");
  return m[1];
}
const STAGING_REFERER = "https://butlery-app-staging.firebaseapp.com/";
/** One dark green pixel. */
const PIXEL_PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNQsdABAAEMAImsdC/PAAAAAElFTkSuQmCC";
const EMULATOR_HOST_VARS = [
  "FIRESTORE_EMULATOR_HOST",
  "FIREBASE_AUTH_EMULATOR_HOST",
  "FIREBASE_STORAGE_EMULATOR_HOST",
];

function parseArgs(argv) {
  const out = { injectFailure: false };
  for (const arg of argv) if (arg === "--inject-failure") out.injectFailure = true;
  return out;
}

function syntheticEmail(runId) {
  return `e2e-${runId}@staging-e2e.invalid`;
}

async function exists(ref) {
  return (await ref.get()).exists;
}

async function userIsGone(auth, uid) {
  try {
    await auth.getUser(uid);
    return false;
  } catch (err) {
    return err && err.code === "auth/user-not-found";
  }
}

/** Each journey returns { name, ok, detail }; an unexpected throw is a red journey. */
async function journeyDeletionGrace({ db, auth, uid, schedule, cancel, requestsCollection, claim }) {
  const name = "deletion-grace";
  const request = db.collection(requestsCollection).doc(uid);
  const { scheduledFor } = await schedule({ db, auth }, uid, "staging-e2e", Date.now());
  const claimed = (await auth.getUser(uid)).customClaims || {};
  const problems = [];
  if (claimed[claim] !== scheduledFor) problems.push("claim not set after scheduling");
  if (!(await exists(request))) problems.push("request missing after scheduling");
  const { cancelled } = await cancel({ db, auth }, uid);
  if (!cancelled) problems.push("cancel reported nothing to cancel");
  if ((((await auth.getUser(uid)).customClaims) || {})[claim] !== undefined) problems.push("claim left after cancel");
  if (await exists(request)) problems.push("request left after cancel");
  return { name, ok: problems.length === 0, detail: problems.join("; ") || "scheduled, claimed, cancelled, cleaned" };
}

async function journeyErasure({ db, auth, storage, uid, email, erase }) {
  const name = "erasure";
  const profile = db.collection("users").doc(uid);
  const recipe = profile.collection("recipes").doc("e2e-recipe");
  await profile.set({ e2e: true, createdAt: new Date() });
  await recipe.set({ title: "E2E-recept", e2e: true });
  const res = await erase({ db, auth, storage }, uid, email, "staging-e2e");
  const problems = [];
  if (!res.success) problems.push(`erase reported failure: ${(res.errors || []).join(", ") || "no detail"}`);
  if ((res.failedCollections || []).length > 0) problems.push(`failed: ${res.failedCollections.join(", ")}`);
  if (!(await userIsGone(auth, uid))) problems.push("Auth user still exists");
  if (await exists(profile)) problems.push("profile document still exists");
  if (await exists(recipe)) problems.push("recipe document still exists");
  return { name, ok: problems.length === 0, detail: problems.join("; ") || "account, profile and recipe erased" };
}

// Password sign-in, not custom tokens: the staging CI identity may not sign blobs (iam.serviceAccounts.signBlob).
async function restSession(fetchFn, credentials, apiKey) {
  const res = await fetchFn(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${apiKey}`,
    { method: "POST", headers: { "content-type": "application/json", referer: STAGING_REFERER },
      body: JSON.stringify({ email: credentials.email, password: credentials.password, returnSecureToken: true }) },
  );
  const body = await res.json();
  if (!res.ok) throw new Error(`sign-in failed: ${(body.error && body.error.message) || res.status}`);
  return { idToken: body.idToken, refreshToken: body.refreshToken };
}

async function refreshOutcome(fetchFn, refreshToken, apiKey) {
  const res = await fetchFn(
    `https://securetoken.googleapis.com/v1/token?key=${apiKey}`,
    { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded", referer: STAGING_REFERER },
      body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refreshToken)}` },
  );
  const body = await res.json();
  return res.ok ? "refreshed" : (body.error && body.error.message) || `http ${res.status}`;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function journeyRevokeOtherSessions({ db, auth, uid, email, revoke, fetchFn, pauseMs, apiKey }) {
  const name = "revoke-other-sessions";
  const problems = [];
  await db.collection("users").doc(uid).set({ e2e: true, createdAt: new Date() });
  const credentials = { email, password: `Pw-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}!` };
  await auth.updateUser(uid, { password: credentials.password });
  const a = await restSession(fetchFn, credentials, apiKey);
  const b = await restSession(fetchFn, credentials, apiKey);
  if ((await refreshOutcome(fetchFn, b.refreshToken, apiKey)) !== "refreshed") problems.push("second session could not refresh before the revoke");
  // Token validity is counted in whole seconds, so the sign-ins must predate the revoke.
  await sleep(pauseMs);
  const nowMs = Date.now();
  await revoke(
    {
      getAccount: async () => ({ providerIds: ["google.com"], enrolledFactorCount: 0 }),
      createCustomToken: async () => "unused-in-staging-journey",
      revokeRefreshTokens: (id) => auth.revokeRefreshTokens(id),
      enforceRateLimit: async () => {},
      markRevoked: (id) => db.collection("users").doc(id).update({ sessionsRevokedAt: new Date() }),
      audit: async () => {},
      now: () => nowMs,
    },
    { uid, token: { auth_time: Math.floor(nowMs / 1000), firebase: { sign_in_provider: "google.com" } } },
  );
  await sleep(pauseMs);
  const bAfter = await refreshOutcome(fetchFn, b.refreshToken, apiKey);
  if (bAfter === "refreshed") problems.push("second session still refreshes after the revoke");
  if ((await refreshOutcome(fetchFn, a.refreshToken, apiKey)) === "refreshed") problems.push("first session's old refresh token still works");
  const checked = await auth.verifyIdToken(b.idToken, true).then(() => "accepted", (e) => e.code);
  if (checked !== "auth/id-token-revoked") problems.push(`revocation check on second session said ${checked}`);
  const fresh = await restSession(fetchFn, credentials, apiKey);
  if ((await refreshOutcome(fetchFn, fresh.refreshToken, apiKey)) !== "refreshed") problems.push("the new session cannot refresh");
  if (!(((await db.collection("users").doc(uid).get()).data() || {}).sessionsRevokedAt)) problems.push("notice not written");
  return { name, ok: problems.length === 0, detail: problems.join("; ") || `second session ends with "${bAfter}", new session works, notice written` };
}

/**
 * BUT-2590, against the DEPLOYED sign-in gate: an old unverified account is
 * refused, a pass admits one password re-check, that session can move the
 * address, an account waiting for deletion can sign in to undo it, and a
 * password reset lets the owner in (BUT-2613).
 */
async function journeyUnverifiedReauth({ db, auth, uid, email, runId, writePass, deletionClaim, fetchFn, pauseMs, apiKey }) {
  const name = "unverified-reauth";
  const problems = [];
  const gate = ((await db.collection("system").doc("config").get()).data() || {}).signupAllowlistEnabled;
  if (gate === false) return { name, ok: false, detail: "the guest list is off in staging, so nothing was measured" };
  // Past the gate's two-minute sign-up window, without waiting for it.
  const old = new Date(Date.now() - 60 * 60 * 1000).toUTCString();
  await auth.deleteUser(uid);
  const imported = await auth.importUsers([{ uid, email, emailVerified: false, metadata: { creationTime: old, lastSignInTime: old } }]);
  if (imported.failureCount) throw new Error(`import failed: ${imported.errors[0].error.code}`);
  const credentials = { email, password: `Pw-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}!` };
  await auth.updateUser(uid, { password: credentials.password });
  const attempt = (c = credentials) => restSession(fetchFn, c, apiKey).then((s) => ({ s }), (e) => ({ error: e.message }));
  const refused = (r) => Boolean(r.error && /BLOCKING_FUNCTION|SIGNUP_EMAIL_UNVERIFIED/.test(r.error));

  const before = await attempt();
  if (!refused(before)) problems.push(`without a pass: ${before.error || "signed in"}`);
  await writePass(db, uid, Date.now());
  const wrong = await attempt({ email, password: "wrong-password-1!" });
  if (!wrong.error || refused(wrong)) problems.push(`wrong password with a pass: ${wrong.error || "signed in"}`);
  const withPass = await attempt();
  if (!withPass.s) problems.push(`with a pass: ${withPass.error}`);
  const again = await attempt();
  if (!refused(again)) problems.push(`second use of the pass: ${again.error || "signed in"}`);

  const newEmail = syntheticEmail(`${runId}-unverified-new`);
  const post = async (method, body) => {
    const res = await fetchFn(`https://identitytoolkit.googleapis.com/v1/accounts:${method}?key=${apiKey}`,
      { method: "POST", headers: { "content-type": "application/json", referer: STAGING_REFERER }, body: JSON.stringify(body) });
    const json = await res.json();
    return { json, error: res.ok ? null : (json.error && json.error.message) || `http ${res.status}` };
  };
  if (withPass.s) {
    // A password change revokes the older sessions; the one that made it must
    // still count as live, or the next re-check gets no pass.
    // Token validity is counted in whole seconds, hence the pause.
    await sleep(pauseMs);
    credentials.password += "2";
    const changed = await post("update", { idToken: withPass.s.idToken, password: credentials.password, returnSecureToken: true });
    if (changed.error) problems.push(`changing the password: ${changed.error}`);
    const live = await auth.verifyIdToken(changed.json.idToken || "", true).then(() => null, (e) => e.code);
    if (live) problems.push(`the session that changed the password reads as ${live}`);
    const { error: asked } = await post("sendOobCode", { requestType: "VERIFY_AND_CHANGE_EMAIL", idToken: changed.json.idToken, newEmail });
    if (asked) problems.push(`asking for the change: ${asked}`);
    const link = new URL(await auth.generateVerifyAndChangeEmailLink(email, newEmail));
    const { error: applied } = await post("update", { oobCode: link.searchParams.get("oobCode") });
    if (applied) problems.push(`opening the link: ${applied}`);
    const user = await auth.getUser(uid);
    if (user.email !== newEmail || !user.emailVerified) problems.push("the address did not change to a verified one");
    const moved = await attempt({ ...credentials, email: newEmail });
    if (!moved.s) problems.push(`sign-in with the new address: ${moved.error}`);
  }

  await auth.updateUser(uid, { emailVerified: false });
  const current = { ...credentials, email: (await auth.getUser(uid)).email };
  await auth.setCustomUserClaims(uid, { [deletionClaim]: Date.now() });
  const undo = await attempt(current);
  if (!undo.s) problems.push(`waiting for deletion: ${undo.error}`);
  await auth.setCustomUserClaims(uid, {});
  const after = await attempt(current);
  if (!refused(after)) problems.push(`after the undo: ${after.error || "signed in"}`);

  // BUT-2613: a refused owner whose verification mail is lost gets in through
  // "Glömt lösenord", as the app's refusal text says.
  const reset = new URL(await auth.generatePasswordResetLink(current.email));
  const renewed = { ...current, password: `${current.password}3` };
  const { error: resetError } = await post("resetPassword", { oobCode: reset.searchParams.get("oobCode"), newPassword: renewed.password });
  if (resetError) problems.push(`choosing a new password: ${resetError}`);
  if (!(await auth.getUser(uid)).emailVerified) problems.push("a password reset did not verify the address");
  const recovered = await attempt(renewed);
  if (!recovered.s) problems.push(`sign-in after a password reset: ${recovered.error}`);
  return { name, ok: problems.length === 0, detail: problems.join("; ") || "refused without a pass, one re-check with it, address changed, undo possible, password reset lets the owner in" };
}

/** A plain JS value as a Firestore REST `Value`. */
function restValue(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(restValue) } };
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number") return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === "string") return { stringValue: v };
  return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, restValue(x)])) } };
}

function restDocUrl(path) {
  return `https://firestore.googleapis.com/v1/projects/${STAGING_PROJECT}/databases/(default)/documents/${path}`;
}

/** ISO week key ("2026-W50") of [date]. */
function isoWeekKey(date) {
  const d = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
  const day = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - day);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const week = Math.ceil(((d - yearStart) / 86400000 + 1) / 7);
  return { key: `${d.getUTCFullYear()}-W${String(week).padStart(2, "0")}`, monday: new Date(d.getTime() - 3 * 86400000) };
}

/**
 * The function's log lines since [since], one per line, for a red journey to
 * show what the deployed trigger saw. [getToken] is the admin app's own
 * credential, so no second auth client picks its own project. Needs logging
 * read access; says so when it has none.
 */
async function readFunctionLogs(fetchFn, getToken, service, since) {
  try {
    const token = await getToken();
    const res = await fetchFn("https://logging.googleapis.com/v2/entries:list", {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify({
        resourceNames: [`projects/${STAGING_PROJECT}`],
        filter: `resource.type="cloud_run_revision" AND resource.labels.service_name="${service}" AND timestamp>="${since.toISOString()}"`,
        orderBy: "timestamp asc",
        pageSize: 20,
      }),
    });
    const body = await res.json();
    if (!res.ok) return `unreadable (http ${res.status} ${(body.error && body.error.status) || ""})`;
    const lines = (body.entries || []).map((e) => {
      const p = e.jsonPayload || {};
      const fields = ["authType", "person", "ownerMatch", "pairs", "written"].filter((k) => k in p).map((k) => `${k}=${JSON.stringify(p[k])}`);
      return `${e.severity || "?"} ${p.message || (e.textPayload || "").slice(0, 120)} ${fields.join(" ")}`.trim();
    });
    return lines.length ? lines.join(" | ") : "no log entries (did the trigger run?)";
  } catch (err) {
    return `unreadable (${err.message})`;
  }
}

/**
 * Del 3a (BUT-2561): an adult's OWN client write of a household week, signed
 * in with a password like the app, must open the dish's recipe to the other
 * member. This is the part the emulator cannot show: the auth type the
 * deployed trigger sees for a real end-user write.
 */
async function journeyHouseholdRecipeGrant({ db, auth, owner, member, fetchFn, apiKey, runId, pollMs, maxPolls, readLogs }) {
  const name = "household-recipe-grant";
  const problems = [];
  const hid = `e2e-hh-${runId}`;
  const recipeId = "e2e-hh-recipe";
  const notInWeek = "e2e-hh-other-recipe";
  const year = new Date().getUTCFullYear();
  const members = [owner.uid, member.uid];
  try {
    for (const u of [owner, member]) {
      await db.collection("users").doc(u.uid).set({ e2e: true, birthYear: year - 35, createdAt: new Date() });
    }
    for (const id of [recipeId, notInWeek]) {
      await db.collection("users").doc(owner.uid).collection("recipes").doc(id)
        .set({ title: `E2E ${id}`, createdBy: owner.uid, e2e: true });
    }
    await db.collection("households").doc(hid).set({
      name: "E2E-hushållet",
      members: members.map((userId) => ({ userId, permission: "view", addedAt: new Date() })),
      memberUserIds: members,
      memberPermissions: Object.fromEntries(members.map((u) => [u, "view"])),
      createdBy: owner.uid,
      createdAt: new Date(),
      updatedAt: new Date(),
      schemaVersion: 1,
      e2e: true,
    });

    const sessions = {};
    for (const u of [owner, member]) {
      const password = `Pw-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}!`;
      await auth.updateUser(u.uid, { password });
      // The app's accounts get this claim from the age check at sign-up.
      await auth.setCustomUserClaims(u.uid, { ageCompliant: true });
      sessions[u.uid] = await restSession(fetchFn, { email: u.email, password }, apiKey);
    }
    const readRecipe = async (id) => (await fetchFn(
      `${restDocUrl(`users/${owner.uid}/recipes/${id}`)}?key=${apiKey}`,
      { headers: { authorization: `Bearer ${sessions[member.uid].idToken}`, referer: STAGING_REFERER } },
    )).status;

    if ((await readRecipe(recipeId)) !== 403) problems.push("member could read the recipe before any week named it");

    const now = new Date();
    const { key: weekKey, monday } = isoWeekKey(now);
    const week = {
      contributorUserIds: [owner.uid],
      createdAt: now,
      entries: [{
        changedAt: now, changedBy: owner.uid, day: "wed", id: "e2e-e1",
        recipeId, recipeOwnerId: owner.uid, recipeTitle: `E2E ${recipeId}`, slot: "middag",
      }],
      householdId: hid,
      lastChangedAt: now,
      lastChangedBy: owner.uid,
      revId: `rev-e2e-${runId}`,
      schemaVersion: 1,
      updatedAt: now,
      userId: hid,
      weekStartDate: monday,
    };
    const write = await fetchFn(`${restDocUrl(`households/${hid}/weeks/${weekKey}`)}?key=${apiKey}`, {
      method: "PATCH",
      headers: { authorization: `Bearer ${sessions[owner.uid].idToken}`, referer: STAGING_REFERER, "content-type": "application/json" },
      body: JSON.stringify({ fields: restValue(week).mapValue.fields }),
    });
    if (!write.ok) {
      problems.push(`owner's week write refused: http ${write.status} ${(await write.text()).slice(0, 200)}`);
      return { name, ok: false, detail: problems.join("; ") };
    }

    const grant = db.collection("recipe_household_access").doc(owner.uid).collection("household_recipe_grants").doc(recipeId);
    let readerUntil = null;
    for (let i = 0; i < maxPolls && !readerUntil; i++) {
      await sleep(pollMs);
      readerUntil = (((await grant.get()).data() || {}).readerUntil || {})[member.uid] || null;
    }
    if (!readerUntil) {
      problems.push(`no grant for the member ${maxPolls * pollMs / 1000} s after the owner's write`);
      if (readLogs) problems.push(`trigger log: ${await readLogs("onhouseholdweekwritten", now)}`);
    }
    if (readerUntil && ((await grant.get()).data().readerUntil || {})[owner.uid]) problems.push("owner listed as their own reader");
    const after = await readRecipe(recipeId);
    if (after !== 200) problems.push(`member's read of the recipe answered ${after} after the grant`);
    if ((await readRecipe(notInWeek)) !== 403) problems.push("member could read a recipe the week does not name");
    return { name, ok: problems.length === 0, detail: problems.join("; ") || `owner's write in ${weekKey} opened the recipe to the member; a recipe outside the week stayed closed` };
  } finally {
    await db.recursiveDelete(db.collection("households").doc(hid)).catch(() => {});
    await db.recursiveDelete(db.collection("recipe_household_access").doc(owner.uid)).catch(() => {});
  }
}

/** A password session for [u], signed in through REST like the app. */
async function appSession(auth, fetchFn, u, apiKey) {
  const password = `Pw-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}!`;
  await auth.updateUser(u.uid, { password });
  await auth.setCustomUserClaims(u.uid, { ageCompliant: true });
  return restSession(fetchFn, { email: u.email, password }, apiKey);
}

/** PATCH of only [fields] on [path] as the signed-in [idToken]. */
function restPatch(fetchFn, path, fields, idToken, apiKey) {
  const mask = Object.keys(fields).map((k) => `updateMask.fieldPaths=${encodeURIComponent(k)}`).join("&");
  return fetchFn(`${restDocUrl(path)}?key=${apiKey}&${mask}`, {
    method: "PATCH",
    headers: { authorization: `Bearer ${idToken}`, referer: STAGING_REFERER, "content-type": "application/json" },
    body: JSON.stringify({ fields: restValue(fields).mapValue.fields }),
  });
}

/** What the deployed report triggers write around a journey's report, best effort. */
async function cleanUpReport(db, reportId, { moderatorUid, reporterUid, owner }) {
  for (const [c, id] of [["moderation_decisions", reportId], ["reports", reportId], ["report_evidence", reportId],
    ["admins", moderatorUid], ["system_events", `content_report_${reportId}`]]) {
    await db.collection(c).doc(id).delete().catch(() => {});
  }
  await db.recursiveDelete(db.collection("user_moderation").doc(owner)).catch(() => {});
  await db.recursiveDelete(db.collection("users").doc(owner)).catch(() => {});
  for (const [c, f, v] of [["audit_logs", "resourceId", reportId], ["report_processing_markers", "reportId", reportId],
    ["notification_history", "userId", reporterUid], ["notification_history", "userId", owner]]) {
    try {
      const found = await db.collection(c).where(f, "==", v).get();
      await Promise.all(found.docs.map((d) => d.ref.delete().catch(() => {})));
    } catch { /* best effort */ }
  }
}

/**
 * BUT-2574: a moderator's own signed-in close must name them in
 * `moderation_decisions`. Prints whether it did, never the uid.
 */
async function journeyReportCloseModerator({ db, auth, moderator, reporter, fetchFn, apiKey, runId, pollMs, maxPolls, readLogs }) {
  const name = "report-close-moderator";
  const reportId = `e2e-report-${runId}`;
  const decision = db.collection("moderation_decisions").doc(reportId);
  // No account: the reported person is nobody, so no strike lands on a real one.
  const owner = `e2e-owner-${runId}`;
  try {
    await db.collection("admins").doc(moderator.uid).set({ e2e: true, createdAt: new Date() });
    await db.collection("reports").doc(reportId).set({
      reporterId: reporter.uid,
      contentType: "comment",
      contentId: `e2e-comment-${runId}`,
      contentOwnerId: owner,
      reason: "harassment",
      status: "actioned",
      createdAt: new Date(),
    });
    const session = await appSession(auth, fetchFn, moderator, apiKey);
    const now = new Date();
    const close = await restPatch(fetchFn, `reports/${reportId}`, { status: "closed" }, session.idToken, apiKey);
    if (!close.ok) {
      return { name, ok: false, detail: `moderator's close refused: http ${close.status} ${(await close.text()).slice(0, 200)}` };
    }
    let row = null;
    for (let i = 0; i < maxPolls && !row; i++) {
      await sleep(pollMs);
      row = (await decision.get()).data() || null;
    }
    if (!row) {
      const log = readLogs ? `; trigger log: ${await readLogs("onreportdecision", now)}` : "";
      return { name, ok: false, detail: `no decision record ${maxPolls * pollMs / 1000} s after the close${log}` };
    }
    const named = row.moderatorId === moderator.uid;
    return {
      name,
      ok: named,
      detail: named ? "the signed-in close recorded its moderator" : `moderator recorded: ${row.moderatorId === null ? "none" : "someone else"}`,
    };
  } finally {
    await cleanUpReport(db, reportId, { moderatorUid: moderator.uid, reporterUid: reporter.uid, owner });
  }
}

/**
 * BUT-2566, against the DEPLOYED report triggers: a close gives the report its
 * decision record's expiry, a reopen takes it off, a second close puts it back,
 * deleting the closed report takes its event row, and a misattribution report
 * gets no expiry.
 */
async function journeyClosedReportExpiry({ db, auth, moderator, reporter, reopen, fetchFn, apiKey, runId, pollMs, maxPolls, readLogs }) {
  const name = "closed-report-expiry";
  const owner = `e2e-owner-exp-${runId}`;
  const ids = { ordinary: `e2e-expiry-${runId}`, disowned: `e2e-disowned-${runId}` };
  const report = (id) => db.collection("reports").doc(id);
  const read = async (ref) => (await ref.get()).data();
  const started = new Date();
  const until = async (probe) => {
    for (let i = 0; i < maxPolls; i++) {
      await sleep(pollMs);
      if (await probe()) return true;
    }
    return false;
  };
  const failed = async (detail, service) =>
    ({ name, ok: false, detail: readLogs ? `${detail}; trigger log: ${await readLogs(service, started)}` : detail });
  try {
    await db.collection("admins").doc(moderator.uid).set({ e2e: true, createdAt: new Date() });
    for (const [id, reason] of [[ids.ordinary, "harassment"], [ids.disowned, "misattribution"]]) {
      await report(id).set({
        reporterId: reporter.uid,
        contentType: "comment",
        contentId: `e2e-comment-${runId}`,
        contentOwnerId: owner,
        reason,
        status: "actioned",
        createdAt: new Date(),
      });
    }
    const session = await appSession(auth, fetchFn, moderator, apiKey);
    const close = async (id) => {
      const res = await restPatch(fetchFn, `reports/${id}`, { status: "closed" }, session.idToken, apiKey);
      if (!res.ok) throw new Error(`close refused: http ${res.status} ${(await res.text()).slice(0, 200)}`);
    };
    const hasRecordsExpiry = async () => {
      const record = await read(db.collection("moderation_decisions").doc(ids.ordinary));
      const stored = await read(report(ids.ordinary));
      return Boolean(record && record.expireAt && stored && stored.expireAt &&
        stored.expireAt.toMillis() === record.expireAt.toMillis());
    };

    await close(ids.ordinary);
    if (!(await until(hasRecordsExpiry))) return failed("the closed report never got its decision's expiry", "onreportdecision");
    const days = ((await read(report(ids.ordinary))).expireAt.toMillis() - started.getTime()) / 86400000;
    if (days < 364 || days > 366) return { name, ok: false, detail: `the expiry is ${Math.round(days)} days out, not 365` };

    await reopen(db, moderator.uid, ids.ordinary);
    const open = await read(report(ids.ordinary));
    if (open.status === "closed" || "expireAt" in open) return { name, ok: false, detail: "the reopened report still has an expiry" };

    await close(ids.ordinary);
    if (!(await until(hasRecordsExpiry))) return failed("the second close gave no expiry", "onreportdecision");

    await close(ids.disowned);
    if (!(await until(() => exists(db.collection("moderation_decisions").doc(ids.disowned))))) {
      return failed("no decision record for the misattribution report", "onreportdecision");
    }
    if ("expireAt" in (await read(report(ids.disowned)))) return { name, ok: false, detail: "the misattribution report got an expiry" };

    const event = db.collection("system_events").doc(`content_report_${ids.ordinary}`);
    await event.set({ e2e: true, createdAt: new Date() });
    await report(ids.ordinary).delete();
    if (!(await until(async () => !(await exists(event))))) return failed("the event row outlived its closed report", "onreportevidencelifecycle");
    return { name, ok: true, detail: "expiry set on close, off on reopen, back on re-close; event row gone with the report; misattribution kept" };
  } finally {
    for (const id of Object.values(ids)) {
      await cleanUpReport(db, id, { moderatorUid: moderator.uid, reporterUid: reporter.uid, owner });
    }
  }
}

/**
 * BUT-2352/BUT-2574: a sharer's own signed-in save that names someone else
 * as a dish's creator, with no recipe of theirs behind it, loses that name.
 */
async function journeyMenuForgedCreator({ db, auth, sharer, named, fetchFn, apiKey, runId, pollMs, maxPolls, readLogs }) {
  const name = "menu-forged-creator";
  const menuId = `e2e-menu-${runId}`;
  const menu = db.collection("shared_content").doc(menuId);
  try {
    await menu.set({
      sharedByUserId: sharer.uid,
      contentType: "menu",
      sharedAt: new Date(),
      sharedToUserIds: [named.uid],
      menuName: "E2E-veckan",
      menuSnapshot: { Middag: [] },
      e2e: true,
    });
    const session = await appSession(auth, fetchFn, sharer, apiKey);
    const now = new Date();
    const snapshot = {
      Middag: [
        { id: "e2e-forged", createdBy: named.uid, title: "E2E Gryta" },
        { id: "e2e-own", createdBy: sharer.uid, title: "E2E Egen" },
      ],
    };
    const save = await restPatch(fetchFn, `shared_content/${menuId}`, { menuSnapshot: snapshot }, session.idToken, apiKey);
    if (!save.ok) {
      return { name, ok: false, detail: `sharer's save refused: http ${save.status} ${(await save.text()).slice(0, 200)}` };
    }
    let dishes = null;
    for (let i = 0; i < maxPolls && !dishes; i++) {
      await sleep(pollMs);
      const current = (((await menu.get()).data() || {}).menuSnapshot || {}).Middag || [];
      if (!current.some((d) => d.id === "e2e-forged" && "createdBy" in d)) dishes = current;
    }
    if (!dishes) {
      const log = readLogs ? `; trigger log: ${await readLogs("onmenudishcreatorwrite", now)}` : "";
      return { name, ok: false, detail: `forged name still on the menu ${maxPolls * pollMs / 1000} s after the save${log}` };
    }
    const own = dishes.find((d) => d.id === "e2e-own");
    if (!own || own.createdBy !== sharer.uid) return { name, ok: false, detail: "the sharer's own name was removed too" };
    return { name, ok: true, detail: "the forged name was removed and the sharer's own name kept" };
  } finally {
    await menu.delete().catch(() => {});
  }
}

/**
 * BUT-2764: an adult leaves and only a teen is left, so the deployed
 * `onHouseholdWritten` takes the adult out of the weeks and deletes the child's
 * diner profile. The weeks are read newest first by document id, a query the
 * emulator refuses, and the deletion comes after it in the same run.
 */
async function journeyLastAdultLeaves({ db, adult, teen, runId, pollMs, maxPolls, readLogs }) {
  const name = "last-adult-leaves";
  const hid = `e2e-la-${runId}`;
  const household = db.collection("households").doc(hid);
  const profile = db.collection("diner_profiles").doc(`e2e-child-${runId}`);
  const weeks = ["2026-W01", "2026-W02"].map((k) => household.collection("weeks").doc(k));
  const year = new Date().getUTCFullYear();
  const now = new Date();
  const roster = (uids) => ({
    members: uids.map((userId) => ({ userId, permission: "view", addedAt: now })),
    memberUserIds: uids,
    memberPermissions: Object.fromEntries(uids.map((u) => [u, "view"])),
    updatedAt: now,
  });
  try {
    await db.collection("users").doc(adult.uid).set({ e2e: true, birthYear: year - 35, isMinor: false, createdAt: now });
    await db.collection("users").doc(teen.uid).set({ e2e: true, birthYear: year - 15, isMinor: true, createdAt: now });
    await household.set({
      name: "E2E-hushållet", ...roster([adult.uid, teen.uid]),
      createdBy: teen.uid, createdAt: now, schemaVersion: 1, e2e: true,
    });
    await profile.set({
      householdId: hid, name: "E2E", ageBand: "child", createdBy: adult.uid,
      createdAt: now, updatedAt: now, schemaVersion: 1, e2e: true,
    });
    for (const week of weeks) {
      await week.set({
        householdId: hid, userId: hid, entries: [], schemaVersion: 1, updatedAt: now,
        presenceBySlot: { wed: { middag: [adult.uid, teen.uid] } }, e2e: true,
      });
    }

    const left = new Date();
    await household.update(roster([teen.uid]));
    let gone = false;
    for (let i = 0; i < maxPolls && !gone; i++) {
      await sleep(pollMs);
      gone = !(await exists(profile));
    }
    const problems = [];
    if (!gone) problems.push(`the child's profile is still there ${maxPolls * pollMs / 1000} s after the last adult left`);
    for (const week of weeks) {
      const ids = (((await week.get()).data() || {}).presenceBySlot || {}).wed?.middag || [];
      if (ids.includes(adult.uid)) problems.push("the adult is still in a household week");
      if (!ids.includes(teen.uid)) problems.push("the teen was taken out of a household week");
    }
    if (problems.length > 0 && readLogs) problems.push(`trigger log: ${await readLogs("onhouseholdwritten", left)}`);
    return { name, ok: problems.length === 0, detail: problems.join("; ") || "the adult left the weeks and the child's profile was deleted" };
  } finally {
    await profile.delete().catch(() => {});
    await db.recursiveDelete(household).catch(() => {});
  }
}

/**
 * BUT-2600: a teen who states their age leaves people-search, and stops being a
 * minor in the weekly pass once the year they turn 18 is over. The pass runs its
 * real query, so it also shows that staging has the indexes it needs.
 */
async function journeyTeenProfile({ db, uid, verifyAge, releaseGrownUps, hashUid }) {
  const name = "teen-profile";
  const user = db.collection("users").doc(uid);
  const settings = user.collection("settings").doc("preferences");
  const profile = db.collection("public_profiles").doc(uid);
  const read = async (ref) => (await ref.get()).data() || {};
  const year = new Date().getFullYear();
  const problems = [];
  try {
    await user.set({ e2e: true, createdAt: new Date() });
    await profile.set({ userId: uid, displayName: "E2E", isSearchable: true, e2e: true });

    // Turns 18 this year, so still a minor until New Year.
    const verdict = await verifyAge(uid, year - 18);
    if (!verdict.compliant || !verdict.isMinor) problems.push("the age check did not call them a minor");
    if ((await read(user)).isMinor !== true) problems.push("not marked as a minor on the account");
    if ((await read(settings)).isMinor !== true) problems.push("not marked as a minor in the settings");
    if ((await read(profile)).isSearchable !== false) problems.push("still searchable after the age check");

    await releaseGrownUps();
    if ((await read(user)).isMinor !== true) problems.push("released before the year was over");

    await user.update({ birthYear: year - 19 });
    await releaseGrownUps();
    if ((await read(user)).isMinor !== false) problems.push("still a minor on the account the year after");
    if ((await read(settings)).isMinor !== false) problems.push("still a minor in the settings the year after");
    if ((await read(profile)).isSearchable !== false) problems.push("the release changed their search choice");
    return { name, ok: problems.length === 0, detail: problems.join("; ") || "out of search at the age check, minor for the whole year, released the year after" };
  } finally {
    await profile.delete().catch(() => {});
    await db.collection("audit_logs").doc(`consent_age_verification_${hashUid(uid)}`).delete().catch(() => {});
  }
}

/**
 * Runs [body] with `system/config.publishedFeedEnabled` on, then puts back what
 * was there; a missing field is removed again. The switch counts for everyone in
 * the project, so the client's own project is checked here too, whoever calls.
 * `syncPublicRecipe` reads the switch in each publishing transaction, never from
 * a cache, so it applies to the next recipe published.
 */
async function withPublishedFeedOn(db, body) {
  return withSwitchOn(db, "publishedFeedEnabled", "feed switch", body);
}

/** Turns a `system/config` switch on in staging for [body], then puts it back. */
async function withSwitchOn(db, name, label, body) {
  if (db.projectId !== STAGING_PROJECT) {
    throw new Error(`REFUSED: the ${label} is only changed in ${STAGING_PROJECT}, not in ${db.projectId}`);
  }
  const { FieldValue } = require("firebase-admin/firestore");
  const config = db.doc("system/config");
  const snap = await config.get();
  if (!snap.exists) throw new Error("system/config is missing in staging");
  const before = snap.data()[name];
  try {
    await config.update({ [name]: true });
    return { before, result: await body() };
  } finally {
    await config.update({ [name]: before === undefined ? FieldValue.delete() : before });
  }
}

/**
 * BUT-681: the deployed page behind an open recipe link, asked for as a
 * stranger's browser does: the recipe, its photo made small by the deployed
 * image library, the clean address, and nothing once the owner has closed it.
 * The page keeps the switch for a minute, hence the wait for the first answer.
 */
async function journeyRecipeLinkPage({ db, storage, uid, fetchFn, links, pollMs, maxPolls }) {
  const name = "recipe-link-page";
  const problems = [];
  const base = `https://europe-west1-${STAGING_PROJECT}.cloudfunctions.net/recipePage`;
  const visit = (path) => fetchFn(`${base}${path}`, { redirect: "manual" });
  const profile = db.collection("public_profiles").doc(uid);
  const file = storage.bucket(STORAGE_BUCKET).file(`users/${uid}/recipes/e2e.png`);
  let code;
  try {
    await file.save(Buffer.from(PIXEL_PNG, "base64"), { contentType: "image/png", resumable: false });
    await profile.set({ displayName: "e2e-secret-name" });
    await db.collection("users").doc(uid).set({ createdAt: new Date() });
    const url = `https://firebasestorage.googleapis.com/v0/b/${STORAGE_BUCKET}/o/${encodeURIComponent(file.name)}?alt=media&token=x`;
    await db.collection("users").doc(uid).collection("recipes").doc("r1").set({
      type: 0,
      socialData: null,
      core: { title: "E2E <b>bullar</b>", ingredients: ["5 dl mjöl"], instructions: ["Baka"], portions: 4, imageUrls: [url] },
    });
    await withSwitchOn(db, "recipeLinksEnabled", "recipe link switch", async () => {
      const opened = await links.open(db, uid, "r1", null);
      code = opened.code;
      if (!code) throw new Error(`the link was refused: ${opened.refusal}`);
      let page = await visit(`/r/${code}`);
      for (let i = 0; page.status !== 200 && i < maxPolls; i++) {
        await new Promise((r) => setTimeout(r, pollMs));
        page = await visit(`/r/${code}`);
      }
      const html = await page.text();
      if (page.status !== 200) problems.push(`the page answered ${page.status}`);
      if (!html.includes("E2E &lt;b&gt;bullar&lt;/b&gt;")) problems.push("the title is missing or not escaped");
      if (html.includes(uid) || html.includes("e2e-secret-name")) problems.push("the page names the owner");
      const photo = await visit(`/r/${code}/bild`);
      if (photo.status !== 200 || photo.headers.get("content-type") !== "image/jpeg") {
        problems.push(`the photo answered ${photo.status} ${photo.headers.get("content-type")}`);
      }
      const tracked = await visit(`/r/${code}?fbclid=x`);
      if (tracked.status !== 302 || !(tracked.headers.get("location") || "").endsWith(`/r/${code}`)) {
        problems.push(`an address with a query answered ${tracked.status}`);
      }
      await links.close(db, uid, "r1");
      const closed = await visit(`/r/${code}`);
      const unknown = await visit(`/r/${"x".repeat(22)}`);
      if (closed.status !== 404 || unknown.status !== 404 || (await closed.text()) !== (await unknown.text())) {
        problems.push(`closed answered ${closed.status}, a made-up code ${unknown.status}, or their pages differ`);
      }
    });
  } finally {
    if (code) await db.collection("recipe_links").doc(code).delete().catch(() => {});
    await profile.delete().catch(() => {});
    await file.delete().catch(() => {});
  }
  return { name, ok: problems.length === 0, detail: problems.join("; ") || "shown, photo shrunk, cleaned address, closed" };
}

/**
 * BUT-2525: a recipe put on the profile gets its copy and one row in the
 * friends' feed, a copy someone saved from it is counted for the owner, and all
 * three go again. Publishing counts through a collection-group query, whose
 * index the emulator does not ask for. Only the publishing itself runs with the
 * feed switch on, so the row is taken away with the switch as staging had it.
 */
async function journeyPublishedRecipe({ db, auth, owner, saver, pollMs, maxPolls, readLogs }) {
  const name = "published-recipe";
  const since = new Date();
  const profile = db.collection("public_profiles").doc(owner.uid);
  const recipe = db.doc(`users/${owner.uid}/recipes/e2e-published`);
  const copy = db.doc(`users/${owner.uid}/public_recipes/e2e-published`);
  const saves = db.doc(`users/${owner.uid}/public_recipe_stats/saves`);
  const saved = db.doc(`users/${saver.uid}/recipes/e2e-saved`);
  const rows = db.collection("activity_events").where("actorId", "==", owner.uid);
  const until = async (done) => {
    for (let i = 0; i < maxPolls; i++) {
      if (await done()) return true;
      await sleep(pollMs);
    }
    return false;
  };
  const count = async () => ((await saves.get()).data() || {})["e2e-published"];
  const red = async (detail) => ({
    name, ok: false,
    detail: `${detail}; trigger log: ${readLogs ? await readLogs("syncpublicrecipe", since) : "not read"}`,
  });
  try {
    for (const u of [owner, saver]) {
      await auth.setCustomUserClaims(u.uid, { ageCompliant: true });
      await db.collection("users").doc(u.uid).set({ e2e: true, isMinor: false, createdAt: new Date() });
    }
    await profile.set({ userId: owner.uid, displayName: "E2E", publicRecipeCount: 0, isSearchable: false, e2e: true });

    const core = { title: "E2E Bullar", ingredients: ["2 dl mjöl"], instructions: ["Baka."], showOnProfile: true };
    const { before, result: written } = await withPublishedFeedOn(db, async () => {
      await recipe.set({ type: 0, createdBy: owner.uid, core, e2e: true });
      return (await until(() => exists(copy))) ? (await rows.get()).size : null;
    });
    if (written === null) return red("the recipe never reached the profile");
    if (written !== 1) return red(`${written} feed rows with the switch on, expected 1`);
    if (!(await copy.get()).data().publishedAt) return red("the profile copy has no publishedAt");

    await saved.set({
      type: 0, createdBy: saver.uid, core: { title: "E2E Bullar" }, e2e: true,
      copiedFromUserId: owner.uid, copiedFromRecipeId: "e2e-published",
    });
    if (!(await until(async () => (await count()) === 1))) return red(`the saved copy was not counted (${await count()})`);
    await saved.delete();
    if (!(await until(async () => (await count()) === undefined))) return red(`the deleted copy is still counted (${await count()})`);

    await recipe.update({ "core.showOnProfile": false });
    if (!(await until(async () => !(await exists(copy))))) return red("the recipe stayed on the profile");
    if ((await rows.get()).size !== 0) return red("the feed row outlived its recipe");
    const was = before === undefined ? "missing" : JSON.stringify(before);
    return {
      name, ok: true,
      detail: `feed switch on for the publishing (before and after: ${was}): on the profile with one feed row, one save counted and taken back, profile copy and feed row gone again`,
    };
  } finally {
    await profile.delete().catch(() => {});
    for (const row of (await rows.get()).docs) await row.ref.delete().catch(() => {});
  }
}

/**
 * BUT-2483: what the app did not recognise is counted from the one who lets it be
 * and not from the one who turned it off, and a correction is stored without a sender.
 * The deployed callables ask for App Check, which this identity cannot get, so they
 * are only probed for a refusal; the counting itself runs here from the same code.
 */
async function journeyFoodCounting({ db, auth, runId, sender, refuser, food, fetchFn, pollMs, maxPolls }) {
  const name = "food-counting";
  const red = (detail) => ({ name, ok: false, detail });
  // Letters only: a name with digits is a whole row to the server, and not counted.
  const word = `provvara${runId.replace(/[0-9]/g, (d) => "abcdefghij"[d])}`;
  const foods = { sent: `${word}ja`, refused: `${word}nej` };
  const stats = db.collection("analytics").doc("ingredients");
  const tally = (food) => stats.collection("unmatched").doc(food);
  const correction = { name: foods.sent, kind: "allergen", target: "gluten", direction: "unknown->contains" };
  const stored = stats.collection("food_corrections").doc(food.correctionId(correction));
  const config = db.collection("system").doc("config");
  const wasOn = ((await config.get()).data() || {}).foodCorrectionsEnabled === true;
  const submit = (uid) => food.submit(
    { auth: { uid, token: { ageCompliant: true } }, data: correction },
    { db, now: new Date(), rateLimit: async () => {}, mayCollect: (id) => food.mayCollectFrom(db, id) },
  );
  try {
    for (const callable of ["submitFoodCorrection", "resolveFoodCorrection"]) {
      const res = await fetchFn(`https://europe-west1-${STAGING_PROJECT}.cloudfunctions.net/${callable}`,
        { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ data: {} }) });
      if (res.status !== 401) return red(`${callable} answered ${res.status} to a caller without a session, not 401`);
    }
    for (const u of [sender, refuser]) {
      await auth.setCustomUserClaims(u.uid, { ageCompliant: true });
      await db.collection("users").doc(u.uid).set({ e2e: true, isMinor: false, createdAt: new Date() });
    }
    await db.collection("users").doc(refuser.uid).collection("settings").doc("preferences").set({ shareFoodCorrections: false });
    if (wasOn) await config.update({ foodCorrectionsEnabled: false });
    if ((await submit(sender.uid)).counted) return red("a correction was counted with the switch off");
    await config.update({ foodCorrectionsEnabled: true });

    const recipe = (uid, unknown) => db.collection("users").doc(uid).collection("recipes").doc("e2e-unknown").set({
      type: 0, createdBy: uid, e2e: true,
      core: { title: "E2E", ingredients: [unknown], instructions: ["Baka."], tagResult: { generatorVersion: "e2e", unknownIngredients: [unknown] } },
    });
    await recipe(refuser.uid, foods.refused);
    await recipe(sender.uid, foods.sent);
    let polls = 0;
    while (!(await exists(tally(foods.sent)))) {
      if (++polls >= maxPolls) return red("the unknown name was never counted");
      await sleep(pollMs);
    }
    // The refuser's recipe was written first; a little longer covers a slower run of it.
    for (let i = 0; i < 5; i++) await sleep(pollMs);
    if (await exists(tally(foods.refused))) return red("a name was counted from someone who had turned it off");
    const row = Object.keys((await tally(foods.sent).get()).data()).sort().join();
    if (row !== "count,firstSeenDay,lastSeenDay,name") return red(`the counted name holds ${row}`);

    for (let i = 0; i < 2; i++) if (!(await submit(sender.uid)).counted) return red("a correction was not counted");
    if ((await submit(refuser.uid)).counted) return red("a correction was counted from someone who had turned it off");
    const kept = (await stored.get()).data() || {};
    if (kept.count !== 2) return red(`the correction was counted ${kept.count} times, not 2`);
    const keys = Object.keys(kept).sort().join();
    if (keys !== "count,direction,firstSeenDay,kind,lastSeenDay,name,target") return red(`the correction holds ${keys}`);
    return { name, ok: true, detail: "counted without a sender, nothing with the switch or the choice off" };
  } finally {
    await config.update({ foodCorrectionsEnabled: wasOn }).catch(() => {});
    for (const doc of [tally(foods.sent), tally(foods.refused), stored]) await doc.delete().catch(() => {});
  }
}

async function withSyntheticAccount({ auth, db, runId, suffix }, body) {
  const email = syntheticEmail(`${runId}-${suffix}`);
  const user = await auth.createUser({ email, emailVerified: true, disabled: false });
  try {
    return await body(user.uid, email);
  } finally {
    await auth.deleteUser(user.uid).catch(() => {});
    await db.recursiveDelete(db.collection("users").doc(user.uid)).catch(() => {});
    await db.collection("account_deletion_requests").doc(user.uid).delete().catch(() => {});
    await db.collection("system_rate_limits").doc(`${user.uid}_signInPass`).delete().catch(() => {});
  }
}

async function runJourneys({ db, auth, storage, runId, injectFailure, deletion, erasure, sessions, teen }) {
  const results = [];
  const run = async (suffix, journey) => {
    try {
      results.push(await withSyntheticAccount({ auth, db, runId, suffix }, journey));
    } catch (err) {
      results.push({ name: suffix, ok: false, detail: `threw: ${err.message}` });
    }
  };
  await run("deletion-grace", (uid) =>
    journeyDeletionGrace({
      db,
      auth,
      uid,
      schedule: deletion.schedule,
      cancel: deletion.cancel,
      requestsCollection: deletion.requestsCollection,
      claim: deletion.claim,
    }),
  );
  await run("erasure", (uid, email) =>
    journeyErasure({ db, auth, storage, uid, email, erase: erasure.erase }),
  );
  if (teen) await run("teen-profile", (uid) => journeyTeenProfile({ db, uid, ...teen }));
  if (sessions) {
    await run("revoke-other-sessions", (uid, email) =>
      journeyRevokeOtherSessions({ db, auth, uid, email, revoke: sessions.revoke, fetchFn: sessions.fetchFn, pauseMs: sessions.pauseMs, apiKey: sessions.apiKey }),
    );
    if (sessions.writePass) {
      await run("unverified-reauth", (uid, email) =>
        journeyUnverifiedReauth({ db, auth, uid, email, runId, writePass: sessions.writePass, deletionClaim: deletion.claim, fetchFn: sessions.fetchFn, pauseMs: sessions.pauseMs, apiKey: sessions.apiKey }),
      );
    }
  }
  if (sessions) {
    try {
      results.push(await withSyntheticAccount({ auth, db, runId, suffix: "hh-owner" }, (ownerUid, ownerEmail) =>
        withSyntheticAccount({ auth, db, runId, suffix: "hh-member" }, (memberUid, memberEmail) =>
          journeyHouseholdRecipeGrant({
            db, auth, runId,
            owner: { uid: ownerUid, email: ownerEmail },
            member: { uid: memberUid, email: memberEmail },
            fetchFn: sessions.fetchFn, apiKey: sessions.apiKey,
            pollMs: 2000, maxPolls: 45,
            readLogs: sessions.readLogs,
          }))));
    } catch (err) {
      results.push({ name: "household-recipe-grant", ok: false, detail: `threw: ${err.message}` });
    }
  }
  if (sessions) {
    const pair = async (name, a, b, journey) => {
      try {
        results.push(await withSyntheticAccount({ auth, db, runId, suffix: a }, (uidA, emailA) =>
          withSyntheticAccount({ auth, db, runId, suffix: b }, (uidB, emailB) =>
            journey({ uid: uidA, email: emailA }, { uid: uidB, email: emailB }))));
      } catch (err) {
        results.push({ name, ok: false, detail: `threw: ${err.message}` });
      }
    };
    const common = { db, auth, runId, fetchFn: sessions.fetchFn, apiKey: sessions.apiKey, pollMs: sessions.pollMs ?? 2000, maxPolls: 45, readLogs: sessions.readLogs };
    await pair("report-close-moderator", "mod", "mod-reporter", (moderator, reporter) =>
      journeyReportCloseModerator({ ...common, moderator, reporter }));
    if (sessions.reopen) {
      await pair("closed-report-expiry", "exp-mod", "exp-reporter", (moderator, reporter) =>
        journeyClosedReportExpiry({ ...common, moderator, reporter, reopen: sessions.reopen }));
    }
    await pair("menu-forged-creator", "menu-sharer", "menu-named", (sharer, named) =>
      journeyMenuForgedCreator({ ...common, sharer, named }));
    await pair("last-adult-leaves", "la-adult", "la-teen", (adult, teen) =>
      journeyLastAdultLeaves({ ...common, adult, teen }));
    await pair("published-recipe", "pub-owner", "pub-saver", (owner, saver) =>
      journeyPublishedRecipe({ ...common, owner, saver }));
    if (sessions.food) {
      await pair("food-counting", "food-sender", "food-refuser", (sender, refuser) =>
        journeyFoodCounting({ ...common, sender, refuser, food: sessions.food }));
    }
  }
  if (sessions?.links) {
    await run("recipe-link-page", (uid) =>
      journeyRecipeLinkPage({ db, storage, uid, fetchFn: sessions.fetchFn, links: sessions.links, pollMs: 5000, maxPolls: 15 }));
  }
  if (injectFailure) {
    results.push({ name: "injected-failure", ok: false, detail: "requested with --inject-failure" });
  }
  return results;
}

async function main() {
  const { injectFailure } = parseArgs(process.argv.slice(2));
  const emulators = EMULATOR_HOST_VARS.filter((n) => process.env[n]);
  if (emulators.length > 0) {
    throw new Error(`REFUSED: ${emulators.join(", ")} is set; the journeys would hit an emulator, not staging.`);
  }
  const { requireProject } = require("../lib/admin/require-project");
  const project = requireProject({ allowed: [STAGING_PROJECT] });

  const { initializeApp, applicationDefault } = require("firebase-admin/app");
  const { getAuth } = require("firebase-admin/auth");
  const { getFirestore } = require("firebase-admin/firestore");
  const { getStorage } = require("firebase-admin/storage");
  initializeApp({ projectId: project, storageBucket: STORAGE_BUCKET });
  const sched = require("../lib/account/account-deletion-schedule");
  const del = require("../lib/account/request-account-deletion");
  const { Collections } = require("../lib/shared/collections");

  const db = getFirestore();
  const auth = getAuth();
  const { runVerifySignupAgeWithDeps } = require("../lib/account/verify-signup-age");
  const { runReleaseGrownUpMinors } = require("../lib/account/release-grown-up-minors");

  const results = await runJourneys({
    db,
    auth,
    storage: getStorage(),
    runId: `${Date.now().toString(36)}`,
    injectFailure,
    deletion: {
      schedule: sched.scheduleAccountDeletionWithDeps,
      cancel: sched.cancelAccountDeletionWithDeps,
      requestsCollection: Collections.accountDeletionRequests,
      claim: sched.DELETION_CLAIM,
    },
    erasure: { erase: del.runAccountDeletionWithDeps },
    teen: {
      verifyAge: (uid, birthYear) => runVerifySignupAgeWithDeps({ db, auth }, uid, birthYear, { guest: false }),
      releaseGrownUps: () => runReleaseGrownUpMinors(db),
      hashUid: require("../lib/shared/hash-uid").hashUid,
    },
    sessions: {
      revoke: require("../lib/account/revoke-other-sessions").runRevokeOtherSessions,
      writePass: require("../lib/account/sign-in-pass").writeSignInPass,
      reopen: require("../lib/moderation/reopen-report").runReopenReportWithDb,
      links: {
        open: require("../lib/recipes/recipe-link-store").openRecipeLink,
        close: require("../lib/recipes/recipe-link-store").closeOwnRecipeLink,
      },
      food: {
        submit: require("../lib/analytics/food-corrections").handleSubmit,
        correctionId: require("../lib/analytics/food-corrections").correctionId,
        mayCollectFrom: require("../lib/analytics/food-correction-gate").mayCollectFrom,
      },
      fetchFn: fetch,
      apiKey: stagingWebApiKey(),
      pauseMs: 1500,
      readLogs: (service, since) =>
        readFunctionLogs(fetch, async () => (await applicationDefault().getAccessToken()).access_token, service, since),
    },
  });

  for (const r of results) console.log(`${r.ok ? "PASS" : "FAIL"} ${r.name}: ${r.detail}`);
  const failed = results.filter((r) => !r.ok);
  console.log(`${results.length - failed.length}/${results.length} journeys passed`);
  process.exit(failed.length ? 1 : 0);
}

if (require.main === module) {
  main().catch((err) => {
    console.error(err.message);
    process.exit(1);
  });
}

module.exports = { runJourneys, journeyDeletionGrace, journeyErasure, journeyRevokeOtherSessions, journeyUnverifiedReauth, journeyHouseholdRecipeGrant, journeyReportCloseModerator, journeyClosedReportExpiry, journeyMenuForgedCreator, journeyLastAdultLeaves, journeyPublishedRecipe, journeyRecipeLinkPage, journeyFoodCounting, journeyTeenProfile, isoWeekKey, restValue, syntheticEmail, parseArgs };
