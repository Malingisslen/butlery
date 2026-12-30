/**
 * Cloud Functions for Butlery Application
 *
 * Rating Aggregation System:
 * - Automatically maintains denormalized rating statistics in recipe documents
 * - Triggers on rating create/update/delete operations
 * - Calculates: ratingCount, averageRating, ratingDistribution, lastRatedAt
 * - Prevents N+1 query problems and ensures O(1) rating stat access
 *
 * LLM Services (Vertex AI / Gemini):
 * - structureRecipe: Extract structured recipe from text
 * - ocrRecipeImage: Extract recipe from images using vision AI
 */

import { setGlobalOptions } from "firebase-functions/v2/options";
import { onDocumentCreated, onDocumentUpdated, onDocumentDeleted, onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/logger";
import { initializeApp } from "firebase-admin/app";
import { scheduleRatingAggregation } from "./ratings/rating-aggregation";
import {
  mirrorRatingToPool,
  POOL_MIRROR_TRIGGER_PATH,
  RatingDoc,
} from "./ratings/canonical-rating-aggregation";
import {
  schedulePoolAggregation,
  POOL_EVENT_TRIGGER_PATH,
} from "./ratings/pool-aggregation";
import {
  isProfileRating,
  shouldRecomputeOnFamilyRatingUpdate,
} from "./ratings/family-rating-recompute";
import type { DocumentData } from "firebase-admin/firestore";
import { isValidDocId } from "./shared/valid-doc-id";
import { changesFamilyCard, refreshFamilyCard } from "./family/family-card-sync";
import { logCascadeAbandoned } from "./shared/cascade-abandoned";
import { isCascadeEventExpired } from "./shared/with-timeout";

// `maxInstances` here is not performance tuning — it is what makes the project
// deployable at all. Leaving the ceiling unset does not mean "no reservation":
// it means the platform default of 100 per function, and the 2026-08-17 deploy
// failed on 53 of them with "Quota exceeded for total allowable CPU per project
// per region" — each one surfacing the symptom as `Container Healthcheck
// failed`, which reads like broken code and is not. (The service COUNT is
// deliberately not written here: nothing asserts it, so it goes stale by
// ADDITION every time an export lands, with its own bytes untouched.)
//
// HOW the quota is accounted is NOT established, and the obvious model is
// FALSE. This comment used to say Cloud Run admits a revision only if
// `cpu x maxInstances` summed across every service in the region fits the
// quota. Under that model nothing would deploy at any ceiling, because the
// configured sum exceeds the quota many times over — `deploy-manifest.test.ts`
// DERIVES and prints both numbers on every run rather than stating them here,
// so the falsification cannot go stale. Do not write a "how many fit per
// deploy" number either — nobody has reconciled the accounting, and
// `deploy-firebase.yml` deploys one function per `firebase deploy` precisely
// because the number is unknown. (`cloud-functions-specialist.knowledge.archive.md`
// carries the measurement trail; `tasks/` is disposable and is not the record.)
//
// This is a cap on INSTANCES, not on in-flight requests: `concurrency` is a
// separate option that defaults to 80 at cpu >= 1, so the real ceiling per
// function is ~240 simultaneous requests, not 3. A function that genuinely
// needs more raises `maxInstances` in its OWN options object, which wins over
// this one key-by-key. Raising it globally re-arms the same wall, and the wall
// is invisible until a deploy is already half-applied.
//
// LOWERED 10 -> 3 on 2026-08-27. At 10 the ceiling was still binding in
// practice: `CpuAllocPerProjectRegion` for europe-west1 is 20000 milli vCPU,
// and a two-function deploy failed on it — run 33043799598, targets
// `guardDuplicateMessage` and `syncConversationLastMessage`, both UPDATES, both
// "Container Healthcheck failed. Quota exceeded" — while one at a time worked.
// A quota increase is not available: the API answers
// `ineligibilityReason: NOT_ENOUGH_USAGE_HISTORY`.
//
// THE TWO INGREDIENT CASCADES ARE EXEMPT AND MUST STAY EXEMPT. They declare
// `concurrency: 1`, so one instance drains one event at a time, each for up to
// `CASCADE_TIMEOUT_SECONDS` (540s), and `isCascadeEventExpired` abandons an
// event older than `CASCADE_MAX_EVENT_AGE_MS` (1h) measured from `event.time`
// — which every event in one admin batch shares, so a 500-row sync races ONE
// window rather than 500. Drain capacity in it is on the order of
// `maxInstances x 3600/540`: roughly 66 at 10, roughly 20 at 3.
//
// That figure is a FLOOR, not an estimate, and it is bounded on neither side:
// 540s is the most an event may hold an instance (the in-code guard fires at
// `CASCADE_TIMEOUT_MS`, 500s) while a real event finishes in seconds, and
// pushing the other way a saturated ceiling returns 429s that Eventarc retries
// with backoff. So it cannot carry a verdict — 66 does not clear "hundreds"
// either. What it does support is the comparison: 3 is worse than 10 by 3.3x
// on every reading of the model, on a path whose failure is silent. Hence the
// override back to 10, registered in `ALLOWED_OVERRIDES` in
// `deploy-manifest.test.ts`.
//
// Does NOT reach `onUserDeleted`: that is a gen1 auth trigger, which v2
// `setGlobalOptions` cannot configure — verified in the compiled manifest,
// where it is the one export reporting `platform: "gcfv1"`. Gen1 is understood
// not to draw on the Cloud Run CPU pool this cap protects, so it is left out of
// the arithmetic above; that part is a platform property, not something the SDK
// or this repo can prove.
setGlobalOptions({ region: "europe-west1", maxInstances: 3 });

initializeApp();

// LLM Functions - Vertex AI / Gemini integration
export { structureRecipe } from "./llm/structure-recipe";
export { shadowCompareImport } from "./llm/shadow-compare-import";
export { ocrRecipeImage } from "./llm/ocr-recipe-image";

// BUT-2609: a YouTube video's title and description, from the YouTube Data API.
export { fetchYoutubeVideo } from "./import/fetch-youtube-video";

// GDPR Article 15 Right of Access — server-side export of admin-only data
// (BUT-770). The audit_logs collection is unreadable by users at the rules
// layer (BUT-424 tampering-detection invariant); this callable runs under
// Admin SDK to satisfy the user's right to access their own actor history.
export { exportAuditLogs } from "./exports/audit-logs";
// BUT-2142 (E1): Art. 15 for the backup codes — counts, never hashes.
export { exportMfaRecoveryData } from "./exports/mfa-recovery-data";
// BUT-1747: shared shopping data the client SDK cannot read — lists the user
// has left and `shared_content` item rows.
export { exportSharedResidue } from "./exports/shared-residue";
// BUT-2318: the user's own emoji reactions on comments, by id and key only.
export { exportCommentReactions } from "./exports/comment-reactions";
// BUT-2353: the requester's own appeals on moderation decisions.
export { exportModerationAppeals } from "./exports/moderation-appeals";
// BUT-2414: what account erasure deletes or anonymises.
export { exportErasureResidue } from "./exports/erasure-residue";

// Storage upload moderation (BUT-780): magic-byte verification of every
// `onObjectFinalized` event so a spoofed Content-Type can't slip an SVG
// or executable past the Storage rule's contentType allow-list.
export { moderateUpload } from "./storage/moderate-upload";
// BUT-818: a granted appeal restores a stopped image; the moderator sees it first.
export { onImageAppealAnswered } from "./storage/quarantine-restore";
export { getQuarantinedImages } from "./storage/quarantine-review";

// BUT-778: server-side conversation.lastMessage sync. Replaces the deprecated
// client-side ConversationAutoHealerModule, which spawned ~50 per-conversation
// `messages` listeners per active user. CF triggers once per message
// create/update/delete and updates the parent conversation atomically.
export { syncConversationLastMessage } from "./messaging/sync-conversation-last-message";

// BUT-1626 (BUT-674): group-conversation minor-safety gate. Removes a minor who
// was added to a group by a non-friend — the group backstop for the 1:1 DM gate
// that firestore.rules enforces (rules can't iterate a group participant list).
export { enforceGroupMinorMembership } from "./messaging/enforce-group-minor-membership";

// BUT-1838: chat groups. Membership lives on a shared `chat_groups` document
// that no client may write, so every add/remove goes through one of the
// callables below — which is what lets the minor-membership gate run at INVITE time
// instead of once, at chat creation, as an after-the-fact trigger. Replaces
// `leaveGroupConversation` (BUT-1788), deleted in the same change rather than
// left beside them: two homes for one membership operation is the failure
// BUT-1795 records.
export { createChatGroup } from "./groups/create-chat-group";
export { addChatGroupMembers } from "./groups/add-chat-group-members";
export { removeChatGroupMember } from "./groups/remove-chat-group-member";
// BUT-2490: a group admin saves the group's recurring-day rules. It writes no
// membership field.
export { setGroupRecurringDayRules } from "./groups/set-group-recurring-day-rules";
// BUT-1856: the meal-vote poll's entry point. Resolve-or-create, so a social
// group gets ONE chat instead of one per poll. It creates through
// `createChatGroupWithDeps`, so the gate above binds it too.
export { ensureCategoryChat } from "./groups/ensure-category-chat";

// Cleanup Functions - Event-triggered
export { onRecipeDeleted } from "./cleanup/cleanup-recipe-storage";
export { onTrashItemDeleted } from "./cleanup/cleanup-trash-storage";
export {
  onRecipeCommentDeleted,
  onCookSnapDeleted,
} from "./cleanup/cleanup-row-images";

export { getAuditLogStats } from "./cleanup/cleanup-audit-logs";
export { getDeletedIngredientStats } from "./cleanup/cleanup-deleted-ingredients";

// Social Cleanup - User deletion and moderation
export { onUserDeleted } from "./cleanup/on-user-deleted";

// BUT-788: server-side account-deletion callable. Replaces the prior
// client-side `firebaseAuth.user.delete()` + 30-collection Flutter cascade.
// Runs own-data cleanup under Admin SDK, then calls `getAuth().deleteUser`
// which triggers `onUserDeleted` for cross-user cleanup.
export { requestAccountDeletion } from "./account/request-account-deletion";
export {
  scheduleAccountDeletion,
  cancelAccountDeletion,
} from "./account/account-deletion-schedule";

// BUT-1386 (ADR-0002): authoritative server-side age enforcement. Only writer
// of `birthYear` + the `ageCompliant` custom claim that gates the UGC paths.
export { verifySignupAge } from "./account/verify-signup-age";
// BUT-920: sets the claim verifySignupAge withholds from a guest, once the
// guest has linked a password to the same uid.
export { finishGuestUpgrade } from "./account/finish-guest-upgrade";
// BUT-2452 (ADR-0034): the guest list. Identity Platform blocking functions;
// the CLI registers them as the project's beforeCreate/beforeSignIn triggers.
export {
  beforeCreateAllowlist,
  beforeSignInAllowlist,
} from "./account/signup-allowlist";

// P6-U09: backup codes for two-step verification. Hashes only, server-only
// collection; recovery proves the password server-side before any code.
export {
  generateMfaBackupCodes,
  recoverWithMfaBackupCode,
  clearMfaBackupCodes,
} from "./account/mfa-backup-codes";

// BUT-2481: sign out every other device of a Google/Apple account.
export { revokeOtherSessions } from "./account/revoke-other-sessions";

// BUT-2590: lets a signed-in, unverified account confirm its password.
export { issueSignInPass } from "./account/sign-in-pass";

// Social - Profile propagation
export { onProfileUpdated } from "./social/on-profile-updated";
// Steg 10E: the profile copy of a recipe its owner chose to show.
export { syncPublicRecipe } from "./recipes/sync-public-recipe";

// Pre-release audit B1: server-side friend-request acceptance. Moves the
// mutual friend-doc write off the client so the friends-write rule can be
// tightened to owner-only — closing a hole where a stranger could insert
// themselves into a victim's friends list and read private cook_snaps.
export { acceptFriendRequest } from "./social/accept-friend-request";

// BUT-2265: joining a group. The group rules admit only the owner and existing
// members, so an invitee's own write was always refused.
export { acceptGroupInvitation } from "./social/accept-group-invitation";

// BUT-2270: a group's invitations in one call. The client's one-per-10-seconds
// limit on social requests dropped every invitation after the first.
export { sendGroupInvitations } from "./social/send-group-invitations";
// BUT-2089: a seat on a shared shopping list is offered by invitation and
// taken only by the invitee; the rules refuse a client write that adds one.
export { sendListInvitations } from "./social/send-list-invitations";
export { acceptListInvitation } from "./social/accept-list-invitation";
// Invitations to a recipe: the invited person reads a server-kept copy.
export { sendRecipeInvitations } from "./social/send-recipe-invitations";
// "Dela en kopia": each recipient gets a frozen copy of their own to save.
export { shareRecipeCopies } from "./social/share-recipe-copies";
export { acceptRecipeInvitation } from "./social/accept-recipe-invitation";
export { endRecipeInvitation } from "./social/end-recipe-invitation";
// BUT-681: a link anyone can open a recipe with, and turning it off.
export { createRecipeLink, closeRecipeLink } from "./social/recipe-link";
export { recipePage } from "./recipes/recipe-page";
export { getLinkedRecipe } from "./social/get-linked-recipe";
export {
  onProfileHiddenStopLinks,
  onAccountClosingStopLinks,
} from "./recipes/on-owner-standing-changed";
// A suggested change to such a recipe: who is told, and when its photos go.
export { onRecipeSuggestionWritten } from "./recipes/on-recipe-suggestion-written";
export { onFriendRemoved } from "./social/on-friend-removed";
// BUT-2264: exact-address friend search without publishing the address.
export { findUserByEmail } from "./social/find-user-by-email";

// BUT-2267: a member of a group marked as household joins the shared
// household, and the trigger removes anyone the group no longer holds, with
// their allergen share. Household membership is written only here.
export { joinGroupHousehold } from "./family/join-group-household";
// Hushållet del 1c: an adult member's app moves the group's coming weeks into
// the household's week, once.
export { startHouseholdWeek } from "./family/start-household-week";
export { setHomeHousehold } from "./family/set-home-household";
// Hushållet del 4: a member's own pantry moves into the household's pantry.
export { mergeOwnPantryIntoHousehold } from "./family/merge-own-pantry";
export { mergeOwnMealBoxesIntoHousehold } from "./family/merge-own-meal-boxes";
export { handOverGroup } from "./groups/hand-over-group";
export { onHouseholdGroupWritten } from "./family/on-household-group-written";
// Hushållet del 1: a household's weeks follow the household document; a
// member who leaves is taken out of the weeks' role fields, and a deleted
// household's weeks go with it.
export { onHouseholdWritten } from "./family/on-household-written";
// BUT-2729: a deleted diner profile leaves who eats, in the household's weeks
// and in each member's own.
export { onDinerProfileDeleted } from "./family/on-diner-profile-deleted";
// BUT-2740: a diner profile that loses an allergen or a diet, as when consent
// is withdrawn, leaves it as the reason for no dish in the weeks.
export { onDinerProfileUpdated } from "./family/on-diner-profile-updated";
// H-84: choices made for an allergen or diet leave the household's weeks when
// the last person holding it leaves or stops sharing.
export { onHouseholdAllergenShareWritten } from "./family/on-household-allergen-share-written";
// Hushållet del 3a: a dish its owner puts in the household's week opens the
// recipe to the household's other members; the Monday pass opens weeks that
// come within eight weeks and checks readers against each household.
export { onHouseholdWeekWritten } from "./family/on-household-week-written";
// Hushållet del 6: a new dish wish that takes its household over the cap is
// deleted.
export { onHouseholdDishWishCreated } from "./family/on-household-dish-wish-created";
// Hushållet del 3b: an adult shares their recipe collection with a household;
// `drainAggregations` keeps the shared index in step with their edits.
export { setHouseholdRecipeShare } from "./family/set-household-recipe-share";

// BUT-1629: the only path by which a minor can become searchable. The rules
// hard-deny (BUT-1626) blocks every CLIENT write of isSearchable:true for a
// minor; this Admin-SDK callable is the audited server-side exception.
export { setProfileSearchability } from "./social/set-profile-searchability";

export { countUsage } from "./analytics/usage-counter";

// BUT-1917: the server-written mirror of "who has blocked me". `blocks` is
// client-written, so a client-written mirror would be forgeable by exactly the
// person it constrains. Every writer is the Admin SDK; the rules deny every
// client write to it.
export { syncBlockMirror } from "./social/sync-block-mirror";

// BUT-2169: a block hides what the two people shared with each other, both
// directions, and an unblock brings it back.
export { holdSharesOnBlock } from "./social/hold-shares-on-block";

// Parse Event Logging - Server-side analytics (P1-4 security)
export { logParseEvent } from "./events/log-parse-event";

// Parse Correction Logging - per-field correction telemetry (BUT-595)
export { logParseCorrection } from "./events/log-parse-correction";

// Web Error Logging - Crashlytics-equivalent for Flutter Web (BUT-449)
export { logWebError } from "./events/log-web-error";

// BUT-2502: a failed Google/Apple sign-in, without personal data
export { logSignInFailure } from "./events/log-sign-in-failure";

// Admin Functions - Site config management
export { seedSiteConfigs, getSiteConfigStats } from "./admin/seed-site-configs";
export { bulkMarkForRetagging, getRetagStatus } from "./admin/bulk-retag";
export { adminInspectPool, adminSetPoolQuarantine } from "./admin/pool-moderation";
// Admin-vy step C: the queued ingredient proposals become one rolling PR.
export { createIngredientChangePr } from "./admin/create-ingredient-change-pr";

// BUT-458: One-time backfill of recipe_comments denorm fields.
// REMOVE this export (and the source file) once a `hasMore: false` invocation
// has held for 30 days without rule-error reports. See file header for full
// lifecycle conditions.
export { backfillRecipeCommentsDenorm } from "./migrations/backfill-recipe-comments-denorm";
// Pooled ratings ("Butlery-betyget") one-shot backfill (decision 14). HARD-GATED:
// a real run refuses unless enable_pooled_ratings is ON; see the file header for the
// full run gate + lifecycle-delete conditions. Built now, not run.
export { backfillCanonicalRatings } from "./migrations/backfill-canonical-ratings";

// Notification Functions - FCM push notifications
export { sendNotification, sendNotificationBatch } from "./notifications/send-notification";
export { recordNotificationOpened } from "./notifications/record-notification-opened";

// Ingredient Functions - Cascade updates
export { onIngredientSoftDeleted } from "./ingredients/on-ingredient-soft-deleted";
export { onIngredientPropertiesChanged } from "./ingredients/on-ingredient-properties-changed";

// Ingredient Suggestion Functions - User-submitted suggestions
export { onSuggestionCreated, onSuggestionStatusChanged } from "./ingredients/on-suggestion-created";

// Analytics Functions - Ingredient tracking
export { trackUnmatchedIngredients, getUnmatchedIngredientStats } from "./analytics/track-unmatched-ingredients";
export { submitFoodCorrection, resolveFoodCorrection } from "./analytics/food-corrections";

// BUT-1997: anonymous per-day acquisition tally, consent-gated on the server.
export { onAcquisitionCreated } from "./analytics/acquisition-counter";

// The scheduled tasks as Pub/Sub subscribers, and below them the clock job
// that publishes to them.
//
// DO NOT hoist these into a top-of-file `import`. `onSchedule` reads
// `getGlobalOptions()` EAGERLY at module-eval time (firebase-functions 7.2.5),
// and `export … from` compiles to a `require` at this source position — i.e.
// AFTER the `setGlobalOptions(...)` call above. Moving it above that line
// silently deploys to us-central1.
// Verify against `functions/lib/index.js`, not the TypeScript source.
// Named one by one: the deploy workflow's `functions_only` check greps this
// file for each name.
export {
  drainAggregationsTask,
  deliverScheduledNotificationsTask,
  cleanupInactiveGuestsTask,
  runDueAccountDeletionsTask,
  cleanupExpiredDeepLinksTask,
  dailyAnalyticsTask,
  cleanupOldAuditLogsTask,
  cleanupOldRateLimitsTask,
  suppressLowPerformersTask,
  purgeDormantFamilyDataTask,
  cleanupOldNotificationsTask,
  cleanupOldSystemEventsTask,
  cleanupExpiredSocialRequestsTask,
  purgeExpiredAuditLogsTask,
  cleanupDeletedIngredientsTask,
  activateHouseholdRecipeAccessTask,
  weeklyReportsTask,
  cleanupSharedContentMetadataTask,
} from "./scheduled/scheduled-task-subscribers";

export { schedulerTick } from "./scheduled/scheduler-tick";


// Correction Analytics - Alias learning and domain stats
export { analyzeCorrections, getCorrectionStats } from "./analytics/analyze-corrections";
// BUT-1468: human review + revoke for held allergen-relevant aliases
export { reviewLearnedAlias, revokeLearnedAlias } from "./analytics/review-learned-alias";


// Feedback Functions - Beta user feedback
export { onFeedbackCreated } from "./feedback/on-feedback-created";
// BUT-2788: clean up feedback Storage screenshots when a feedback doc expires or is deleted.
export { onFeedbackDeleted } from "./feedback/on-feedback-deleted";

// Admin identity: keep the `admin` custom claim in sync with admins/{uid}
export { onAdminGranted, onAdminRevoked } from "./admin/sync-admin-claim";

// Content Moderation - Report processing
export { onReportCreated } from "./feedback/on-report-created";
export { onReportEvidenceLifecycle } from "./moderation/on-report-evidence-lifecycle";
export { onReportDecision } from "./moderation/on-report-decision";
export { onMenuDishCreatorWrite } from "./moderation/on-menu-dish-creator";
export { getMyReportOutcomes } from "./moderation/my-report-outcomes";
// BUT-2353: the owner's decisions, and appeals from both parties.
export { getMyContentDecisions } from "./moderation/my-content-decisions";
export { submitAppeal } from "./moderation/submit-appeal";
export { listOpenAppeals } from "./moderation/list-open-appeals";
export { answerAppeal } from "./moderation/answer-appeal";
export { listClosedReports } from "./moderation/list-closed-reports";
export { reopenReport } from "./moderation/reopen-report";
export { closeReportedRecipeLink } from "./moderation/close-recipe-link";
// BUT-2329: a moderator keeps a report's text copy longer in a serious case.
export { freezeReportEvidence } from "./moderation/freeze-report-evidence";

// BUT-654: Duplicate-content rejection on comments + chat
export {
  guardDuplicateComment,
  guardDuplicateMessage,
} from "./social/duplicate-content-guard";


const RECIPE_RATING = { document: "recipe_ratings/{ratingId}", retry: true } as const;

/**
 * Trigger: When a new rating is created
 *
 * Path: ratings/{ratingId}
 * Event: onCreate
 */
export const onRatingCreated = onDocumentCreated(
  RECIPE_RATING,
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onRatingCreated", event.time);
      return;
    }
    const data = event.data?.data();
    if (!data) return;
    const recipeId = data.recipeId as string;

    if (!recipeId) {
      logger.error(
        `Rating ${event.data!.id} missing recipeId field`
      );
      return;
    }

    logger.info(
      `New rating created for recipe ${recipeId} (rating: ${data.rating})`
    );

    await scheduleRatingAggregation(recipeId);
  }
);

/**
 * Trigger: When a rating is updated
 *
 * Path: ratings/{ratingId}
 * Event: onUpdate
 */
export const onRatingUpdated = onDocumentUpdated(
  RECIPE_RATING,
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onRatingUpdated", event.time);
      return;
    }
    const before = event.data!.before.data();
    const after = event.data!.after.data();
    const recipeId = after.recipeId as string;

    if (!recipeId) {
      logger.error(
        `Rating ${event.data!.after.id} missing recipeId field`
      );
      return;
    }

    // Only update if rating value changed
    if (before.rating !== after.rating) {
      logger.info(
        `Rating updated for recipe ${recipeId} (${before.rating} -> ${after.rating})`
      );

      // BUT-482: debounce — coalesce bursts on popular recipes within 5s.
      await scheduleRatingAggregation(recipeId);
    } else {
      logger.info(
        `Rating ${event.data!.after.id} updated but value unchanged, skipping aggregation`
      );
    }
  }
);

/**
 * Trigger: When a rating is deleted
 *
 * Path: ratings/{ratingId}
 * Event: onDelete
 */
export const onRatingDeleted = onDocumentDeleted(
  RECIPE_RATING,
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onRatingDeleted", event.time);
      return;
    }
    const data = event.data?.data();
    if (!data) return;
    const recipeId = data.recipeId as string;

    if (!recipeId) {
      logger.error(
        `Deleted rating ${event.data!.id} missing recipeId field`
      );
      return;
    }

    logger.info(
      `Rating deleted for recipe ${recipeId} (was: ${data.rating})`
    );

    await scheduleRatingAggregation(recipeId);
  }
);

// ─── Family-diner ratings feed the same public counter ───────────────────
//
// A non-account family diner (memberType `profile`) rating a recipe must count
// toward the recipe's public average exactly like an account user. These
// triggers schedule the SAME aggregation; the aggregator folds in profile rows.
// Gated to `profile` rows so adult/proxy family writes (which don't affect the
// public counter — adults go via recipe_ratings) don't spend a recompute.
// `isProfileRating` / `shouldRecomputeOnFamilyRatingUpdate` live in
// ./ratings/family-rating-recompute so the update-gate is unit-testable.
//
// BUT-2537: besides that gate, every row also puts the household's verdict on
// the members' own copy of the recipe (`refreshFamilyCard`), so a rating given on
// one member's phone reaches the recipe's owner.

/** The marker first, so that a card tried again never holds the average back. */
async function onFamilyRating(
  data: DocumentData | undefined,
  what: { card: boolean; average: boolean },
): Promise<void> {
  // The rules do not check the id, and a bad one would fail on every retry.
  const recipeId: unknown = data?.recipeId;
  if (what.average && isValidDocId(recipeId)) {
    logger.info(`Family-diner rating changed for recipe ${recipeId}`);
    await scheduleRatingAggregation(recipeId);
  }
  if (what.card) await refreshFamilyCard(data);
}

const FAMILY_RATING = { document: "family_ratings/{id}", retry: true } as const;

export const onFamilyRatingCreated = onDocumentCreated(FAMILY_RATING, (event) => {
  if (isCascadeEventExpired(event.time)) {
    logCascadeAbandoned("onFamilyRatingCreated", event.time);
    return;
  }
  const data = event.data?.data();
  return onFamilyRating(data, { card: true, average: data !== undefined && isProfileRating(data) });
});

export const onFamilyRatingUpdated = onDocumentUpdated(FAMILY_RATING, (event) => {
  if (isCascadeEventExpired(event.time)) {
    logCascadeAbandoned("onFamilyRatingUpdated", event.time);
    return;
  }
  const before = event.data!.before.data();
  const after = event.data!.after.data();
  // Recompute when the star value changed OR the memberType flips in EITHER
  // direction — promotion INTO `profile` (BUT-1511) or demotion OUT OF
  // `profile` (BUT-1592) — because either flip changes whether the row counts
  // toward the public average, even with unchanged stars. The direction-aware
  // gate lives inside the helper.
  return onFamilyRating(after, {
    card: changesFamilyCard(before, after),
    average: shouldRecomputeOnFamilyRatingUpdate(before, after),
  });
});

export const onFamilyRatingDeleted = onDocumentDeleted(FAMILY_RATING, (event) => {
  if (isCascadeEventExpired(event.time)) {
    logCascadeAbandoned("onFamilyRatingDeleted", event.time);
    return;
  }
  const data = event.data?.data();
  return onFamilyRating(data, { card: true, average: data !== undefined && isProfileRating(data) });
});

/**
 * BUT-482: pending rating-aggregation markers are drained every minute by
 * `drainAggregations` in `./scheduled/maintenance-dispatchers`, which runs this
 * queue and the pooled-rating queue CONCURRENTLY in one run.
 *
 * The trigger handlers above only WRITE markers; that drainer is the single
 * producer of `recipe_social_stats` writes. Per-recipe latency is unchanged at
 * 0..60s after the rate-burst settles.
 */

// ─── Pooled ratings (Butlery-betyget) — Stage A: server-authoritative mirror ──
//
// SEPARATE from the recipe_social_stats aggregation above: this recomputes the
// content-derived poolKey server-side and files one frozen "pool event" per
// eligible rater. Bound to recipe_ratings ONLY (structural family exclusion,
// decision 7). Feature-flag gated (decision 11) — a no-op while the flag is off.
// The core logic + guarantees live in ratings/canonical-rating-aggregation.ts.
export const onRecipeRatingWrittenForPool = onDocumentWritten(
  // retry:true — v2 event triggers do NOT retry by default; without this the
  // `throw` below is logged and dropped. The mirror's writes are idempotent
  // (upsert at doc-ID=poolKey; delete keyed on recipeId) so a re-run is safe.
  { document: POOL_MIRROR_TRIGGER_PATH, retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onRecipeRatingWrittenForPool", event.time);
      return;
    }
    const beforeSnap = event.data?.before;
    const afterSnap = event.data?.after;
    const before = beforeSnap?.exists ? (beforeSnap.data() as RatingDoc) : null;
    const after = afterSnap?.exists ? (afterSnap.data() as RatingDoc) : null;
    if (!before && !after) return;

    try {
      const result = await mirrorRatingToPool({
        ratingId: event.params.ratingId,
        before,
        after,
      });
      logger.info("pool_mirror.result", {
        event: "pool_mirror.result",
        ratingId: event.params.ratingId,
        action: result.action,
        poolKey: result.poolKey,
      });
    } catch (err) {
      // Let Cloud Functions retry — the upsert/delete are idempotent (doc-ID =
      // poolKey; delete keyed on recipeId), so a re-run is safe.
      logger.error("pool_mirror.failed", {
        event: "pool_mirror.failed",
        ratingId: event.params.ratingId,
        err,
      });
      throw err;
    }
  }
);

// ─── Pooled ratings (Butlery-betyget) — Stage B: pool aggregator ──────────────
//
// Maintains canonical_recipe_stats/{poolKey} = {count, average, updatedAt} from
// the frozen events Stage A files. SEPARATE from Stage A: a change to ANY user's
// event for a pool must recompute THAT pool. The doc-ID wildcard {poolKey} is the
// pool identity, so we recover it from event.params even on delete (retraction /
// GDPR erasure), which fires this trigger to shrink the pool back down.
//
// NOT feature-flag gated: Stage A only creates events while the flag is on, but a
// retraction/erasure must always keep the stats consistent — like the always-on
// delete branch of the Stage A mirror. So this simply reflects whatever events
// exist; flag-off (pre-launch) means ~no events, so it rarely fires.
export const onPooledRatingEventWritten = onDocumentWritten(
  // retry:true — writes are idempotent (recompute-from-source aggregate + upsert
  // at doc-ID=poolKey), so a re-run on transient failure is safe.
  { document: POOL_EVENT_TRIGGER_PATH, retry: true },
  async (event) => {
    if (isCascadeEventExpired(event.time)) {
      logCascadeAbandoned("onPooledRatingEventWritten", event.time);
      return;
    }
    const poolKey = event.params.poolKey as string;
    if (!poolKey) return;
    // Only schedule a debounced recompute here (decision 5). The scheduler below
    // is the single producer of canonical_recipe_stats writes.
    await schedulePoolAggregation(poolKey);
  }
);

/**
 * Pending pool-aggregation markers are drained every minute by
 * `drainAggregations` in `./scheduled/maintenance-dispatchers` — the single
 * producer of canonical_recipe_stats writes. Per-pool latency is unchanged at
 * 0..60s after the write burst settles. The aggregator is wired there
 * explicitly; the shared drainer has no default and throws if it is omitted, so
 * a wiring mistake fails loudly rather than silently no-opping.
 */
