/**
 * The TTL policies declared in `firestore.indexes.json` (BUT-1699, BUT-1792).
 *
 * The recurring defect is one shape: a writer stamps an expiry field, a comment
 * promises a one-off `gcloud` command will arm the policy, nobody runs it, and
 * the collection grows forever with nothing anywhere reporting a problem. Six
 * collections have been found in that state so far — `notification_send_events`
 * and `scheduled_notifications` (BUT-1699), then `notification_opened_events`,
 * `report_processing_markers`, `system_ip_audit_caps` and the presence rows in
 * `activeUsers` (BUT-1792). This suite pins every policy as DECLARED.
 *
 * `activeUsers` is the one to read twice: its field is `expiresAt`, with an
 * `s`, because a Dart writer stamps it while every TS writer in TARGETS spells
 * it `expireAt`. A TTL policy names exactly one field, so declaring the wrong
 * spelling produces a policy that is live, valid and deletes nothing — the
 * failure this whole suite exists to make visible, arrived at through the fix
 * rather than the omission. Hence a per-target field name below, never a
 * constant.
 *
 * WHAT THIS SUITE CAN AND CANNOT PROVE. It proves the policy is DECLARED in the
 * file that gets deployed. It cannot prove the policy is ACTIVE in a project —
 * Firestore offers no round-trip, so nothing in this repo can. Activation is
 * `firebase deploy --only firestore:indexes` followed by a
 * `gcloud firestore fields ttls list` check by a human. Do not let a green run
 * here be read as "retention is on"; that was exactly the mistake the three
 * stale runbook claims made.
 *
 * THE COUNT ASSERTION IS THE POINT, not decoration.
 * `firebase deploy --only firestore:indexes --force` DELETES any TTL policy
 * absent from this file. A future edit that drops entries would otherwise be
 * invisible until retention silently stopped on collections nobody was looking
 * at. Asserting the exact total turns that into a red test. If you are adding a
 * policy, bump the number deliberately; if a diff lowers it, that is the bug.
 *
 * Run: `npm run test:firestore-ttl-policies` (from functions/).
 */

import * as fs from "fs";
import * as path from "path";

// functions/src/__tests__ → up 3 → repo root. Same resolution as
// compute-feature-retention.test.ts, which is the precedent this mirrors.
const INDEXES_PATH = path.resolve(
  __dirname,
  "..",
  "..",
  "..",
  "firestore.indexes.json",
);

interface FieldOverride {
  collectionGroup: string;
  fieldPath: string;
  ttl?: boolean;
  indexes?: unknown[];
}

const results: { name: string; passed: boolean; reason?: string }[] = [];

function record(name: string, passed: boolean, reason?: string): void {
  results.push({ name, passed, reason });
}

function loadOverrides(): FieldOverride[] {
  const parsed = JSON.parse(fs.readFileSync(INDEXES_PATH, "utf8"));
  if (!Array.isArray(parsed.fieldOverrides)) {
    throw new Error("firestore.indexes.json has no `fieldOverrides` array");
  }
  return parsed.fieldOverrides as FieldOverride[];
}

/**
 * Every policy whose writer this suite checks, with the field that writer
 * actually stamps and the retention that writer stamps.
 *
 * `field` and `stamp` are per-target on purpose. A shared field name would have
 * hard-coded `expireAt` and made the `activeUsers` entry — the one that spells
 * it `expiresAt` — the single case the suite could not express. A shared regex
 * would have done the same to the Dart writers.
 */
const TARGETS: {
  group: string;
  field: string;
  retention: string;
  writer: string;
  stamp: RegExp;
}[] = [
  {
    group: "notification_send_events",
    field: "expireAt",
    retention: "30d",
    writer: "functions/src/shared/notification-send-events.ts",
    stamp: /expireAt:\s*Timestamp\./,
  },
  {
    group: "scheduled_notifications",
    field: "expireAt",
    retention: "7d",
    writer: "functions/src/shared/scheduled-notifications.ts",
    stamp: /expireAt:\s*Timestamp\./,
  },
  // BUT-1792 — four more collections stamping an expiry with no policy behind it.
  {
    group: "notification_opened_events",
    field: "expireAt",
    retention: "30d",
    writer: "functions/src/notifications/record-notification-opened.ts",
    stamp: /expireAt:\s*Timestamp\./,
  },
  {
    group: "report_processing_markers",
    field: "expireAt",
    retention: "180d",
    writer: "functions/src/feedback/on-report-created.ts",
    stamp: /expireAt:\s*Timestamp\./,
  },
  // BUT-2046 — the reporter-side rows moved out of `user_moderation.reportHistory`
  // into a subcollection, and got a retention with them. TWO entries, because
  // two writers stamp the field: the live trigger and the one-shot migration.
  // Anchoring only the first would leave the second free to rename the key
  // while this suite stays green and migrated rows never expire — the same
  // hole the two `activeUsers` entries below exist to close.
  //
  // Both anchors are scoped to their own write rather than to the file: the
  // live writer stamps the identical `expireAt: Timestamp.`
  // shape for `report_processing_markers` a few lines below, so the shared
  // regex used above would pass without the report_history write existing at
  // all. The bound is the next `tx.set(` and not a character count — a count
  // goes vacuous the day an intervening comment shrinks, silently.
  {
    group: "report_history",
    field: "expireAt",
    retention: "180d",
    writer: "functions/src/feedback/on-report-created.ts",
    stamp:
      /collection\("report_history"\)(?:(?!tx\.set\()[\s\S])*?expireAt:\s*Timestamp\./,
  },
  {
    group: "report_history",
    field: "expireAt",
    retention: "180d",
    writer: "functions/src/admin/migrate-report-history.ts",
    stamp:
      /collection\(CHILD\)(?:(?!tx\.set\()[\s\S])*?expireAt:\s*Timestamp\./,
  },
  // BUT-1842 — the moderator's text copy of reported content; Malin's 180-day cap.
  {
    group: "report_evidence",
    field: "expireAt",
    retention: "180d",
    writer: "functions/src/moderation/report-evidence.ts",
    stamp: /expireAt:\s*expireAtFrom\(now\)/,
  },
  // BUT-2330 — the moderator's decision record; Malin's 12-month cap.
  {
    group: "moderation_decisions",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/moderation/report-decision.ts",
    stamp: /expireAt:\s*freshExpiry/,
  },
  // BUT-2566 — a closed report goes when its decision record does.
  {
    group: "reports",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/moderation/report-decision.ts",
    stamp: /reportUpdate\.expireAt\s*=\s*expireAt/,
  },
  // BUT-2353 — an appeal goes when its decision record does.
  {
    group: "moderation_appeals",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/moderation/submit-appeal.ts",
    stamp: /expireAt:\s*appealExpireAt\(/,
  },
  {
    group: "system_ip_audit_caps",
    field: "expireAt",
    retention: "2h",
    writer: "functions/src/account/verify-signup-age.ts",
    stamp: /expireAt:\s*Timestamp\./,
  },
  // Presence rows. Two Dart writers, one shared helper, and the field is
  // `expiresAt` — see the header. The anchor is the helper call rather than a
  // Timestamp constructor, for the same reason the TS anchor is not
  // `src.includes("expiresAt")`: both files name the field in prose.
  {
    group: "activeUsers",
    field: "expiresAt",
    retention: "60s",
    writer: "lib/repositories/firebase/firebase_recipe_presence_repository.dart",
    stamp: /'expiresAt':\s*PresenceTtl\.computeExpiresAt\(\)/,
  },
  // `activeUsers` is a collection GROUP with more than one parent, so it has
  // more than one writer — and anchoring only the first leaves the second free
  // to rename the field while this suite stays green and shopping-presence rows
  // silently stop being reaped. That is the exact hole the suite exists to
  // close, reached from the one direction a per-collection list does not cover.
  // What this suite anchors is whoever sets the EXPIRY FIELD, which is the only
  // writer a renamed field can break.
  {
    group: "activeUsers",
    field: "expiresAt",
    retention: "60s",
    writer:
      "lib/repositories/firebase/firebase_shopping_presence_repository.dart",
    stamp: /'expiresAt':\s*PresenceTtl\.computeExpiresAt\(\)/,
  },
  // P5-U26b — a user's overwritten week menu or own recipe, kept 30 days
  // behind "Återställ". One writer: the model's
  // `toFirestore`, which RealtimeSyncService stores through the repository.
  // firestore.rules pins expiresAt to overwrittenAt + 30 d on create.
  // BUT-1517 — the pooled-ratings alarm's daily vote counts (pool keys and
  // numbers only), kept long enough for the 28-day baseline.
  {
    group: "pool_velocity_days",
    field: "expireAt",
    retention: "35d",
    writer: "functions/src/analytics/detect-pool-velocity.ts",
    stamp: /expireAt:\s*Timestamp\./,
  },
  {
    group: "overwritten_versions",
    field: "expiresAt",
    retention: "30d",
    writer: "lib/models/realtime/overwritten_version.dart",
    stamp: /'expiresAt':\s*Timestamp\.fromDate\(expiresAt\)/,
  },
  // BUT-2169 — the marker an account erasure leaves so a release still running
  // after the Auth delete declines. Two hours from the cascade's start.
  {
    group: "erasures_in_progress",
    field: "expireAt",
    retention: "2h",
    writer: "functions/src/account/request-account-deletion.ts",
    stamp: /expireAt:\s*Timestamp\.fromMillis\(/,
  },
  // P6-U09 security review — the backup-code recovery counters (per IP, per
  // account, global). Kept for their window or lock, at most about an hour.
  {
    group: "mfa_recovery_attempts",
    field: "expiresAt",
    retention: "1h",
    writer: "functions/src/account/mfa-recovery-attempts.ts",
    stamp: /expiresAt:\s*Timestamp\.fromMillis\(/,
  },
  // P5-U27b — a change to someone else's shared recipe, kept 7 days as a
  // suggestion. One writer: the model's `toFirestore`,
  // which RealtimeSyncService stores through the repository. firestore.rules
  // pins expiresAt to createdAt + 7 d on create.
  {
    group: "recipe_suggestions",
    field: "expiresAt",
    retention: "7d",
    writer: "lib/models/recipe_suggestion.dart",
    stamp: /'expiresAt':\s*Timestamp\.fromDate\(expiresAt\)/,
  },
  // BUT-907 — an own recipe the user deleted, kept 30 days behind
  // "Återställ". One writer: the model's `toFirestore`, which the trash
  // repository stores in the same batch that deletes the recipe.
  // firestore.rules pins expireAt to deletedAt + 30 d on create.
  {
    group: "trash",
    field: "expireAt",
    retention: "30d",
    writer: "lib/models/trash_item.dart",
    stamp: /'expireAt':\s*Timestamp\.fromDate\(expireAt\)/,
  },
  // BUT-2118 — one person's ballot document on a live menu. One writer: the
  // repository's `toFirestore`, which stamps it 60 days ahead on every write;
  // firestore.rules caps it at 91 days ahead.
  {
    group: "votes",
    field: "expireAt",
    retention: "60d",
    writer: "lib/repositories/firebase/firebase_menu_voting_repository.dart",
    stamp: /'expireAt':\s*Timestamp\.fromDate\(/,
  },
  // Parser-correction log rows hold text a user typed. One writer per group:
  // the model's `toFirestore`; firestore.rules caps it at 372 days ahead.
  {
    group: "parsing_corrections",
    field: "expireAt",
    retention: "365d",
    writer: "lib/models/parsing/parsing_correction.dart",
    stamp: /'expireAt':\s*correctionExpireAt\(\)/,
  },
  {
    group: "tag_overrides_log",
    field: "expireAt",
    retention: "365d",
    writer: "lib/models/tagging/tag_override_log_entry.dart",
    stamp: /'expireAt':\s*correctionExpireAt\(\)/,
  },
  // User feedback and the per-field parse-correction telemetry, 12 months.
  // firestore.rules makes the feedback stamp optional so an older build can
  // still send feedback; onFeedbackCreated stamps a row that arrives without one.
  {
    group: "feedback",
    field: "expireAt",
    retention: "365d",
    writer: "lib/repositories/firebase/firebase_feedback_repository.dart",
    stamp: /'expireAt':\s*Timestamp\.fromDate\(clock\.now\(\)\.add\(kFeedbackRetention\)\)/,
  },
  // Admin ingredient proposals: one year after a proposal is withdrawn
  // (Malin's decision 2026-11-02). Pending proposals carry no stamp.
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "365d",
    writer: "lib/repositories/firebase/firebase_ingredient_change_request_repository.dart",
    stamp: /'expireAt':\s*Timestamp\.fromDate\(/,
  },
  // The server's statuses: inReview and conflict 90 days, rejected 365.
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "90d",
    writer: "functions/src/admin/create-ingredient-change-pr.ts",
    stamp: /status: "inReview",(?:(?!return \{)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(/,
  },
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "90d",
    writer: "functions/src/admin/create-ingredient-change-pr.ts",
    stamp: /status: "conflict",(?:(?!return \{)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(now\.getTime\(\) \+ REVIEW_RETENTION_MS\)/,
  },
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/admin/create-ingredient-change-pr.ts",
    stamp: /status: "rejected",(?:(?!return \{)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(now\.getTime\(\) \+ REJECTED_RETENTION_MS\)/,
  },
  // Nutrition-review proposals (`kind: nutrition`): the same statuses from their own writer.
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "90d",
    writer: "functions/src/admin/nutrition-change-pr.ts",
    stamp: /const review = Timestamp\.fromMillis\(now\.getTime\(\) \+ REVIEW_RETENTION_MS\);[\s\S]*?status: "inReview",(?:(?!return \{)[\s\S])*?expireAt:\s*review\b/,
  },
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "90d",
    writer: "functions/src/admin/nutrition-change-pr.ts",
    stamp: /const review = Timestamp\.fromMillis\(now\.getTime\(\) \+ REVIEW_RETENTION_MS\);[\s\S]*?status: "conflict",(?:(?!return \{)[\s\S])*?expireAt:\s*review\b/,
  },
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/admin/nutrition-change-pr.ts",
    stamp: /status: "rejected",(?:(?!return \{)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(now\.getTime\(\) \+ REJECTED_RETENTION_MS\)/,
  },
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/admin/nutrition-change-pr.ts",
    stamp: /status: "applied",(?:(?!return \{)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(now\.getTime\(\) \+ APPLIED_RETENTION_MS\)/,
  },
  // The sync job's `applied` stamp, 365 days.
  {
    group: "ingredient_change_requests",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/admin/mark-applied-core.ts",
    stamp: /status: "applied",(?:(?!\}\);)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(/,
  },
  // One record per createIngredientChangePr run, 365 days.
  {
    group: "ingredient_change_runs",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/admin/create-ingredient-change-pr.ts",
    stamp:
      /collection\(Collections\.ingredientChangeRuns\)(?:(?!\}\);)[\s\S])*?expireAt:\s*Timestamp\.fromMillis\(/,
  },
  {
    group: "parse_corrections_v2",
    field: "expireAt",
    retention: "365d",
    writer: "functions/src/events/log-parse-correction.ts",
    stamp: /expireAt:\s*Timestamp\.fromMillis\(/,
  },
  // BUT-2452 — an unused guest-list invite. One writer: the admin repository's
  // `toFirestore`; firestore.rules caps it at 30 days ahead.
  {
    group: "signup_allowlist",
    field: "expireAt",
    retention: "30d",
    writer: "lib/repositories/firebase/firebase_signup_allowlist_repository.dart",
    stamp: /'expireAt':\s*Timestamp\.fromDate\(/,
  },
  // Hushållet del 3a — a recipe grant outlives the last week it opens by
  // `EXPIRE_GRACE_MS`.
  {
    group: "household_recipe_grants",
    field: "expireAt",
    retention: "last week + grace",
    writer: "functions/src/family/household-recipe-access.ts",
    stamp: /expireAt:\s*Timestamp\.fromMillis\(Math\.max\(lastUntil/,
  },
  // BUT-2799 — Vision SafeSearch verdict cache and appeal overrides, 180 days.
  {
    group: "safe_search_scans",
    field: "expireAt",
    retention: "180d",
    writer: "functions/src/storage/safe-search.ts",
    stamp: /expireAt:\s*safeSearchExpireAt\(\)/,
  },
];

/**
 * The SET, not just the count. A count catches a `--force` prune (net loss),
 * which is the main threat — but it stays green when one entry is deleted and
 * another added in the same edit. Since the groups are named anyway, asserting
 * the set costs nothing and catches the swap too.
 *
 * Verified against production 2026-07-31 (`gcloud firestore fields ttls list`):
 * the 2 entries BUT-1699 added went from absent to present after its deploy — which is also the
 * empirical proof that declaring in this file is what creates a policy. The 4
 * BUT-1792 entries have NOT been checked against a project, and neither has the
 * BUT-2046 one: they are declared here and become real on the next
 * `firebase deploy --only firestore:indexes`. Do not extend the 2026-07-31
 * verification to cover them.
 */
const EXPECTED_TTL_GROUPS = [
  "activeUsers",
  "deletion_audit_logs",
  "dismissals",
  "engagements",
  "erasures_in_progress",
  "feedback",
  "household_recipe_grants",
  "ingredient_change_requests",
  "ingredient_change_runs",
  "ingredients",
  "llm_response_samples",
  "mfa_recovery_attempts",
  "moderation_appeals",
  "moderation_decisions",
  "notification_delivery",
  "notification_engagement",
  "notification_history",
  "notification_opened_events",
  "notification_send_events",
  "overwritten_versions",
  "parse_corrections_v2",
  "parse_events",
  "pool_velocity_days",
  "parsing_corrections",
  "report_evidence",
  "report_history",
  "report_processing_markers",
  "reports",
  "rate_limits",
  "recipe_suggestions",
  "safe_search_scans",
  "scheduled_notifications",
  "signup_allowlist",
  "system_ip_audit_caps",
  "tag_overrides_log",
  "trash",
  "views",
  "votes",
].sort();

function ttlPoliciesDeclared(): void {
  const overrides = loadOverrides();

  for (const target of TARGETS) {
    const match = overrides.find(
      (o) => o.collectionGroup === target.group && o.ttl === true,
    );

    record(
      `${target.group} declares a TTL policy on ${target.field} (${target.retention}, written by ${target.writer})`,
      match !== undefined && match.fieldPath === target.field,
      match === undefined
        ? "no fieldOverride with ttl:true — nothing deletes this collection, and its rows have accumulated since the feature shipped"
        : `fieldPath=${match.fieldPath}, writer stamps '${target.field}' (a TTL policy names ONE field; the wrong name arms a policy that deletes nothing)`,
    );
  }

  // A TTL policy is only meaningful if the writer actually STAMPS the field it
  // names — a rename on either side silently inerts the policy with no error
  // anywhere, which is the whole failure mode this ticket exists to end.
  //
  // This must match the WRITE, not the prose. A `src.includes("expireAt")`
  // check was tried first and is VACUOUS: both writers name the field five
  // times in their own docstrings, so renaming the actually-written key to
  // `expiresAt` left the suite 5/5 green (proven by mutation, 2026-07-31).
  // Anchor on the assignment shape instead — `target.stamp`, per writer.
  for (const target of TARGETS) {
    const writerPath = path.resolve(__dirname, "..", "..", "..", target.writer);
    const src = fs.existsSync(writerPath)
      ? fs.readFileSync(writerPath, "utf8")
      : "";
    record(
      `${target.writer} actually STAMPS ${target.field} for ${target.group} (not merely mentions it)`,
      target.stamp.test(src),
      src === ""
        ? `writer not found at ${target.writer} — the path moved, so this policy may now target a field nothing stamps`
        : `no assignment matching ${target.stamp} found — if the key was renamed, the declared policy is now inert`,
    );
  }

  // Two queries compare an expiry field directly. All other TTL timestamps
  // are written for expiry alone. Keep the two query indexes explicit.
  const queried = new Set(["signup_allowlist", "deletion_audit_logs"]);
  for (const field of overrides.filter(o => o.ttl === true)) {
    const expected = queried.has(field.collectionGroup)
      ? [{ order: "ASCENDING", queryScope: "COLLECTION" }] : [];
    record(
      `only the expiry indexes used by queries remain on ${field.collectionGroup}`,
      JSON.stringify(field.indexes) === JSON.stringify(expected),
      JSON.stringify(field.indexes),
    );
  }
  record("audit logs use the timestamp retention job and no obsolete TTL",
    overrides.some(o => o.collectionGroup === "audit_logs" &&
      o.fieldPath === "expireAt" && o.ttl === false && o.indexes?.length === 0));

  const declared = overrides
    .filter((o) => o.ttl === true)
    .map((o) => o.collectionGroup)
    .sort();

  const missing = EXPECTED_TTL_GROUPS.filter((g) => !declared.includes(g));
  const unexpected = declared.filter((g) => !EXPECTED_TTL_GROUPS.includes(g));

  record(
    `exactly these ${EXPECTED_TTL_GROUPS.length} collection groups declare a TTL policy (the --force-deploy tripwire)`,
    missing.length === 0 && unexpected.length === 0,
    [
      missing.length > 0
        ? `MISSING: ${missing.join(", ")} — a deploy would switch retention OFF for these, silently. That is the bug, not this test.`
        : "",
      unexpected.length > 0
        ? `NOT IN THE LIST: ${unexpected.join(", ")} — if you deliberately added a policy, add it to EXPECTED_TTL_GROUPS in the same edit.`
        : "",
    ]
      .filter(Boolean)
      .join(" | "),
  );
}

/**
 * BUT-1996. A TTL policy binds a collection-group ID, not a path, so the
 * policy declared for the shared `ingredients` catalogue also covers
 * `users/{uid}/ingredients` — the user's own library, which is kept until
 * account deletion. It deletes nothing there only because no writer of that
 * subcollection stamps the policy's field. This pins that.
 *
 * The writers are discovered, not listed. On the Dart side every file under
 * lib/ that names the `ingredients` collection is checked, plus the model the
 * repositories serialise: a repository on `UserScopedFirebaseRepository` names
 * only `.ingredients`, because the base class adds `users/{uid}`. On the TS side
 * a file under functions/src is flagged when it reaches the subcollection
 * (a `collectionGroup("ingredients")`, or a `users` doc chained into
 * `.collection("ingredients")`) and also writes the field; the shared catalogue
 * writers stamp it legitimately through `db.collection("ingredients")`.
 */
const USER_INGREDIENT_MODEL = "lib/models/tagging/ingredient_data.dart";

function listFiles(dir: string, ext: string): string[] {
  const out: string[] = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...listFiles(full, ext));
    else if (entry.name.endsWith(ext)) out.push(full);
  }
  return out;
}

function userIngredientsCarryNoTtlField(): void {
  const repoRoot = path.resolve(__dirname, "..", "..", "..");
  const policy = loadOverrides().find(
    (o) => o.collectionGroup === "ingredients" && o.ttl === true,
  );
  if (policy === undefined) {
    // No policy on the group means nothing to arm; the set assertion above
    // already reports the missing entry.
    return;
  }
  const field = policy.fieldPath;

  const relative = (file: string): string =>
    path.relative(repoRoot, file).split(path.sep).join("/");
  const namesIngredients = /FirestoreCollections\.ingredients\b|collection\(\s*['"]ingredients['"]\s*\)/;
  const writers = listFiles(path.join(repoRoot, "lib"), ".dart")
    .filter((file) => namesIngredients.test(fs.readFileSync(file, "utf8")))
    .map(relative);

  record(
    "the users/{uid}/ingredients writer is found (the scan below is not vacuous)",
    writers.includes(
      "lib/repositories/firebase/firebase_user_ingredient_repository.dart",
    ),
    `found: ${writers.join(", ") || "none"} — if the repository moved or stopped naming FirestoreCollections, fix the discovery rather than this check`,
  );

  // A quoted key is how Dart writes a map field; a bare identifier in prose
  // or a variable name is not a write.
  const quotedKey = new RegExp(`['"]${field}['"]`);
  for (const file of [...writers, USER_INGREDIENT_MODEL]) {
    const src = fs.readFileSync(path.join(repoRoot, file), "utf8");
    record(
      `${file} writes no '${field}' key, so the ingredients TTL cannot reach users/{uid}/ingredients`,
      !quotedKey.test(src),
      `'${field}' is the field the collection-group TTL on \`ingredients\` deletes by, and that policy also covers users/{uid}/ingredients — stamping it there deletes the user's own ingredients. Use another field name.`,
    );
  }

  const reachesSubcollection = new RegExp(
    String.raw`collectionGroup\(\s*["']ingredients["']\s*\)` +
      "|" +
      String.raw`collection\(\s*["']users["']\s*\)[^;]*?\.collection\(\s*["']ingredients["']\s*\)`,
  );
  const writesField = new RegExp(String.raw`\b${field}\s*:|["']${field}["']`);
  const tsWriters = listFiles(path.join(repoRoot, "functions", "src"), ".ts")
    .filter((file) => !file.includes(`${path.sep}__tests__${path.sep}`))
    .filter((file) => {
      const src = fs.readFileSync(file, "utf8");
      return reachesSubcollection.test(src) && writesField.test(src);
    })
    .map(relative);
  record(
    `no Cloud Functions file reaches users/{uid}/ingredients and writes '${field}'`,
    tsWriters.length === 0,
    `found: ${tsWriters.join(", ")} — the ingredients TTL would delete the user's own rows this file stamps`,
  );
}

function main(): void {
  ttlPoliciesDeclared();
  userIngredientsCarryNoTtlField();

  let failed = 0;
  for (const r of results) {
    if (r.passed) {
      console.log(`  PASS  ${r.name}`);
    } else {
      failed += 1;
      console.log(`  FAIL  ${r.name}`);
      if (r.reason) console.log(`        ${r.reason}`);
    }
  }
  console.log(
    `\nTTL policy declarations: ${results.length - failed}/${results.length} passing.`,
  );
  if (failed > 0) process.exit(1);
}

main();
