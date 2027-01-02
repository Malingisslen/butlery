/**
 * Read-only: how imports were read in recent weeks, and which feature flags
 * Remote Config sets. Also the server switches the privacy policy describes.
 *
 * Prints the weekly aggregate documents as stored (counts per channel and
 * tier) and every on/off parameter in Remote Config. A flag that is not
 * there at all follows the default in the app's code. Writes nothing.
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

  const config = (
    await getFirestore().collection("system").doc("config").get()
  ).data();
  console.log("\n## Server switches (missing = off)");
  for (const key of ["publishedFeedEnabled", "foodCorrectionsEnabled"]) {
    console.log(`${key} ${JSON.stringify(config?.[key]) ?? "missing"}`);
  }

  console.log("\n## Remote Config");
  try {
    const template = await getRemoteConfig().getTemplate();
    const all = { ...template.parameters };
    for (const group of Object.values(template.parameterGroups ?? {})) {
      Object.assign(all, group.parameters);
    }
    // Only on/off values are printed: the log is public and any other
    // parameter may hold text that is not meant for it.
    const shown = (v) =>
      v === undefined
        ? "(none)"
        : v.useInAppDefault === true
          ? "app default"
          : /^(true|false)$/i.test(v.value ?? "")
            ? v.value.toLowerCase()
            : v.value === undefined
              ? "(rollout)"
              : "(not on/off)";
    for (const key of Object.keys(all).sort()) {
      const { defaultValue, conditionalValues = {} } = all[key];
      const values = [defaultValue, ...Object.values(conditionalValues)];
      if (values.every((v) => shown(v) === "(not on/off)")) continue;
      const conditions = Object.entries(conditionalValues).map(
        ([name, v]) =>
          `, when "${name.includes("@") ? "(hidden)" : name}": ${shown(v)}`,
      );
      console.log(`${key} ${shown(defaultValue)}${conditions.join("")}`);
    }
  } catch (error) {
    console.log(`Remote Config could not be read: ${error.code ?? "unknown"}`);
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
