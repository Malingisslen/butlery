/**
 * BUT-2651: emulator-backed tests for `reconcileMemberRecipe`, the transaction
 * that keeps the members' copy of a recipe in step with it.
 *
 * Prerequisite: Firestore emulator running (127.0.0.1:8080).
 * Run: npx ts-node src/__tests__/sync-member-recipe.integration.test.ts
 */

const PROJECT_ID = "butlery-sync-member-recipe-integration";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { DocumentData, FieldValue, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) {
  initializeApp({ projectId: PROJECT_ID });
}
const db = getFirestore();

import { scrubMemberRecipeCopies } from "../account/account-deletion-cascade";
import { backfillMemberRecipes } from "../recipes/backfill-member-recipes";
import { reconcileMemberRecipe } from "../recipes/sync-member-recipe";
import { syncPublicRecipe } from "../recipes/sync-public-recipe";

const RUN = Date.now().toString(36);
let seq = 0;
let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || detail === undefined ? "" : ` — ${JSON.stringify(detail)}`}`);
}

async function shared(): Promise<{ uid: string; recipe: FirebaseFirestore.DocumentReference; copy: FirebaseFirestore.DocumentReference }> {
  const uid = `smr${RUN}u${seq++}`;
  const recipe = db.doc(`users/${uid}/recipes/r1`);
  await recipe.set({
    type: 1,
    core: { id: "r1", title: "Lasagne", rating: 2, heirloom: { note: "Mormors" }, thumbnailUrl: "a" },
    socialData: { ownerId: uid, memberPermissions: { [uid]: 2, [`m${uid}`]: 1, [`n${uid}`]: 0 }, grants: {} },
  });
  return { uid, recipe, copy: db.doc(`users/${uid}/member_recipes/r1`) };
}

async function main(): Promise<void> {
  {
    const { uid, recipe, copy } = await shared();
    await reconcileMemberRecipe(db, uid, "r1");
    let data = (await copy.get()).data() as DocumentData;
    check("sharing writes the copy without the private fields",
      data.core.title === "Lasagne" && !("rating" in data.core) && !("heirloom" in data.core), data);

    await recipe.update({ "core.title": "Lasagne al forno", "core.thumbnailUrl": FieldValue.delete() });
    await reconcileMemberRecipe(db, uid, "r1");
    data = (await copy.get()).data() as DocumentData;
    check("an edit follows, and a removed field goes",
      data.core.title === "Lasagne al forno" && !("thumbnailUrl" in data.core), data);

    await recipe.update({ [`socialData.memberPermissions.n${uid}`]: FieldValue.delete() });
    await reconcileMemberRecipe(db, uid, "r1");
    data = (await copy.get()).data() as DocumentData;
    check("a removed member leaves the copy",
      !(`n${uid}` in data.socialData.memberPermissions) && data.socialData.memberPermissions[`m${uid}`] === 1, data);

    // Two events delivered late and out of order: each reads the recipe as it is.
    await recipe.update({ socialData: null });
    await Promise.all([reconcileMemberRecipe(db, uid, "r1"), reconcileMemberRecipe(db, uid, "r1")]);
    check("unsharing removes the copy, a repeated delivery too", !(await copy.get()).exists);
  }
  {
    const { uid, recipe, copy } = await shared();
    await reconcileMemberRecipe(db, uid, "r1");
    const stored = (await recipe.get()).data() as DocumentData;
    await recipe.delete();
    await reconcileMemberRecipe(db, uid, "r1");
    check("deleting the recipe removes the copy", !(await copy.get()).exists);
    await recipe.set(stored);
    await reconcileMemberRecipe(db, uid, "r1");
    check("a recipe restored from the trash gets it back", (await copy.get()).exists);

    await db.doc(`erasures_in_progress/${uid}`).set({ startedAtMs: Date.now() });
    await reconcileMemberRecipe(db, uid, "r1");
    check("while the owner's account is erased no copy is left or made", !(await copy.get()).exists);
  }
  {
    const { uid, copy } = await shared();
    await reconcileMemberRecipe(db, uid, "r1");
    const ok = await scrubMemberRecipeCopies(db, `m${uid}`);
    const members = (await copy.get()).get("socialData.memberPermissions");
    check("an erased member leaves the copy without the trigger",
      ok && !(`m${uid}` in members) && members[`n${uid}`] === 0, members);
  }
  {
    const { uid, recipe, copy } = await shared();
    const after = await recipe.get();
    const before = await db.doc(`users/${uid}/recipes/none`).get();
    await syncPublicRecipe.run({
      params: { uid, recipeId: "r1" },
      data: { before, after },
    } as unknown as Parameters<typeof syncPublicRecipe.run>[0]);
    check("the deployed trigger writes the copy", (await copy.get()).exists);
  }
  {
    // Alone in the database, since the job walks every recipe there is.
    await fetch(
      `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`,
      { method: "DELETE" },
    );
    const untouched = await shared();
    const stale = await shared();
    const kept = await shared();
    await reconcileMemberRecipe(db, stale.uid, "r1");
    await stale.recipe.update({ "core.title": "Ny" });
    await reconcileMemberRecipe(db, kept.uid, "r1");
    const keptAt = (await kept.copy.get()).updateTime;
    const erasing = await shared();
    await db.doc(`erasures_in_progress/${erasing.uid}`).set({ startedAtMs: Date.now() });
    await db.doc(`users/${untouched.uid}/recipes/own`).set({ core: { id: "own", title: "Egen" }, socialData: null });
    await db.doc(`elsewhere/x/recipes/r1`).set((await untouched.recipe.get()).data() as DocumentData);
    const before = await untouched.recipe.get();

    const dry = await backfillMemberRecipes(db, { apply: false, pageSize: 2 });
    check("a dry run counts across pages and writes nothing",
      dry.recipes === 5 && dry.shared === 4 && dry.missing === 2 && dry.stale === 1 &&
        dry.written === 0 && !(await untouched.copy.get()).exists, dry);

    const done = await backfillMemberRecipes(db, { apply: true, pageSize: 2 });
    const copy = (await untouched.copy.get()).data() as DocumentData;
    check("the missing and the stale copy are written, and none for an owner under erasure",
      done.written === 2 && done.dropped === 1 && done.failed === 0 &&
        copy.core.title === "Lasagne" && !("rating" in copy.core) &&
        (await stale.copy.get()).get("core.title") === "Ny" && !(await erasing.copy.get()).exists, done);
    check("neither the recipe nor a copy already right is written",
      (await untouched.recipe.get()).updateTime!.isEqual(before.updateTime!) &&
        (await kept.copy.get()).updateTime!.isEqual(keptAt!));
    await db.doc(`erasures_in_progress/${erasing.uid}`).delete();
    await erasing.recipe.delete();
    const again = await backfillMemberRecipes(db, { apply: false });
    check("run again it has nothing left to write", again.missing === 0 && again.stale === 0, again);
  }
  console.log(`\n${run - failed}/${run} passed`);
  process.exit(failed > 0 ? 1 : 0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
