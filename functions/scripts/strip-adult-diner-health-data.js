#!/usr/bin/env node
/**
 * Runs src/family/strip-adult-diner-health-data.ts (BUT-2724). Prints counts
 * only. Dry run unless `--apply`. Needs `npm run build` first.
 *
 *     node scripts/strip-adult-diner-health-data.js --project <id> [--apply]
 */

const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");

async function main() {
  const { stripAdultDinerHealthData } = require("../lib/family/strip-adult-diner-health-data");
  const { requireProject } = require("../lib/admin/require-project");
  initializeApp({ projectId: requireProject() });
  const apply = process.argv.includes("--apply");
  let report;
  try {
    report = await stripAdultDinerHealthData(getFirestore(), { apply });
  } catch (err) {
    // A Firestore message can name the document; the run log gets the code only.
    throw new Error(`the clean-up stopped: ${err.code ?? err.name}`);
  }
  console.log(JSON.stringify({ apply, ...report }, null, 2));
}

main().catch((err) => {
  console.error(`${err.name}: ${err.message}`);
  process.exit(1);
});
