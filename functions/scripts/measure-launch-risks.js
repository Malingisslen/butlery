/**
 * BUT-2278: read-only count of minor public profiles that are searchable.
 * BUT-2260: read-only count of documents left in `globalRecipeCache`, the
 * collection BUT-2244 stopped using.
 * BUT-2213: read-only count of `realtime_recipes` documents and of the
 * `presence` rows under them, before the code that erases and exports them is
 * removed.
 * BUT-2332: read-only count of groups whose `ownerId` names a different account
 * than the one they are stored under, which only the retired
 * `transferOwnership` could leave behind.
 * BUT-2764: read-only count of households that hold a child's diner profile and
 * have no adult member, which the weekly family sweep would delete.
 *
 * Prints counts only, never a uid, so the job log can be read by anyone with
 * access to the repository. Writes nothing.
 *
 * A minor who opted in through `setProfileSearchability` leaves the same
 * `isSearchable: true` as a profile left over from before BUT-1626, so this
 * count is an upper bound on the leftovers.
 *
 * Usage (from functions/):
 *   GOOGLE_APPLICATION_CREDENTIALS=<service-account.json> \
 *     node scripts/measure-launch-risks.js --project <id>
 */

const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { requireProject } = require("../lib/admin/require-project");
const {
  currentUtcYear,
  isAdultProfile,
} = require("../lib/account/cascade/household-successor");
const {
  isChildProfile,
  isKnownMinor,
} = require("../lib/family/children-without-adult");

initializeApp({ projectId: requireProject() });
const db = getFirestore();

const GET_ALL_CHUNK = 100;

async function main() {
  const searchable = await db
    .collection("public_profiles")
    .where("isSearchable", "==", true)
    .select()
    .get();

  const ids = searchable.docs.map((d) => d.id);
  let minors = 0;
  let missingUserDoc = 0;
  for (let i = 0; i < ids.length; i += GET_ALL_CHUNK) {
    const refs = ids
      .slice(i, i + GET_ALL_CHUNK)
      .map((id) => db.collection("users").doc(id));
    const snaps = await db.getAll(...refs, { fieldMask: ["isMinor"] });
    for (const snap of snaps) {
      if (!snap.exists) {
        missingUserDoc++;
      } else if (snap.get("isMinor") === true) {
        minors++;
      }
    }
  }

  console.log(`searchable_public_profiles=${ids.length}`);
  console.log(`searchable_minor_profiles=${minors}`);
  console.log(`searchable_profiles_without_user_doc=${missingUserDoc}`);

  const cache = await db.collection("globalRecipeCache").count().get();
  console.log(`global_recipe_cache_docs=${cache.data().count}`);

  const realtimeRecipes = await db.collection("realtime_recipes").count().get();
  console.log(`realtime_recipes_docs=${realtimeRecipes.data().count}`);

  // `presence` is also the name of a subcollection elsewhere, so only rows
  // whose grandparent collection is `realtime_recipes` are counted. A row can
  // outlive its parent document, which is why this does not walk the parents.
  const presence = await db.collectionGroup("presence").select().get();
  const recipePresence = presence.docs.filter(
    (d) => d.ref.parent.parent?.parent.id === "realtime_recipes",
  ).length;
  console.log(`realtime_recipes_presence_rows=${recipePresence}`);

  // Only the live `users/{uid}/friend_categories` spelling; `handOverGroup`
  // refuses a group whose `ownerId` is not the account it is stored under.
  const groups = await db.collectionGroup("friend_categories").select("ownerId").get();
  let userGroups = 0;
  let ownerMismatch = 0;
  let ownerMissing = 0;
  for (const doc of groups.docs) {
    const account = doc.ref.parent.parent;
    if (account?.parent.id !== "users") continue;
    userGroups++;
    const ownerId = doc.get("ownerId");
    if (typeof ownerId !== "string" || ownerId === "") {
      ownerMissing++;
    } else if (ownerId !== account.id) {
      ownerMismatch++;
    }
  }
  console.log(`friend_categories_docs=${userGroups}`);
  console.log(`friend_categories_owner_mismatch=${ownerMismatch}`);
  console.log(`friend_categories_owner_missing=${ownerMissing}`);

  const diners = await db.collection("diner_profiles").select("householdId", "ageBand").get();
  const children = diners.docs.filter((d) => isChildProfile(d.data()));
  const byHousehold = new Map();
  for (const doc of children) {
    const hid = doc.get("householdId");
    if (typeof hid === "string" && hid !== "") {
      byHousehold.set(hid, (byHousehold.get(hid) ?? 0) + 1);
    }
  }
  const year = currentUtcYear();
  let minorsOnly = 0;
  let minorsOnlyProfiles = 0;
  let unknownAge = 0;
  let noHousehold = 0;
  for (const [hid, count] of byHousehold) {
    const household = await db.collection("households").doc(hid).get();
    if (!household.exists) {
      noHousehold++;
      continue;
    }
    const ids = [...new Set([
      ...(household.get("memberUserIds") ?? []),
      ...(household.get("members") ?? []).map((m) => m?.userId),
    ])].filter((id) => typeof id === "string" && id !== "");
    const users = ids.length === 0 ? [] :
      (await db.getAll(...ids.map((id) => db.collection("users").doc(id)),
        { fieldMask: ["birthYear", "isMinor"] })).map((u) => u.data());
    if (users.some((u) => isAdultProfile(u, year))) continue;
    if (users.length > 0 && users.every((u) => isKnownMinor(u, year))) {
      minorsOnly++;
      minorsOnlyProfiles += count;
    } else {
      unknownAge++;
    }
  }
  console.log(`child_diner_profiles=${children.length}`);
  console.log(`child_profile_households=${byHousehold.size}`);
  console.log(`child_profile_households_minors_only=${minorsOnly}`);
  console.log(`child_profiles_in_minors_only_households=${minorsOnlyProfiles}`);
  console.log(`child_profile_households_no_adult_age_unknown=${unknownAge}`);
  console.log(`child_profile_households_missing=${noHousehold}`);
}

main().catch((err) => {
  console.error(`measure-launch-risks failed: ${err.code || err.name}`);
  process.exit(1);
});
