#!/usr/bin/env node
/**
 * Runs src/family/rerun-week-reason-cleanup.ts (BUT-2753). Prints counts only.
 * Dry run unless `--apply`. Needs `npm run build` first. When to run it:
 * docs/ops/gcp-alerting-runbook.md, "Cleanup gave up".
 *
 *     node scripts/rerun-week-reason-cleanup.js --project <id> [--apply]
 */

const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");

async function main() {
  const { rerunWeekReasonCleanup } = require("../lib/family/rerun-week-reason-cleanup");
  const { requireProject } = require("../lib/admin/require-project");
  initializeApp({ projectId: requireProject() });
  const apply = process.argv.includes("--apply");
  let report;
  try {
    report = await rerunWeekReasonCleanup(getFirestore(), { apply });
  } catch (err) {
    // A Firestore message can name the document; the run log gets the code only.
    throw new Error(`the clean-up stopped: ${err.code ?? err.name}`);
  }
  console.log(JSON.stringify({ apply, ...report }, null, 2));
  if (report.ownWeeks.failed + report.householdWeeks.failed + report.orphanedWeeks.failed > 0) {
    throw new Error("some weeks could not be judged, written or deleted; run it again");
  }
}

main().catch((err) => {
  console.error(`${err.name}: ${err.message}`);
  process.exit(1);
});
