/**
 * BUT-760 (server half): CI guard for App Check enforcement on user-facing
 * `onCall` callables.
 *
 * Why a source-scanning guard rather than a runtime test:
 *   `enforceAppCheck` is a deploy-time option baked into the function
 *   definition by the Firebase Functions SDK; there's no public runtime API to
 *   read it back off an exported callable. A grep-style guard over the source
 *   is the cheapest reliable way to keep the policy from silently regressing
 *   when someone adds a new callable.
 *
 * The contract this enforces:
 *   1. Every callable classified USER_FACING must declare
 *      `enforceAppCheck: true`.
 *   2. ADMIN / internal callables are explicitly exempt (admin custom-claim
 *      gated, scheduled-trigger siblings, or one-shot migrations). They are
 *      listed so the exemption is a conscious decision, not an oversight.
 *   3. Any `export const X = onCall(...)` in `functions/src` that is in NEITHER
 *      list fails the guard — forcing whoever adds a new callable to classify
 *      it. This is the "new unflagged user-facing onCall" trip-wire the ticket
 *      asks for.
 *
 * App Check is "Unenforced" in the console today, so the flag is inert (no live
 * blocking) until the mobile-attestation roll-out flips it to Enforce. The
 * guard keeps the server half correct ahead of that flip.
 *
 * Run with: npx ts-node src/__tests__/app-check-enforcement.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";

const SRC_ROOT = path.resolve(__dirname, "..");

/**
 * User-facing callables: reachable from the Flutter/web client by an ordinary
 * authenticated user. These MUST carry `enforceAppCheck: true`.
 */
const USER_FACING: ReadonlySet<string> = new Set([
  "structureRecipe", // llm/structure-recipe.ts — recipe parse/enhance
  "shadowCompareImport", // llm/shadow-compare-import.ts — parser shadow comparison
  "ocrRecipeImage", // llm/ocr-recipe-image.ts — image OCR
  "fetchYoutubeVideo", // import/fetch-youtube-video.ts — BUT-2609 a YouTube video's title and description
  "logWebError", // events/log-web-error.ts — web error reporter
  "logSignInFailure", // events/log-sign-in-failure.ts — failed Google/Apple sign-in (BUT-2502)
  "logParseEvent", // events/log-parse-event.ts — import telemetry
  "logParseCorrection", // events/log-parse-correction.ts — import telemetry
  "requestAccountDeletion", // account/request-account-deletion.ts
  "scheduleAccountDeletion", // account/account-deletion-schedule.ts (BUT-950)
  "cancelAccountDeletion", // account/account-deletion-schedule.ts (BUT-950)
  "exportAuditLogs", // exports/audit-logs.ts — GDPR Article 15 export
  "exportMfaRecoveryData", // exports/mfa-recovery-data.ts — Art. 15 for backup codes (BUT-2142)
  "exportSharedResidue", // exports/shared-residue.ts — BUT-1747 GDPR Article 15 export
  "exportCommentReactions", // exports/comment-reactions.ts — BUT-2318 GDPR Article 15 export
  "exportModerationAppeals", // exports/moderation-appeals.ts — BUT-2353 GDPR Article 15 export
  "exportErasureResidue", // exports/erasure-residue/index.ts — BUT-2414 GDPR Article 15 export
  "getMyReportOutcomes", // moderation/my-report-outcomes.ts — BUT-2222 a reporter's own decisions
  "getMyContentDecisions", // moderation/my-content-decisions.ts — BUT-2353 decisions about the caller's content
  "submitAppeal", // moderation/submit-appeal.ts — BUT-2353 a party appeals a decision
  "listOpenAppeals", // moderation/list-open-appeals.ts — BUT-2353 requireAdmin, called from the app's moderator screen
  "answerAppeal", // moderation/answer-appeal.ts — BUT-2353 requireAdmin, called from the app's moderator screen
  "getQuarantinedImages", // storage/quarantine-review.ts — BUT-818 requireAdmin, called from the moderator's appeal card
  "listClosedReports", // moderation/list-closed-reports.ts — BUT-1528 requireAdmin, called from the app's moderator screen
  "closeReportedRecipeLink", // moderation/close-recipe-link.ts — BUT-681 requireAdmin, called from the app's moderator screen (enforceAppCheck: true)
  "reopenReport", // moderation/reopen-report.ts — BUT-1528 requireAdmin, called from the app's moderator screen
  "adminInspectPool", // admin/pool-moderation.ts — BUT-1517 requireAdmin, called from the app's admin pool view
  "adminSetPoolQuarantine", // admin/pool-moderation.ts — BUT-1517 requireAdmin, called from the app's admin pool view
  "freezeReportEvidence", // moderation/freeze-report-evidence.ts — BUT-2329 requireAdmin, called from the app's moderator screen
  "createIngredientChangePr", // admin/create-ingredient-change-pr.ts — requireAdmin, called from the admin web's Förslag tab
  "recordNotificationOpened", // notifications/record-notification-opened.ts
  "sendNotification", // notifications/send-notification.ts
  "sendNotificationBatch", // notifications/send-notification.ts
  "verifySignupAge", // account/verify-signup-age.ts — signup age gate (enforceAppCheck: true)
  "finishGuestUpgrade", // account/finish-guest-upgrade.ts — BUT-920 guest upgrade sets the age claim (enforceAppCheck: true)
  "acceptFriendRequest", // social/accept-friend-request.ts — friend accept (enforceAppCheck: true)
  "acceptGroupInvitation", // social/accept-group-invitation.ts — BUT-2265 join a group (enforceAppCheck: true)
  "sendGroupInvitations", // social/send-group-invitations.ts — BUT-2270 invite several to a group (enforceAppCheck: true)
  "sendListInvitations", // social/send-list-invitations.ts — BUT-2089 invite friends to a shared list (enforceAppCheck: true)
  "acceptListInvitation", // social/accept-list-invitation.ts — BUT-2089 take a shared-list seat (enforceAppCheck: true)
  "sendRecipeInvitations", // social/send-recipe-invitations.ts — invite people and groups to a recipe (enforceAppCheck: true)
  "shareRecipeCopies", // social/share-recipe-copies.ts — send a recipe as a copy of its own (enforceAppCheck: true)
  "acceptRecipeInvitation", // social/accept-recipe-invitation.ts — take the reading copy (enforceAppCheck: true)
  "endRecipeInvitation", // social/end-recipe-invitation.ts — take an invitation back, or leave (enforceAppCheck: true)
  "createRecipeLink", // social/recipe-link.ts — BUT-681 open a link anyone can read a recipe with (enforceAppCheck: true)
  "closeRecipeLink", // social/recipe-link.ts — BUT-681 turn that link off (enforceAppCheck: true)
  "getLinkedRecipe", // social/get-linked-recipe.ts — BUT-681 read the recipe behind an open link (enforceAppCheck: true)
  "findUserByEmail", // social/find-user-by-email.ts — BUT-2264 friend search by exact address (enforceAppCheck: true)
  "joinGroupHousehold", // family/join-group-household.ts — BUT-2267 join a group's household (enforceAppCheck: true)
  "startHouseholdWeek", // family/start-household-week.ts — BUT-2561 move the group's coming weeks into the household's week (enforceAppCheck: true)
  "setHomeHousehold", // family/set-home-household.ts — hushållet del 5c, the "Mitt hem" choice and its week copy (enforceAppCheck: true)
  "setHouseholdRecipeShare", // family/set-household-recipe-share.ts — BUT-2561 del 3b share one's recipes with a household (enforceAppCheck: true)
  "mergeOwnPantryIntoHousehold", // family/merge-own-pantry.ts — BUT-2561 del 4 move one's own pantry into the household's (enforceAppCheck: true)
  "mergeOwnMealBoxesIntoHousehold", // family/merge-own-meal-boxes.ts — BUT-2561 del 4 move one's own meal boxes into the household's (enforceAppCheck: true)
  "handOverGroup", // groups/hand-over-group.ts — BUT-2321 owner hands a group to a member (enforceAppCheck: true)
  "setProfileSearchability", // social/set-profile-searchability.ts — minor search opt-in (enforceAppCheck: true)
  "countUsage", // analytics/usage-counter.ts — daily totals of one question's answers (enforceAppCheck: true)
  // BUT-1838: the chat-group membership callables. They replaced
  // `leaveGroupConversation`, which is deleted — its entry went with it, and
  // the guard's second assertion (a USER_FACING name with no matching onCall)
  // is what would have caught leaving it behind.
  "createChatGroup", // groups/create-chat-group.ts — create a chat group (enforceAppCheck: true)
  "addChatGroupMembers", // groups/add-chat-group-members.ts — admin-only member add (enforceAppCheck: true)
  "removeChatGroupMember", // groups/remove-chat-group-member.ts — leave / admin removal (enforceAppCheck: true)
  "ensureCategoryChat", // groups/ensure-category-chat.ts — BUT-1856 meal-vote chat reuse (enforceAppCheck: true)
  "setGroupRecurringDayRules", // groups/set-group-recurring-day-rules.ts — BUT-2490 group admin saves the fixed days (enforceAppCheck: true)
  "generateMfaBackupCodes", // account/mfa-backup-codes.ts — P6-U09 ten one-time backup codes (enforceAppCheck: true)
  "recoverWithMfaBackupCode", // account/mfa-backup-codes.ts — P6-U09 sign-in with a backup code (enforceAppCheck: true, consumeAppCheckToken: true)
  "clearMfaBackupCodes", // account/mfa-backup-codes.ts — P6-U09 delete the codes after MFA is switched off (enforceAppCheck: true)
  "submitFoodCorrection", // analytics/food-corrections.ts — BUT-2483 what a food is, without a name
  "resolveFoodCorrection", // analytics/food-corrections.ts — BUT-2483 requireAdmin, called from the app's admin view
  "issueSignInPass", // account/sign-in-pass.ts — BUT-2590 password re-check on an unverified account
  "revokeOtherSessions", // account/revoke-other-sessions.ts — BUT-2481 sign out every other device (enforceAppCheck: true, consumeAppCheckToken: true)
]);

/**
 * Admin / internal callables: gated behind an admin custom claim
 * (`requireAdmin` / `token.admin`) or a one-shot migration. Not reachable by
 * ordinary users; App Check would add friction for the admin console / ops
 * scripts without a matching threat reduction. Exempt by design — but listed
 * so the exemption is explicit.
 */
const ADMIN_EXEMPT: ReadonlySet<string> = new Set([
  "bulkMarkForRetagging", // admin/bulk-retag.ts — admin claim
  "getRetagStatus", // admin/bulk-retag.ts — admin claim
  "seedSiteConfigs", // admin/seed-site-configs.ts — admin claim
  "getSiteConfigStats", // admin/seed-site-configs.ts — admin claim
  "getCorrectionStats", // analytics/analyze-corrections.ts — requireAdmin
  "getUnmatchedIngredientStats", // analytics/track-unmatched-ingredients.ts
  "getAuditLogStats", // cleanup/cleanup-audit-logs.ts — requireAdmin
  "getDeletedIngredientStats", // cleanup/cleanup-deleted-ingredients.ts
  "backfillRecipeCommentsDenorm", // migrations/ — one-shot admin migration
  "reviewLearnedAlias", // analytics/review-learned-alias.ts — requireAdmin (BUT-1468 alias review)
  "revokeLearnedAlias", // analytics/review-learned-alias.ts — requireAdmin (BUT-1468 alias undo)
  "backfillCanonicalRatings", // migrations/backfill-canonical-ratings.ts — requireAdmin one-shot backfill
]);

interface CallableDecl {
  name: string;
  file: string;
  /** Source slice from `onCall(` to the start of the handler body. */
  optionsSlice: string;
}

/**
 * Recursively collect every `.ts` file under `dir`, skipping the test
 * directory and `node_modules`.
 */
function collectSourceFiles(dir: string): string[] {
  const out: string[] = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name === "__tests__" || entry.name === "node_modules") continue;
      out.push(...collectSourceFiles(full));
    } else if (entry.name.endsWith(".ts")) {
      out.push(full);
    }
  }
  return out;
}

/**
 * Extract every `export const NAME = onCall(...)` declaration and the source
 * slice spanning its options object (from `onCall(` up to the first `async`,
 * which begins the handler — options always precede the handler arg).
 */
function extractCallables(source: string, file: string): CallableDecl[] {
  const decls: CallableDecl[] = [];
  const re = /export\s+const\s+(\w+)\s*=\s*onCall\b/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(source)) !== null) {
    const name = m[1];
    const start = m.index;
    // The handler is always an `async (...)`; the options object (if any) is
    // everything between `onCall(` and that `async`. Single-arg form has no
    // `enforceAppCheck` and will (correctly) fail the user-facing check.
    const asyncIdx = source.indexOf("async", start);
    const slice =
      asyncIdx > start ? source.slice(start, asyncIdx) : source.slice(start, start + 200);
    decls.push({ name, file, optionsSlice: slice });
  }
  return decls;
}

function declares(slice: string): boolean {
  // Tolerate whitespace variations: `enforceAppCheck:true`, `: true`, etc.
  return /enforceAppCheck\s*:\s*true/.test(slice);
}

const sourceFiles = collectSourceFiles(SRC_ROOT).filter(
  (f) => !f.includes("rate_limiter") // middleware: docs an example onCall in a comment
);

/**
 * Strip block (`/* *​/`) and line (`//`) comments so a doc-comment example
 * like the one in `rate_limiter.ts` can't be mistaken for a real declaration.
 * Crude but sufficient — we only need it to not match `onCall` inside prose;
 * string literals containing `//` are not a realistic source of false onCall
 * matches.
 */
function stripComments(source: string): string {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/^\s*\/\/.*$/gm, "");
}

const allDecls: CallableDecl[] = [];
for (const file of sourceFiles) {
  const source = stripComments(fs.readFileSync(file, "utf8"));
  allDecls.push(...extractCallables(source, file));
}

const cases: UnitCase[] = [];

// 1. Every user-facing callable carries the flag.
for (const decl of allDecls) {
  if (!USER_FACING.has(decl.name)) continue;
  cases.push({
    name: `user-facing ${decl.name} declares enforceAppCheck: true`,
    fn: () => {
      assertEqual(
        declares(decl.optionsSlice),
        true,
        `${decl.name} (${path.relative(SRC_ROOT, decl.file)}) is user-facing but missing enforceAppCheck: true`
      );
    },
  });
}

// Callables that spend the App Check token (replay protection): the option
// and the `alreadyConsumed` refusal in the handler are two lines that each need
// a pin, and a missing one fails open.
const CONSUMING = ["recoverWithMfaBackupCode", "revokeOtherSessions"];
for (const name of CONSUMING) {
  const decl = allDecls.find((d) => d.name === name);
  cases.push({
    name: `${name} declares consumeAppCheckToken: true and refuses alreadyConsumed`,
    fn: () => {
      if (!decl) throw new Error(`${name} not found`);
      assertEqual(
        /consumeAppCheckToken\s*:\s*true/.test(decl.optionsSlice),
        true,
        `${name} must declare consumeAppCheckToken: true`
      );
      const source = fs.readFileSync(decl.file, "utf8");
      assertEqual(
        /alreadyConsumed\s*===\s*true/.test(stripComments(source)),
        true,
        `${name} must refuse a token whose alreadyConsumed is true`
      );
    },
  });
}

// 2. Every discovered callable is classified (the new-onCall trip-wire).
cases.push({
  name: "every onCall callable is classified (user-facing or admin-exempt)",
  fn: () => {
    const unclassified = allDecls
      .filter((d) => !USER_FACING.has(d.name) && !ADMIN_EXEMPT.has(d.name))
      .map((d) => `${d.name} (${path.relative(SRC_ROOT, d.file)})`);
    assertEqual(
      unclassified.length,
      0,
      `Unclassified onCall callable(s) found — add to USER_FACING (with enforceAppCheck: true) or ADMIN_EXEMPT in this guard: ${unclassified.join(", ")}`
    );
  },
});

// 3. Sanity: every name we declared user-facing was actually found in source
//    (catches a rename that would otherwise silently drop a callable from the
//    guard while leaving a stale entry here).
cases.push({
  name: "every USER_FACING entry maps to a real onCall declaration",
  fn: () => {
    const found = new Set(allDecls.map((d) => d.name));
    const missing = [...USER_FACING].filter((n) => !found.has(n));
    assertEqual(
      missing.length,
      0,
      `USER_FACING lists name(s) with no matching onCall in source (renamed/removed?): ${missing.join(", ")}`
    );
  },
});

void runTests("BUT-760 App Check enforcement guard", cases);
