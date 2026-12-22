/**
 * BUT-2600: emulator test for the weekly pass that clears `isMinor` for people
 * who have become adults (`account/release-grown-up-minors.ts`).
 *
 * Run: npm run test:integration:release-grown-up-minors
 */

import { requireEmulatorsOrSkip } from "./integration-gate";

const PROJECT_ID = "butlery-release-grown-up-minors-integration";

process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { getApps, initializeApp } from "firebase-admin/app";
import { Firestore, getFirestore } from "firebase-admin/firestore";

if (!getApps().length) initializeApp({ projectId: PROJECT_ID });

import { runReleaseGrownUpMinors } from "../account/release-grown-up-minors";

let failed = 0;
function check(name: string, ok: boolean): void {
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}`);
  if (!ok) failed++;
}

const YEAR = 2030;

async function seed(db: Firestore, uid: string, birthYear: number): Promise<void> {
  await db.doc(`users/${uid}`).set({ birthYear, isMinor: true, name: "kept" });
  await db.doc(`users/${uid}/settings/preferences`).set({ birthYear, isMinor: true, theme: "dark" });
  await db.doc(`public_profiles/${uid}`).set({ isSearchable: false });
}

async function main(): Promise<void> {
  await requireEmulatorsOrSkip(
    [{ name: "Firestore", hostPort: "127.0.0.1:8080" }],
    "bash .claude/hooks/ensure-firestore-emulator.sh",
  );
  const db = getFirestore();
  await db.recursiveDelete(db.collection("users"));

  await seed(db, "grown", YEAR - 19);
  await seed(db, "teen", YEAR - 17);
  await seed(db, "turns-18", YEAR - 18);
  await db.doc("users/no-settings").set({ birthYear: YEAR - 19, isMinor: true });

  const released = await runReleaseGrownUpMinors(db, YEAR);

  const grown = (await db.doc("users/grown").get()).data();
  const grownSettings = (await db.doc("users/grown/settings/preferences").get()).data();
  check("two accounts are released", released === 2);
  check("the adult is no longer a minor on users", grown?.isMinor === false && grown?.name === "kept");
  check(
    "nor in the settings the app reads",
    grownSettings?.isMinor === false && grownSettings?.theme === "dark",
  );
  check(
    "search visibility is left as it was",
    (await db.doc("public_profiles/grown").get()).data()?.isSearchable === false,
  );
  check("a teen stays a minor", (await db.doc("users/teen").get()).data()?.isMinor === true);
  check(
    "the year someone turns 18 they stay a minor",
    (await db.doc("users/turns-18").get()).data()?.isMinor === true,
  );
  check(
    "a missing settings document is not created",
    !(await db.doc("users/no-settings/settings/preferences").get()).exists,
  );
  check("a second run finds nothing", (await runReleaseGrownUpMinors(db, YEAR)) === 0);

  if (failed > 0) process.exit(1);
}

main()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
