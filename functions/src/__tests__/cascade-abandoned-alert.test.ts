/**
 * BUT-2753: a cleanup that gives up says so with the line the alert policy
 * listens for, and says nothing about whom it was for.
 *
 * NOT covered: that the policy exists in the project, and that the mail comes.
 *
 * Run: npm run test:cascade-abandoned-alert
 */

import * as fs from "fs";
import * as path from "path";
import { getApps, initializeApp } from "firebase-admin/app";
import { Firestore } from "firebase-admin/firestore";
import { printedErrorLines } from "./_printed-error-lines";
import { UnitCase, assertEqual, runTests } from "./_unit-runner";
import { onDinerProfileDeleted } from "../family/on-diner-profile-deleted";
import { onDinerProfileUpdated } from "../family/on-diner-profile-updated";
import { handleHouseholdAllergenShareWritten } from "../family/on-household-allergen-share-written";
import { handleHouseholdWritten } from "../family/on-household-written";
import { onIngredientPropertiesChanged } from "../ingredients/on-ingredient-properties-changed";
import { onIngredientSoftDeleted } from "../ingredients/on-ingredient-soft-deleted";
import { onFeedbackDeleted } from "../feedback/on-feedback-deleted";
import { onUserDeleted } from "../cleanup/on-user-deleted";
import { CASCADE_ABANDONED_LOG } from "../shared/cascade-abandoned";
import { CASCADE_MAX_EVENT_AGE_MS } from "../shared/with-timeout";

if (!getApps().length) initializeApp({ projectId: "butlery-test-cascade-abandoned" });

const SRC = path.resolve(__dirname, "..");
const OLD = new Date(Date.now() - CASCADE_MAX_EVENT_AGE_MS - 60_000).toISOString();
const HID = "secret-household";
const CHILD = "secret-child";
const PROFILE = {
  householdId: HID, allergenPreferences: { trackedAllergens: ["jordnotter"], trackedDietary: [] },
};

const during = async (work: () => unknown) => {
  const { lines, error } = await printedErrorLines(work);
  return { lines: JSON.stringify(lines), error };
};
const said = (cascade: string, more: object = {}) => JSON.stringify([
  { severity: "ERROR", message: CASCADE_ABANDONED_LOG, cascade, ...more, eventTime: OLD }]);
const run = (trigger: unknown, event: unknown) =>
  (trigger as { run: (e: unknown) => unknown }).run(event);
const change = (before: object, after: object) =>
  ({ before: { data: () => before }, after: { data: () => after } });
/** A database that refuses every read. */
const refusing = {
  collection: () => { throw Object.assign(new Error(`households/${HID}`), { code: 9 }); },
} as unknown as Firestore;

/** Every production source file with its comments taken out. */
function sources(dir = SRC): { file: string; code: string }[] {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const at = path.join(dir, entry.name);
    if (entry.isDirectory()) return entry.name === "__tests__" ? [] : sources(at);
    if (!entry.name.endsWith(".ts")) return [];
    const code = fs.readFileSync(at, "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:])\/\/.*$/gm, "$1");
    return [{ file: path.relative(SRC, at).split(path.sep).join("/"), code }];
  });
}

const cases: UnitCase[] = [
  {
    name: "the alert policy listens for the line, and the script checks that it is live",
    fn: () => {
      const script = fs.readFileSync(
        path.join(SRC, "../../infrastructure/alerting/setup-gcp-alerts.sh"), "utf8");
      assertEqual(script.includes(`jsonPayload.message=\\"${CASCADE_ABANDONED_LOG}\\"`), true, "the filter");
      const expected = /EXPECTED=\(([\s\S]*?)\n\)/.exec(script)?.[1] ?? "";
      assertEqual(expected.includes("\"Cleanup gave up\""), true, "the final check");
    },
  },
  {
    name: "no text a policy matches exactly is logged with logger.error",
    fn: () => {
      const script = fs.readFileSync(
        path.join(SRC, "../../infrastructure/alerting/setup-gcp-alerts.sh"), "utf8");
      const texts = [...script.matchAll(/jsonPayload\.message=\\"([^"\\]+)\\"/g)].map((m) => m[1]);
      assertEqual(texts.length >= 6, true, `found ${texts.length} texts`);
      const code = sources().map((s) => s.code).join("\n");
      const quoted = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
      for (const text of texts) {
        assertEqual(code.includes(`"${text}"`), true, `nothing logs "${text}"`);
        const names = [...code.matchAll(new RegExp(`const (\\w+)\\s*=\\s*"${quoted(text)}"`, "g"))]
          .map((m) => `\\b${m[1]}\\b`);
        const passed = new RegExp(`\\.error\\(\\s*(?:"${quoted(text)}"${names.map((n) => `|${n}`).join("")})`);
        assertEqual(passed.test(code), false,
          `"${text}" gets a stack trace, so its policy never fires: use logger.write`);
      }
    },
  },
  {
    name: "whoever gives up on an old event says so through the shared line",
    fn: () => {
      const all = sources();
      const givesUp = all.filter(({ file, code }) =>
        file !== "shared/with-timeout.ts" && /isCascadeEventExpired\(/.test(code));
      assertEqual(givesUp.length >= 6, true, `found ${givesUp.length}`);
      assertEqual(
        givesUp.filter(({ code }) => !/logCascadeAbandoned\(/.test(code)).map((s) => s.file).join(), "",
        "gives up in silence");
      assertEqual(
        all.filter(({ code }) => code.includes(`"${CASCADE_ABANDONED_LOG}"`)).map((s) => s.file).join(),
        "shared/cascade-abandoned.ts", "writes the line by itself");
    },
  },
  {
    name: "a diner trigger's line names no person, household or allergy",
    fn: async () => {
      const deleted = await during(() => run(onDinerProfileDeleted, {
        time: OLD, params: { profileId: CHILD }, data: { data: () => PROFILE },
      }));
      assertEqual(deleted.lines, said("onDinerProfileDeleted"), "deleted");
      const updated = await during(() => run(onDinerProfileUpdated, {
        time: OLD, params: { profileId: CHILD }, data: change(PROFILE, { householdId: HID }),
      }));
      assertEqual(updated.lines, said("onDinerProfileUpdated"), "updated");
    },
  },
  {
    name: "an ingredient trigger's line names the food in the registry",
    fn: async () => {
      for (const [name, trigger] of [
        ["onIngredientSoftDeleted", onIngredientSoftDeleted],
        ["onIngredientPropertiesChanged", onIngredientPropertiesChanged],
      ] as const) {
        const { lines } = await during(() => run(trigger, {
          time: OLD, params: { ingredientId: "smor" }, data: change({}, {}),
        }));
        assertEqual(lines, said(name, { ingredientId: "smor" }), name);
      }
    },
  },
  {
    name: "a share's line comes also when the household's weeks are what fails",
    fn: async () => {
      const { lines, error } = await during(() => handleHouseholdAllergenShareWritten(
        refusing, { householdId: HID, userId: CHILD, trackedAllergens: ["jordnotter"] }, undefined,
        async () => undefined, undefined, { eventTime: OLD }));
      assertEqual(lines, said("onHouseholdAllergenShareWritten own weeks"), "the line");
      assertEqual(error !== undefined, true, "the platform goes on trying the household's weeks");
    },
  },
  {
    name: "a leave that fails before its own-weeks step is reported once it is an hour old",
    fn: async () => {
      const leave = (eventTime: string) => during(() => handleHouseholdWritten(
        refusing, HID, { memberUserIds: ["a", CHILD] }, { memberUserIds: ["a"] }, new Date(), { eventTime }));
      const old = await leave(OLD);
      assertEqual(old.lines, said("onHouseholdWritten"), "the line");
      assertEqual((old.error as { code?: number })?.code, 9, "still thrown, so it is tried again");
      const fresh = await leave(new Date().toISOString());
      assertEqual(fresh.lines, "[]", "nothing while it may still succeed");
      assertEqual((fresh.error as { code?: number })?.code, 9, "thrown");
    },
  },
  {
    name: "BUT-2788: onFeedbackDeleted and onUserDeleted emit cascade.abandoned without raw uid",
    fn: async () => {
      const fb = await during(() =>
        run(onFeedbackDeleted, {
          time: OLD,
          params: { feedbackId: "fb-secret" },
          data: { data: () => ({ userId: CHILD, screenshotUrl: "https://x/o/feedback%2Fsecret%2F1.png" }) },
        }),
      );
      assertEqual(fb.lines, said("onFeedbackDeleted"), "onFeedbackDeleted");
      assertEqual(fb.lines.includes(CHILD), false, "no raw uid in onFeedbackDeleted alert");

      const authDel = await during(() =>
        (onUserDeleted as unknown as {
          run: (user: { uid: string }, ctx: { timestamp: string }) => unknown;
        }).run({ uid: CHILD }, { timestamp: OLD }),
      );
      assertEqual(authDel.lines, said("onUserDeleted"), "onUserDeleted");
      assertEqual(authDel.lines.includes(CHILD), false, "no raw uid in onUserDeleted alert");
    },
  },
];

void runTests("BUT-2753: a cleanup that gives up is heard", cases);
