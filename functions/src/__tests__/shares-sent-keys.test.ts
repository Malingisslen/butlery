/**
 * BUT-2659: every top-level field the app writes on a share is either in the
 * sender's data export (`SHARE_SENT_KEYS`) or left out by decision. The export
 * drops a key it does not name, so a new field would go missing in silence.
 *
 * Run: npx ts-node src/__tests__/shares-sent-keys.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) initializeApp({ projectId: "butlery-shares-sent-keys" });

import { assertGuardTriggersCoverItsDartInputs } from "./_dart-guard-triggers";

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { SHARE_SENT_KEYS } = require("../exports/erasure-residue/social-sections") as typeof import("../exports/erasure-residue/social-sections");

const ROOT = path.join(__dirname, "..", "..", "..");
const lib = (p: string): string => path.join(ROOT, "lib", ...p.split("/"));

/** Named in `KNOWN_GAPS`. */
const LEFT_OUT = ["menuSnapshot", "listData"];

/** Each map literal that ends up as a share's top level. */
const WRITERS: ReadonlyArray<{ file: string; from: string; to: string; atLeast: string[] }> = [
  {
    file: lib("models/shared_content/base_shared_content_model.dart"),
    from: "Map<String, dynamic> getCommonFirestoreFields()",
    to: "};",
    atLeast: ["sharedByUserId", "shareMessage"],
  },
  {
    file: lib("models/shared_content/copy_on_write_mixin.dart"),
    from: "Map<String, dynamic> getCopyOnWriteFirestoreFields()",
    to: "};",
    atLeast: ["isOriginalReference"],
  },
  {
    file: lib("models/shared_recipe.dart"),
    from: "Map<String, dynamic> toFirestore()",
    to: "};",
    atLeast: ["originalRecipeId", "recipeTitle", "recipeDescription", "recipeImageUrl"],
  },
  {
    file: lib("models/shared_menu.dart"),
    from: "...getCopyOnWriteFirestoreFields(),",
    to: "};",
    atLeast: ["menuTitle", "menuSnapshot", "templateEntries"],
  },
  {
    file: lib("services/unified/operations/menu_share_writes.dart"),
    from: "...shared.toFirestore(),",
    to: "};",
    atLeast: ["title", "originalMenuId"],
  },
  {
    file: lib("services/unified/operations/modules/shopping_social_share_module.dart"),
    from: "final sharedListData = {",
    to: "};",
    atLeast: ["listData", "itemCount"],
  },
];

let total = 0;
let failed = 0;
function check(name: string, ok: boolean, detail = ""): void {
  total++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || !detail ? "" : `: ${detail}`}`);
}

for (const { file, from, to, atLeast } of WRITERS) {
  const name = path.basename(file);
  const source = fs.readFileSync(file, "utf8");
  const start = source.indexOf(from);
  const body = start < 0 ? "" : source.slice(start, source.indexOf(to, start));
  const keys = [...body.matchAll(/'(\w+)':/g)].map((m) => m[1]);
  // Without this a moved writer would be compared as an empty list.
  check(`${name}: the writer is found`, atLeast.every((k) => keys.includes(k)), keys.join(", "));
  const missing = keys.filter((k) => !(k in SHARE_SENT_KEYS) && !LEFT_OUT.includes(k));
  check(`${name}: every field is exported or left out by decision`, missing.length === 0, missing.join(", "));
}
check("the copies stay out", LEFT_OUT.every((k) => !(k in SHARE_SENT_KEYS)));
const week = fs.readFileSync(lib("models/menu/week_template_entry.dart"), "utf8");
const toMap = week.slice(week.indexOf("toMap() =>"), week.indexOf("};", week.indexOf("toMap() =>")));
const entryKeys = [...toMap.matchAll(/'(\w+)':/g)].map((m) => m[1]).sort().join();
const spec = SHARE_SENT_KEYS.templateEntries;
check(
  "template entries carry the app's four fields",
  typeof spec === "object" && "list" in spec && Object.keys(spec.list).sort().join() === entryKeys,
  entryKeys,
);

assertGuardTriggersCoverItsDartInputs(
  ROOT,
  [...WRITERS.map((w) => w.file), lib("models/menu/week_template_entry.dart")],
  check,
);

console.log(`\n${total - failed}/${total} passed${failed ? `, ${failed} failed` : ""}`);
process.exit(failed ? 1 : 0);
