/**
 * BUT-2574: read-only counts of what production's moderation triggers were
 * given while `isPersonAuth` refused `api_key`.
 *
 * - `moderation_decision` log lines in the last 30 days, by `auth_type`.
 * - `moderation_decisions` records, and how many name no moderator.
 * - Dish names in shared menus that name someone other than the sharer, and
 *   how many of those no recipe of the named person backs (same creator and
 *   title), which the check may have let through unchecked.
 *
 * - BUT-2566: closed reports without `expireAt` (misattribution aside), and
 *   open or misattribution ones with it, which the TTL would delete.
 *
 * Prints counts only, never a uid, document id or log text. Writes nothing.
 *
 * Usage (from functions/):
 *   GOOGLE_APPLICATION_CREDENTIALS=<service-account.json> \
 *     node scripts/measure-moderation-auth.js --project <id>
 */

const { initializeApp, applicationDefault } = require("firebase-admin/app");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");
const { requireProject } = require("../lib/admin/require-project");

const project = requireProject();
initializeApp({ projectId: project });
const db = getFirestore();

async function decisionLogsByAuthType() {
  const since = new Date(Date.now() - 30 * 86400000).toISOString();
  const token = (await applicationDefault().getAccessToken()).access_token;
  const counts = {};
  let pageToken;
  let pages = 0;
  do {
    const res = await fetch("https://logging.googleapis.com/v2/entries:list", {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify({
        resourceNames: [`projects/${project}`],
        filter: `jsonPayload.message="moderation_decision" AND timestamp>="${since}"`,
        pageSize: 1000,
        pageToken,
      }),
    });
    const body = await res.json();
    if (!res.ok) {
      console.log(`moderation_decision_logs=unreadable_http_${res.status}`);
      return;
    }
    for (const e of body.entries || []) {
      const t = (e.jsonPayload || {}).auth_type;
      const key = typeof t === "string" ? t.replace(/[^a-z_]/g, "") : "missing";
      counts[key] = (counts[key] || 0) + 1;
    }
    pageToken = body.nextPageToken;
  } while (pageToken && ++pages < 20);
  if (pageToken) console.log("moderation_decision_logs_truncated=true");
  const entries = Object.entries(counts);
  console.log(`moderation_decision_logs_30d=${entries.reduce((n, [, c]) => n + c, 0)}`);
  for (const [k, c] of entries) console.log(`moderation_decision_logs_30d_auth_type_${k}=${c}`);
}

async function decisionRecords() {
  const all = (await db.collection("moderation_decisions").count().get()).data().count;
  const none = (await db.collection("moderation_decisions").where("moderatorId", "==", null).count().get()).data().count;
  console.log(`moderation_decisions=${all}`);
  console.log(`moderation_decisions_without_moderator=${none}`);
}

async function reportExpiry() {
  const reports = await db.collection("reports").select("status", "reason", "expireAt").get();
  const dated = (d) => d.get("expireAt") instanceof Timestamp;
  const expires = (d) => d.get("status") === "closed" && d.get("reason") !== "misattribution";
  const undated = reports.docs.filter((d) => expires(d) && !dated(d));
  const wronglyDated = reports.docs.filter((d) => !expires(d) && dated(d));
  console.log(`reports=${reports.size}`);
  console.log(`reports_closed_without_expiry=${undated.length}`);
  console.log(`reports_wrongly_with_expiry=${wronglyDated.length}`);
}

function core(recipe) {
  const c = recipe.core;
  return typeof c === "object" && c !== null && !Array.isArray(c) ? c : recipe;
}

async function foreignDishNames() {
  const menus = await db.collection("shared_content").where("contentType", "==", "menu").get();
  let foreign = 0;
  let unbacked = 0;
  let menusWithUnbacked = 0;
  for (const menu of menus.docs) {
    const sharer = menu.get("sharedByUserId");
    const snapshot = menu.get("menuSnapshot");
    const dishes = snapshot && typeof snapshot === "object"
      ? Object.values(snapshot).filter(Array.isArray).flat().filter((d) => d && typeof d === "object")
      : [];
    let here = 0;
    for (const dish of dishes) {
      if (typeof dish.createdBy !== "string" || dish.createdBy.length === 0 || dish.createdBy === sharer) continue;
      foreign++;
      const valid = /^[A-Za-z0-9_-]{1,128}$/;
      const recipe = valid.test(dish.createdBy) && typeof dish.id === "string" && valid.test(dish.id)
        ? (await db.collection("users").doc(dish.createdBy).collection("recipes").doc(dish.id).get()).data()
        : undefined;
      const c = recipe ? core(recipe) : undefined;
      if (!c || c.createdBy !== dish.createdBy || c.title !== dish.title) here++;
    }
    unbacked += here;
    if (here > 0) menusWithUnbacked++;
  }
  console.log(`shared_menus=${menus.size}`);
  console.log(`dish_names_not_the_sharer=${foreign}`);
  console.log(`dish_names_not_the_sharer_unbacked=${unbacked}`);
  console.log(`menus_with_unbacked_dish_names=${menusWithUnbacked}`);
}

(async () => {
  await decisionLogsByAuthType();
  await decisionRecords();
  await reportExpiry();
  await foreignDishNames();
})().catch((err) => {
  console.error(`measure-moderation-auth failed: ${err.code || err.name}`);
  process.exit(1);
});
