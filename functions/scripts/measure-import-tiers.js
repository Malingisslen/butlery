/**
 * Read-only: how imports were read in recent weeks, and whether on-device OCR
 * is switched on in Remote Config.
 *
 * Prints the weekly aggregate documents as stored (counts per channel and
 * tier) and one Remote Config parameter. Writes nothing.
 *
 * Usage (from functions/):
 *   GOOGLE_APPLICATION_CREDENTIALS=<service-account.json> \
 *     node scripts/measure-import-tiers.js --project <id>
 */

const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getRemoteConfig } = require("firebase-admin/remote-config");
const { requireProject } = require("../lib/admin/require-project");

const PROJECT = requireProject();
initializeApp({ projectId: PROJECT });

const WEEKS = 8;

async function main() {
  const snapshot = await getFirestore()
    .collection("analytics")
    .doc("import_tiers")
    .collection("weekly")
    .get();
  const weeks = snapshot.docs
    .sort((a, b) => a.id.localeCompare(b.id))
    .slice(-WEEKS);
  console.log(`## Import tiers, ${weeks.length} of ${snapshot.size} weeks`);
  for (const doc of weeks) {
    const { byChannel, truncated } = doc.data();
    console.log(`${doc.id} ${JSON.stringify({ truncated, byChannel })}`);
  }

  console.log("\n## Remote Config");
  try {
    const template = await getRemoteConfig().getTemplate();
    const all = { ...template.parameters };
    for (const group of Object.values(template.parameterGroups ?? {})) {
      Object.assign(all, group.parameters);
    }
    const flag = all.enable_on_device_ocr;
    console.log(
      flag
        ? `enable_on_device_ocr ${JSON.stringify({
            defaultValue: flag.defaultValue,
            conditionalValues: flag.conditionalValues ?? {},
          })}`
        : "enable_on_device_ocr is not set in Remote Config"
    );
  } catch (error) {
    console.log(`Remote Config could not be read: ${error.code ?? "unknown"}`);
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
