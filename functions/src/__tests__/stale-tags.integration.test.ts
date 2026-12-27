/**
 * BUT-2709 and BUT-2710: what the server writes on recipes when an ingredient
 * changes, and that an app update never sends a newer result back.
 *
 * Run: FIRESTORE_EMULATOR_HOST=localhost:8080 \
 *   ts-node src/__tests__/stale-tags.integration.test.ts
 */

process.env.FIRESTORE_EMULATOR_HOST ??= "localhost:8080";

import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import {
  changedAt,
  ingredientNames,
  markRecipesNaming,
  staleMarkerOf,
  staleTagUpdate,
  taggerVersionIn,
} from "../shared/stale-tags";

import { isOlderResult } from "../admin/bulk-retag";
import { countByMarkers } from "../cleanup/cleanup-deleted-ingredients";

if (!getApps().length) initializeApp({ projectId: "butlery-test-stale-tags" });
const db = getFirestore();
const RUN = Date.now().toString(36);

let failed = 0;
function check(name: string, got: unknown, want: unknown): void {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(
    ok
      ? `  PASS  ${name}`
      : `  FAIL  ${name}\n        got ${JSON.stringify(got)}\n        want ${JSON.stringify(want)}`
  );
}

const at = (n: number): Timestamp => Timestamp.fromMillis(1_790_000_000_000 + n);

async function seed(
  id: string,
  ingredientsNormalized: string[],
  tagResult: Record<string, unknown> | null
): Promise<void> {
  await db
    .doc(`users/u-${RUN}/recipes/${id}`)
    .set({ core: { ingredientsNormalized, tagResult } });
}

async function tags(id: string): Promise<Record<string, unknown> | null> {
  const doc = await db.doc(`users/u-${RUN}/recipes/${id}`).get();
  return doc.get("core.tagResult") ?? null;
}

function pure(): void {
  console.log("what a stored version says");
  for (const [value, marker, version] of [
    ["2.4.24", null, "2.4.24"],
    ["stale-properties", "stale-properties", null],
    ["stale-properties@2.4.24", "stale-properties", "2.4.24"],
    ["all_unknown@2.4.24", null, "2.4.24"],
    ["failed", null, null],
    [undefined, null, null],
    [3, null, null],
  ] as const) {
    check(`marker of ${value}`, staleMarkerOf(value), marker);
    check(`version in ${value}`, taggerVersionIn(value), version);
  }

  console.log("what is written on one result");
  const mark = (stored: unknown, staleAt: Timestamp | null = at(5)) =>
    staleTagUpdate(stored, "stale-properties", staleAt);
  const V = "core.tagResult.generatorVersion";
  const S = "core.tagResult.staleAt";
  check("a finished result keeps its version", mark({ generatorVersion: "2.4.24" }), {
    [V]: "stale-properties@2.4.24",
    [S]: at(5),
  });
  check(
    "one made from the changed ingredient is left",
    mark({ generatorVersion: "2.4.24", ingredientsAt: at(5) }),
    null
  );
  check(
    "one made from older ingredients is marked",
    mark({ generatorVersion: "2.4.24", ingredientsAt: at(4) }),
    { [V]: "stale-properties@2.4.24", [S]: at(5) }
  );
  check(
    "a later change moves the time of an earlier mark",
    mark({ generatorVersion: "stale-ingredient@2.4.24", staleAt: at(4) }),
    { [S]: at(5) }
  );
  check(
    "a change delivered late does not move it back",
    mark({ generatorVersion: "stale-ingredient@2.4.24", staleAt: at(6) }),
    null
  );
  check("a mark from before staleAt gets a time", mark({ generatorVersion: "outdated" }), {
    [S]: at(5),
  });
  check(
    "a change without a time marks an unmarked result",
    mark({ generatorVersion: "2.4.24" }, null),
    { [V]: "stale-properties@2.4.24" }
  );
  check("a failed result is retagged anyway", mark({ generatorVersion: "failed" }), null);
  check("no result gets none", mark(null), null);

  console.log("which results the admin tool sends back");
  for (const [stored, want] of [
    ["2.4.9", true],
    ["all_unknown@2.4.9", true],
    ["2.4.10", false],
    ["2.4.24", false],
    ["outdated@2.4.9", false],
    ["stale-properties", false],
    ["failed", false],
    [undefined, false],
  ] as const) {
    check(`${stored} against 2.4.10`, isOlderResult(stored, "2.4.10"), want);
  }

  check("the time of a change", changedAt({ updatedAt: at(1) }, { updatedAt: at(2) }), at(2));
  check("the first time an ingredient gets", changedAt({}, { updatedAt: at(2) }), at(2));
  check("an edit that kept the old time has none", changedAt({ updatedAt: at(2) }, { updatedAt: at(2) }), null);
  check("an ingredient without a time has none", changedAt({}, {}), null);

  check(
    "every name of the ingredient",
    ingredientNames({
      swedish: "mjölk",
      aliasesSv: ["standardmjölk", "", 3],
      learnedAliasesSv: ["mjöök"],
    }),
    ["mjölk", "standardmjölk", "mjöök"]
  );
}

async function run(): Promise<void> {
  pure();
  console.log("the recipes of a changed ingredient");
  await seed("name", [`mjölk${RUN}`], { generatorVersion: "2.4.24" });
  await seed("stripped", [`mjolk${RUN}`], { generatorVersion: "2.4.24" });
  await seed("alias", [`alias49${RUN}`], { generatorVersion: "2.4.24" });
  await seed("other", [`ris${RUN}`], { generatorVersion: "2.4.24" });
  await seed("untagged", [`mjölk${RUN}`], null);
  const names = [
    `Mjölk${RUN}`,
    ...Array.from({ length: 50 }, (_, i) => `alias${i}${RUN}`),
  ];

  check(
    "all that name it, by any name, are marked",
    await markRecipesNaming(db, names, "stale-properties", at(5)),
    3
  );
  for (const id of ["name", "stripped", "alias"]) {
    const result = await tags(id);
    check(`${id}: the mark`, result?.generatorVersion, "stale-properties@2.4.24");
    check(`${id}: the time`, (result?.staleAt as Timestamp).toMillis(), at(5).toMillis());
  }
  check("another recipe is left", await tags("other"), { generatorVersion: "2.4.24" });
  check("an untagged recipe gets no result", await tags("untagged"), null);
  check(
    "the same change again writes nothing",
    await markRecipesNaming(db, names, "stale-properties", at(5)),
    0
  );

  console.log("the monitor");
  const before = await countByMarkers(db, ["outdated"]);
  await seed("bare", [], { generatorVersion: "outdated" });
  await seed("versioned", [], { generatorVersion: "outdated@2.4.24" });
  check(
    "counts a mark with and without a version",
    (await countByMarkers(db, ["outdated"])) - before,
    2
  );

  console.log("more recipes than one page");
  const batch = db.batch();
  for (let i = 0; i < 500; i++) {
    batch.set(db.doc(`users/u-${RUN}/recipes/p${String(i).padStart(3, "0")}`), {
      core: {
        ingredientsNormalized: [`salt${RUN}`],
        tagResult: { generatorVersion: "2.4.24", ingredientsAt: at(9) },
      },
    });
  }
  await batch.commit();
  await seed("q-last", [`salt${RUN}`], { generatorVersion: "2.4.24" });
  check(
    "a page with nothing to write does not end the walk",
    await markRecipesNaming(db, [`salt${RUN}`], "stale-ingredient", at(8)),
    1
  );
}

run()
  .then(() => {
    console.log(failed === 0 ? "\nall passed" : `\n${failed} failed`);
    process.exit(failed === 0 ? 0 : 1);
  })
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
