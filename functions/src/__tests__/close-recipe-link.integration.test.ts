/**
 * BUT-681: emulator-backed tests for a moderator closing one open recipe link,
 * and for the two ways back: the owner's appeal and reopening the case.
 *
 * Prerequisite: Firestore emulator running (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/close-recipe-link.integration.test.ts
 */

const PROJECT_ID = "butlery-close-recipe-link-integration";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { getApps, initializeApp } from "firebase-admin/app";
import { Timestamp, getFirestore } from "firebase-admin/firestore";
if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
const db = getFirestore();

import { onReportCreated } from "../feedback/on-report-created";
import { runAnswerAppealWithDb } from "../moderation/answer-appeal";
import { handleCloseReportedLink, linkCodeIn, runCloseReportedLinkWithDb } from "../moderation/close-recipe-link";
import { runGetMyContentDecisionsWithDb } from "../moderation/my-content-decisions";
import { runListClosedReportsWithDb } from "../moderation/list-closed-reports";
import { runReopenReportWithDb } from "../moderation/reopen-report";
import { recordDecision } from "../moderation/report-decision";
import { closeOwnRecipeLink, linkWorks, openRecipeLink, syncLinksWithOwner } from "../recipes/recipe-link-store";

const RUN = Date.now().toString(36);
const ADMIN = `cl${RUN}admin`;
let seq = 0;
let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${!ok && detail !== undefined ? ` — ${JSON.stringify(detail)}` : ""}`);
}

async function opened(): Promise<{ uid: string; code: string }> {
  const uid = `cl${RUN}u${seq++}`;
  await db.doc(`users/${uid}`).set({ createdAt: Timestamp.now() });
  await db.doc(`public_profiles/${uid}`).set({ displayName: "Anna" });
  await db.doc(`users/${uid}/recipes/r`).set({
    type: 0, core: { title: "Kanelbullar", createdBy: uid, ingredients: [], instructions: [] }, socialData: null,
  });
  const { code } = await openRecipeLink(db, uid, "r", null);
  return { uid, code: code! };
}
const linkOf = async (code: string) => (await db.doc(`recipe_links/${code}`).get()).data();
const rowOf = async (uid: string) => (await db.doc(`users/${uid}/recipe_links/r`).get()).data();
const strikesOf = async (uid: string) =>
  (await db.doc(`user_moderation/${uid}`).get()).get("totalReports") ?? 0;
const casesOf = async (uid: string) =>
  (await db.collection("reports").where("contentOwnerId", "==", uid).get()).docs;
const close = (code: string, reason: "spam" | "abuse" | null = "spam") =>
  runCloseReportedLinkWithDb(db, ADMIN, { code, reason });
async function errorOf(action: () => Promise<unknown>): Promise<string> {
  try {
    await action();
    return "none";
  } catch (err) {
    return (err as Error).message;
  }
}

async function input(): Promise<void> {
  const code = "Abcdefghij0123456789Zz";
  for (const text of [
    code, ` https://butlery.se/r/${code} `, `butlery.se/r/${code}/`, `http://www.butlery.se/r/${code}?a=1#b`,
  ]) {
    check(`reads the code in "${text}"`, linkCodeIn(text) === code);
  }
  for (const text of [
    "", "abc", `https://evil.example/r/${code}`, `https://butlery.se/s/${code}`, `https://butlery.se/r/${code}x`,
    `https://butlery.se.evil.example/r/${code}`, 7, null, "x".repeat(600),
  ]) {
    check(`finds no code in ${JSON.stringify(text)?.slice(0, 60)}`, linkCodeIn(text) === null);
  }

  let ran = 0;
  const deps = {
    rateLimit: async () => undefined,
    run: async () => {
      ran++;
      return { title: "", open: true, closed: true, notices: [] };
    },
    push: async () => undefined,
  };
  const ask = (auth: unknown, data: unknown) =>
    errorOf(() => handleCloseReportedLink({ auth, data } as never, deps));
  const admin = { uid: ADMIN, token: { admin: true } };
  check("signed out is refused", (await ask(undefined, { link: code })) !== "none");
  check("someone who is no moderator is refused",
    (await ask({ uid: "u", token: { admin: "true" } }, { link: code, reason: "spam" })) !== "none");
  check("a bad link is refused", (await ask(admin, { link: "x" })) === "invalid_link");
  check("a reason off the list is refused", (await ask(admin, { link: code, reason: "explicit_image" })) === "invalid_reason");
  check("nothing ran for any of them", ran === 0);
  check("a moderator gets through", (await ask(admin, { link: code })) === "none" && ran === 1);
}

async function closing(): Promise<void> {
  const { uid, code } = await opened();
  check("an unknown link", (await errorOf(() => close("Zzzzzzzzzzzzzzzzzzzzzz"))) === "no_link");

  const look = await close(code, null);
  check("looking says which recipe it is and changes nothing",
    look.title === "Kanelbullar" && look.open && !look.closed && linkWorks(await linkOf(code)) &&
      (await casesOf(uid)).length === 0, look);

  const marker = db.doc(`erasures_in_progress/${uid}`);
  await marker.set({ startedAtMs: Date.now() });
  check("a link whose owner is being erased is gone already", (await errorOf(() => close(code))) === "no_link" &&
    (await casesOf(uid)).length === 0 && (await strikesOf(uid)) === 0);
  await marker.delete();

  const linkDoc = db.doc(`recipe_links/${code}`);
  await linkDoc.update({ blockedBy: ["profile_hidden"] });
  check("a link stopped by something else does not read as open", !(await close(code, null)).open);
  await linkDoc.update({ blockedBy: [] });

  const done = await close(code);
  check("the link stops at once", done.closed && !linkWorks(await linkOf(code)));
  const [report] = await casesOf(uid);
  const decision = await db.doc(`moderation_decisions/${report.id}`).get();
  check("the case is closed, by nobody, about the recipe", report.get("status") === "closed" &&
    report.get("reporterId") === null && report.get("contentId") === "r", report.data());
  check("nothing on the case or the decision has the code",
    !JSON.stringify([report.data(), decision.data(), done.notices]).includes(code));
  check("the decision is recorded with its moderator", decision.get("decision") === "link_closed" &&
    decision.get("rule") === "spam" && decision.get("contentType") === "recipe_link" &&
    decision.get("motivation") === "link_closed_rules" && decision.get("moderatorId") === ADMIN, decision.data());
  check("the owner, and only the owner, is told",
    done.notices.length === 1 && done.notices[0].userId === uid, done.notices);
  check("it counts as one strike", (await strikesOf(uid)) === 1);
  await (onReportCreated as unknown as { run: (e: unknown) => Promise<unknown> })
    .run({ id: "e", params: { reportId: report.id }, data: report });
  check("the report trigger adds nothing", (await strikesOf(uid)) === 1);

  const again = await close(code, "abuse");
  check("closing it again makes no second case, strike or notice", again.closed && again.notices.length === 0 &&
    (await casesOf(uid)).length === 1 && (await strikesOf(uid)) === 1);
  check("the owner gets no new link", (await openRecipeLink(db, uid, "r", null)).refusal === "link-blocked");

  await db.doc(`moderation_decisions/${report.id}`).delete();
  await report.ref.update({ moderatorAction: "link_closed" });
  check("looking at a close that died halfway leaves it to be finished", !(await close(code, null)).closed &&
    !(await db.doc(`moderation_decisions/${report.id}`).get()).exists);
  check("a close that died halfway is finished by the next try", (await close(code)).notices.length === 1 &&
    (await db.doc(`moderation_decisions/${report.id}`).get()).get("decision") === "link_closed" &&
    (await strikesOf(uid)) === 1);
  check("looking at a finished close says it is closed", (await close(code, null)).closed);
}

async function appeal(): Promise<void> {
  const { uid, code } = await opened();
  await close(code);
  const [report] = await casesOf(uid);
  const { decisions } = await runGetMyContentDecisionsWithDb(db, uid);
  check("the owner sees the decision and may appeal", decisions.length === 1 &&
    decisions[0].decision === "link_closed" && decisions[0].appealable, decisions);

  const ref = db.doc(`moderation_appeals/${report.id}_owner`);
  const file = () => ref.set({
    reportId: report.id, role: "owner", appellantId: uid, status: "open", createdAt: Timestamp.now(), text: "Nej",
  });
  await file();
  await runAnswerAppealWithDb(db, ADMIN, { appealId: ref.id, outcome: "upheld" });
  check("an appeal turned down changes nothing", !linkWorks(await linkOf(code)));

  await db.doc(`public_profiles/${uid}`).update({ isHidden: true });
  await syncLinksWithOwner(db, uid);
  await file();
  const { effects } = await runAnswerAppealWithDb(db, ADMIN, { appealId: ref.id, outcome: "reversed" });
  check("an appeal that is granted lifts this stop and the strike", effects.linkReleased && effects.strikeRemoved &&
    (await strikesOf(uid)) === 0, effects);
  check("but not another stop", (await rowOf(uid))?.blockedBy.join() === "profile_hidden" && !linkWorks(await linkOf(code)));
  await db.doc(`public_profiles/${uid}`).update({ isHidden: false });
  await syncLinksWithOwner(db, uid);
  check("with both gone the link works again", linkWorks(await linkOf(code)) && !("caseId" in (await rowOf(uid))!));

  const shut = await opened();
  await close(shut.code);
  await closeOwnRecipeLink(db, shut.uid, "r");
  const [theirs] = await casesOf(shut.uid);
  const theirAppeal = db.doc(`moderation_appeals/${theirs.id}_owner`);
  await theirAppeal.set({ reportId: theirs.id, role: "owner", appellantId: shut.uid, status: "open" });
  await runAnswerAppealWithDb(db, ADMIN, { appealId: theirAppeal.id, outcome: "reversed" });
  check("a link its owner closed meanwhile stays closed", !linkWorks(await linkOf(shut.code)));
}

/** BUT-2731: the moderator is alerted at five strikes on this path too. */
async function threshold(): Promise<void> {
  const { uid, code } = await opened();
  const alert = () => db.doc(`system_events/moderation_threshold_${uid}`).get();
  await db.doc(`user_moderation/${uid}`).set({ totalReports: 3 });
  await close(code);
  check("four strikes alert nobody", (await strikesOf(uid)) === 4 && !(await alert()).exists);

  const [report] = await casesOf(uid);
  await runReopenReportWithDb(db, ADMIN, report.id);
  await decideAgain(report.id, null);
  await db.doc(`user_moderation/${uid}`).set({ totalReports: 4 });
  await close(code);
  const event = await alert();
  check("the fifth, from a closed link, is an alert", (await strikesOf(uid)) === 5 &&
    event.get("type") === "moderation_threshold_reached" && event.get("severity") === "critical" &&
    event.get("details.userId") === uid && event.get("details.totalReports") === 5, event.data());

  await event.ref.delete();
  await close(code);
  check("closing it again alerts nobody anew", !(await alert()).exists);
}

/** What the app's close writes on a reopened case, and the decision that follows. */
async function decideAgain(id: string, action: string | null): Promise<void> {
  const ref = db.doc(`reports/${id}`);
  await ref.update({ status: "closed", moderatorAction: action });
  await recordDecision(db, {
    reportId: id, report: (await ref.get()).data()!, decidedAt: new Date(), authType: "app_user", authId: ADMIN,
  });
}

async function reopening(): Promise<void> {
  const { uid, code } = await opened();
  await close(code);
  const [report] = await casesOf(uid);
  const listed = (await runListClosedReportsWithDb(db, ADMIN, null)).reports.find((r) => r.reportId === report.id);
  check("the list of closed cases offers to reopen it", listed?.reopenBlock === null && listed.moderator === "self", listed);

  await runReopenReportWithDb(db, ADMIN, report.id);
  check("reopening alone changes nothing for the link", !linkWorks(await linkOf(code)));
  check("pasting the link meanwhile decides nothing", (await close(code)).notices.length === 0 &&
    (await db.doc(`moderation_decisions/${report.id}`).get()).get("revision") === 0);
  await decideAgain(report.id, "link_closed");
  check("the same decision keeps it closed", !linkWorks(await linkOf(code)) && (await strikesOf(uid)) === 1);

  await runReopenReportWithDb(db, ADMIN, report.id);
  await decideAgain(report.id, null);
  check("a changed decision opens the link and takes the strike off",
    linkWorks(await linkOf(code)) && (await strikesOf(uid)) === 0);

  await close(code, "abuse");
  const cases = await casesOf(uid);
  check("the link can be closed again, as a new case", cases.length === 2 && !linkWorks(await linkOf(code)));
  await runReopenReportWithDb(db, ADMIN, report.id);
  await decideAgain(report.id, "link_closed");
  await runReopenReportWithDb(db, ADMIN, report.id);
  await decideAgain(report.id, null);
  check("an older case never releases what a newer one stopped", !linkWorks(await linkOf(code)));

  const erased = await db.collection("reports").add({
    reporterId: null, contentOwnerId: uid, contentType: "recipe", contentId: "r", status: "closed", reason: "spam",
  });
  await db.doc(`moderation_decisions/${erased.id}`).set({ decision: "no_action", revision: 0 });
  check("an ordinary case whose reporter is gone still cannot be reopened",
    (await errorOf(() => runReopenReportWithDb(db, ADMIN, erased.id))) === "reporter_erased");
}

async function main(): Promise<void> {
  await input();
  await closing();
  await appeal();
  await reopening();
  await threshold();
  console.log(`\n${run - failed}/${run} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
