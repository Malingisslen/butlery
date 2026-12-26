/**
 * The check after an account deletion counts an open recipe link that is still
 * there (BUT-681), nobody else's, and counts a read that failed.
 *
 * Run: npx ts-node src/__tests__/residual-probe-top-level.test.ts
 */

import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import { OTHER, UID, asDb, check, finishSuite } from "./_account-deletion-cascade-test-seeds";
import { probeOwnerFieldCollections } from "../account/cascade/residual-probe-top-level";

const link = (ownerId: string) => ({ ownerId, recipeId: "r1", open: true, blockedBy: [] });

/** [store], except that reading `recipe_links` fails with [err]. */
function failingLinks(store: FakeFirestore, err: unknown): ReturnType<typeof asDb> {
  const db = asDb(store);
  return new Proxy(db, {
    get: (target, key) =>
      key === "collection"
        ? (name: string) => {
          if (name === "recipe_links") throw err;
          return target.collection(name);
        }
        : Reflect.get(target, key, target),
  });
}

/** Whether [run] warned about links left behind; an operator acts on that line. */
async function warnsOfLinks(run: () => Promise<unknown>): Promise<boolean> {
  const lines: string[] = [];
  const write = process.stderr.write;
  process.stderr.write = ((text: string) => lines.push(String(text)) > 0) as typeof write;
  try {
    await run();
  } finally {
    process.stderr.write = write;
  }
  return lines.some((line) => line.includes("residual in recipe_links"));
}

async function main(): Promise<void> {
  const store = new FakeFirestore();
  store.set("recipe_links/theirs", link(OTHER));
  check("another person's link is not counted", (await probeOwnerFieldCollections(asDb(store), UID)) === 0);

  check("and nothing is said about it",
    !(await warnsOfLinks(() => probeOwnerFieldCollections(asDb(store), UID))));

  store.set("recipe_links/mine1", link(UID));
  check("one link left is counted", (await probeOwnerFieldCollections(asDb(store), UID)) === 1);
  check("and named in the log",
    await warnsOfLinks(() => probeOwnerFieldCollections(asDb(store), UID)));
  store.set("recipe_links/mine2", link(UID));
  check("every link left is counted", (await probeOwnerFieldCollections(asDb(store), UID)) === 2);

  const empty = new FakeFirestore();
  check("a failed read counts as something left",
    (await probeOwnerFieldCollections(failingLinks(empty, new Error("down")), UID)) === 1);
  check("whatever was thrown",
    (await probeOwnerFieldCollections(failingLinks(empty, "down"), UID)) === 1);

  finishSuite("residual-probe-top-level");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
