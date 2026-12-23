/**
 * Runs the one-time job that writes the members' copies of recipes shared
 * before those copies existed (src/recipes/backfill-member-recipes.ts,
 * BUT-2651). Prints counts, never an id. Dry run unless `--apply`; exits 1
 * when a copy could not be written.
 *
 * Needs `npm run build` first (it loads the compiled module from lib/).
 *
 * Usage (from functions/):
 *   node scripts/backfill-member-recipes.js --project <id> [--apply]
 */

const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");

async function main() {
  const { backfillMemberRecipes } = require("../lib/recipes/backfill-member-recipes");
  const { requireProject } = require("../lib/admin/require-project");
  initializeApp({ projectId: requireProject() });
  const report = await backfillMemberRecipes(getFirestore(), {
    apply: process.argv.includes("--apply"),
  });
  console.log(JSON.stringify(report, null, 2));
  if (report.failed > 0) process.exit(1);
}

main().catch((err) => {
  // Code and name only: a Firestore error's message can name a document path,
  // which carries a uid.
  console.error(`${err?.name ?? "Error"} ${err?.code ?? ""}`.trim());
  if (/^REFUSED:/.test(err?.message ?? "")) console.error(err.message);
  process.exit(1);
});
