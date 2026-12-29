/**
 * BUT-1477: per-user daily cap on LLM-backed operations.
 *
 * What this proves: the minute bucket alone lets a patient caller make
 * thousands of LLM calls per day; `evaluateDailyCap` (the decision the
 * checkRateLimit transaction persists/enforces) must (1) deny the request
 * once today's counter reaches the configured dailyLimit even though bucket
 * tokens remain, (2) reset the counter across a UTC-day rollover, (3) leave
 * operations without a dailyLimit unenforced while still tracking the
 * counter, and (4) report a retry-after that lands exactly at next UTC
 * midnight.
 *
 * It ALSO proves the enforcement wiring inside checkRateLimit's transaction
 * (via the __setFirestoreForTest seam), not just the pure decision function:
 * (5) an allowed request persists dayKey + dailyCount = prior + 1 back to the
 * stored doc (drop the increment and the cap never fires), (6) a denied
 * request returns BEFORE consuming minute-bucket tokens or writing the doc
 * (the documented "a denied request must not eat bucket capacity" contract),
 * and (7) the first-ever request seeds the counter at 1. Deleting the
 * `if (!dailyCap.allowed)` block in checkRateLimit turns these cases red.
 *
 * BUT-1573/BUT-1692 tail: it also pins the production config values that are
 * one decision shared with another file — every `dailyLimit`, and the `sendNotificationBatch` bucket versus the batch
 * callable's own size cap.
 *
 * Run with: npx ts-node src/__tests__/rate-limiter-daily-cap.test.ts
 */

import { Firestore, Timestamp } from "firebase-admin/firestore";
import {
  __setFirestoreForTest,
  checkRateLimit,
  enforceRateLimit,
  evaluateDailyCap,
  RATE_LIMIT_CONFIGS,
  RateLimitConfig,
} from "../middleware/rate_limiter";
import { MAX_BATCH_NOTIFICATIONS } from "../notifications/send-notification";
import { REVOKE_RATE_LIMIT_KEY } from "../account/revoke-other-sessions";
import { SIGN_IN_PASS_RATE_LIMIT_KEY } from "../account/sign-in-pass";
import { RATE_LIMIT_KEY as ANSWER_APPEAL_KEY } from "../moderation/answer-appeal";
import { RATE_LIMIT_KEY as CLOSE_RECIPE_LINK_KEY } from "../moderation/close-recipe-link";
import { RATE_LIMIT_KEY as LIST_CLOSED_REPORTS_KEY } from "../moderation/list-closed-reports";
import { RATE_LIMIT_KEY as LIST_OPEN_APPEALS_KEY } from "../moderation/list-open-appeals";
import { RATE_LIMIT_KEY as MY_CONTENT_DECISIONS_KEY } from "../moderation/my-content-decisions";
import { RATE_LIMIT_KEY as MY_REPORT_OUTCOMES_KEY } from "../moderation/my-report-outcomes";
import { RATE_LIMIT_KEY as FREEZE_REPORT_EVIDENCE_KEY } from "../moderation/freeze-report-evidence";
import { RATE_LIMIT_KEY as REOPEN_REPORT_KEY } from "../moderation/reopen-report";
import { RATE_LIMIT_KEY as SUBMIT_APPEAL_KEY } from "../moderation/submit-appeal";
import { RATE_LIMIT_KEY as QUARANTINED_IMAGES_KEY } from "../storage/quarantine-review";
import {
  GLOBAL_RATE_LIMIT_KEY as YOUTUBE_GLOBAL_KEY,
  RATE_LIMIT_KEY as YOUTUBE_KEY,
} from "../import/fetch-youtube-video";
import { SHADOW_OPERATION } from "../llm/shadow-compare-import";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const cappedConfig: RateLimitConfig = {
  maxTokens: 10,
  refillRate: 3,
  refillIntervalMs: 60000,
  dailyLimit: 100,
};

const uncappedConfig: RateLimitConfig = {
  maxTokens: 30,
  refillRate: 10,
  refillIntervalMs: 60000,
};

// Fixed mid-day instant so midnight math is deterministic.
const NOON_UTC = new Date(Date.UTC(2026, 6, 7, 12, 0, 0));
const TODAY_KEY = "2026-6-7"; // getUTCMonth() is 0-based, matching production.

const cases: UnitCase[] = [
  {
    // These keys reach `enforceRateLimit` through `deps`, where no source
    // scan sees them; a misspelt one would fall back to the default limit.
    name: "every moderation callable's RATE_LIMIT_KEY has its own config",
    fn: async () => {
      for (const key of [
        ANSWER_APPEAL_KEY, CLOSE_RECIPE_LINK_KEY, LIST_CLOSED_REPORTS_KEY, LIST_OPEN_APPEALS_KEY, MY_CONTENT_DECISIONS_KEY,
        MY_REPORT_OUTCOMES_KEY, REOPEN_REPORT_KEY, SUBMIT_APPEAL_KEY, REVOKE_RATE_LIMIT_KEY,
        SIGN_IN_PASS_RATE_LIMIT_KEY,
        QUARANTINED_IMAGES_KEY, FREEZE_REPORT_EVIDENCE_KEY,
      ]) {
        assertEqual(Object.prototype.hasOwnProperty.call(RATE_LIMIT_CONFIGS, key), true, key);
      }
    },
  },
  {
    // Passed as a constant, so the literal pin below would not see a misspelling.
    name: "the shadow comparison's SHADOW_OPERATION has its own config",
    fn: async () => {
      assertEqual(
        Object.prototype.hasOwnProperty.call(RATE_LIMIT_CONFIGS, SHADOW_OPERATION),
        true,
        SHADOW_OPERATION
      );
    },
  },
  {
    name: "under the cap: allowed, counter carried forward for increment",
    fn: async () => {
      const result = evaluateDailyCap(
        { dayKey: TODAY_KEY, dailyCount: 42 },
        cappedConfig,
        NOON_UTC
      );
      assertEqual(result.allowed, true, "allowed under cap");
      assertEqual(result.priorDailyCount, 42, "prior count preserved");
      assertEqual(result.dayKey, TODAY_KEY, "day key stamped");
    },
  },
  {
    name: "at the cap: denied even though minute-bucket tokens remain",
    fn: async () => {
      const result = evaluateDailyCap(
        { dayKey: TODAY_KEY, dailyCount: 100 },
        cappedConfig,
        NOON_UTC
      );
      assertEqual(result.allowed, false, "denied at cap");
    },
  },
  {
    name: "denial retry-after lands exactly at next UTC midnight",
    fn: async () => {
      const result = evaluateDailyCap(
        { dayKey: TODAY_KEY, dailyCount: 100 },
        cappedConfig,
        NOON_UTC
      );
      // Noon → 12h until midnight UTC.
      assertEqual(
        result.retryAfterMs,
        12 * 60 * 60 * 1000,
        "retryAfterMs = ms until next UTC midnight"
      );
    },
  },
  {
    name: "UTC-day rollover resets the counter (yesterday's cap doesn't bleed)",
    fn: async () => {
      const result = evaluateDailyCap(
        { dayKey: "2026-6-6", dailyCount: 100 },
        cappedConfig,
        NOON_UTC
      );
      assertEqual(result.allowed, true, "allowed after rollover");
      assertEqual(result.priorDailyCount, 0, "counter reset to 0");
      assertEqual(result.dayKey, TODAY_KEY, "new day key stamped");
    },
  },
  {
    name: "pre-BUT-1477 doc (no counter fields) reads as a fresh day",
    fn: async () => {
      const result = evaluateDailyCap(undefined, cappedConfig, NOON_UTC);
      assertEqual(result.allowed, true, "allowed on legacy/first doc");
      assertEqual(result.priorDailyCount, 0, "counter starts at 0");
    },
  },
  {
    name: "operation without dailyLimit is never denied, counter still tracked",
    fn: async () => {
      const result = evaluateDailyCap(
        { dayKey: TODAY_KEY, dailyCount: 999999 },
        uncappedConfig,
        NOON_UTC
      );
      assertEqual(result.allowed, true, "no enforcement without dailyLimit");
      assertEqual(result.priorDailyCount, 999999, "counter still carried");
    },
  },

  // ---- checkRateLimit transaction wiring (real config: structureRecipe,
  // maxTokens 10 / dailyLimit 100) ----
  {
    name: "checkRateLimit: allowed request persists dayKey + incremented dailyCount",
    fn: async () => {
      const fake = fakeRateLimitDb({
        tokens: 10,
        lastRefill: Timestamp.now(),
        operationType: "structureRecipe",
        updatedAt: Timestamp.now(),
        dayKey: liveTodayKey(),
        dailyCount: 41,
      });
      __setFirestoreForTest(fake.db);
      try {
        const result = await checkRateLimit("user-a", "structureRecipe");
        assertEqual(result.allowed, true, "allowed under the cap");
        assertEqual(fake.writes.length, 1, "exactly one doc write");
        const written = fake.writes[0];
        assertEqual(
          written.dailyCount as number,
          42,
          "dailyCount persisted as prior + 1"
        );
        assertEqual(
          written.dayKey as string,
          liveTodayKey(),
          "dayKey persisted alongside the counter"
        );
        assertEqual(
          written.tokens as number,
          9,
          "one minute-bucket token consumed"
        );
      } finally {
        __setFirestoreForTest(null);
      }
    },
  },
  {
    name: "checkRateLimit: request that reaches the cap is allowed; the next is denied without a write or token spend",
    fn: async () => {
      const fake = fakeRateLimitDb({
        tokens: 10,
        lastRefill: Timestamp.now(),
        operationType: "structureRecipe",
        updatedAt: Timestamp.now(),
        dayKey: liveTodayKey(),
        dailyCount: 99, // dailyLimit is 100
      });
      __setFirestoreForTest(fake.db);
      try {
        const first = await checkRateLimit("user-a", "structureRecipe");
        assertEqual(first.allowed, true, "call 1 (100th today) still allowed");
        assertEqual(
          fake.getStored()?.dailyCount as number,
          100,
          "counter reached the cap"
        );

        const second = await checkRateLimit("user-a", "structureRecipe");
        assertEqual(second.allowed, false, "call 2 denied at the cap");
        if (!second.reason?.includes("Daily limit")) {
          throw new Error(
            `deny reason must name the daily limit, got: ${second.reason}`
          );
        }
        assertEqual(
          fake.writes.length,
          1,
          "denied request wrote nothing (no doc update)"
        );
        assertEqual(
          fake.getStored()?.tokens as number,
          9,
          "denied request did not consume a minute-bucket token"
        );
        if (second.retryAfterMs === undefined || second.retryAfterMs <= 0) {
          throw new Error("denied result must carry a positive retryAfterMs");
        }
      } finally {
        __setFirestoreForTest(null);
      }
    },
  },
  {
    name: "checkRateLimit: first-ever request seeds dailyCount at 1 with today's key",
    fn: async () => {
      const fake = fakeRateLimitDb(undefined);
      __setFirestoreForTest(fake.db);
      try {
        const result = await checkRateLimit("user-b", "structureRecipe");
        assertEqual(result.allowed, true, "first request allowed");
        assertEqual(fake.writes.length, 1, "doc created");
        assertEqual(
          fake.writes[0].dailyCount as number,
          1,
          "counter seeded at 1"
        );
        assertEqual(
          fake.writes[0].dayKey as string,
          liveTodayKey(),
          "day key stamped on creation"
        );
      } finally {
        __setFirestoreForTest(null);
      }
    },
  },

  // ---- BUT-1573: the production dailyLimit values are the load-bearing
  // per-user spend caps — three LLM-cost caps, and since BUT-1838 one bounding
  // WRITE amplification. ("LLM-cost" by category, not by effect: nothing passes
  // `"importRecipe"` to `checkRateLimit`, so that entry's own cap binds nothing —
  // an import's LLM spend is bounded by the cap of whichever callable it
  // invokes: `structureRecipe` for text/URL imports, `ocrRecipeImage` for photo
  // imports. See BUT-1851.) Pin them so deleting or weakening one
  // regresses a test instead of shipping silently. If a value is deliberately
  // retuned, update these expectations in the same change. ----
  {
    name: "RATE_LIMIT_CONFIGS: structureRecipe daily cap is 100",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.structureRecipe.dailyLimit,
        100,
        "structureRecipe.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: ocrRecipeImage daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.ocrRecipeImage.dailyLimit,
        50,
        "ocrRecipeImage.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: shadowCompareImport daily cap is 20",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.shadowCompareImport.dailyLimit,
        20,
        "shadowCompareImport.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: importRecipe daily cap is 100",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.importRecipe.dailyLimit,
        100,
        "importRecipe.dailyLimit"
      );
    },
  },
  // BUT-1838 added the fourth `dailyLimit`, and it is NOT an LLM-spend cap:
  // creating a group writes a group document, a conversation and
  // a system message. The claim above — that
  // deleting a daily cap regresses this file rather than shipping silently —
  // went stale the moment it was added, because a coverage promise that
  // QUANTIFIES goes stale by ADDITION with its own bytes untouched. Pinned here
  // so the sentence is true again.
  {
    name: "RATE_LIMIT_CONFIGS: createChatGroup daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.createChatGroup.dailyLimit,
        50,
        "createChatGroup.dailyLimit"
      );
    },
  },
  // BUT-1856. It can create a group, and it
  // does so past `createChatGroup`'s own bucket, so its cap is the only thing
  // bounding that path.
  {
    name: "RATE_LIMIT_CONFIGS: ensureCategoryChat daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.ensureCategoryChat.dailyLimit,
        50,
        "ensureCategoryChat.dailyLimit"
      );
    },
  },
  // BUT-2270. One call writes up to 50 invitations.
  {
    name: "RATE_LIMIT_CONFIGS: sendGroupInvitations daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.sendGroupInvitations.dailyLimit,
        50,
        "sendGroupInvitations.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: sendRecipeInvitations daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.sendRecipeInvitations.dailyLimit,
        50,
        "sendRecipeInvitations.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: shareRecipeCopies daily cap is 100",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.shareRecipeCopies.dailyLimit,
        100,
        "shareRecipeCopies.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: createRecipeLink daily cap is 50",
    fn: async () => {
      assertEqual(RATE_LIMIT_CONFIGS.createRecipeLink.dailyLimit, 50, "createRecipeLink.dailyLimit");
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: getLinkedRecipe daily cap is 200",
    fn: async () => {
      assertEqual(RATE_LIMIT_CONFIGS.getLinkedRecipe.dailyLimit, 200, "getLinkedRecipe.dailyLimit");
    },
  },
  // BUT-2089. One call writes up to 50 list invitations.
  {
    name: "RATE_LIMIT_CONFIGS: sendListInvitations daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.sendListInvitations.dailyLimit,
        50,
        "sendListInvitations.dailyLimit"
      );
    },
  },
  // Hushållet del 3b. Turning sharing on reads the caller's whole collection.
  {
    name: "RATE_LIMIT_CONFIGS: setHouseholdRecipeShare daily cap is 20",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.setHouseholdRecipeShare.dailyLimit,
        20,
        "setHouseholdRecipeShare.dailyLimit"
      );
    },
  },
  // Hushållet del 4. Each merge call reads the household's whole pantry.
  {
    name: "RATE_LIMIT_CONFIGS: mergeOwnPantryIntoHousehold daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.mergeOwnPantryIntoHousehold.dailyLimit,
        50,
        "mergeOwnPantryIntoHousehold.dailyLimit"
      );
    },
  },
  // The meal boxes' merge, beside the pantry's: the same two numbers.
  {
    name: "RATE_LIMIT_CONFIGS: mergeOwnMealBoxesIntoHousehold is ten a minute, fifty a day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.mergeOwnMealBoxesIntoHousehold;
      assertEqual(cfg.dailyLimit, 50, "mergeOwnMealBoxesIntoHousehold.dailyLimit");
      assertEqual(cfg.maxTokens, 10, "mergeOwnMealBoxesIntoHousehold.maxTokens");
      assertEqual(cfg.refillRate, 10, "mergeOwnMealBoxesIntoHousehold.refillRate");
      assertEqual(cfg.refillIntervalMs, 60000, "mergeOwnMealBoxesIntoHousehold.refillIntervalMs");
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: findUserByEmail daily cap is 100",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.findUserByEmail.dailyLimit,
        100,
        "findUserByEmail.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: submitFoodCorrection daily cap is 40",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.submitFoodCorrection.dailyLimit,
        40,
        "submitFoodCorrection.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: exportSharedResidue is five per hour, ten per day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.exportSharedResidue;
      assertEqual(cfg.dailyLimit, 10, "exportSharedResidue.dailyLimit");
      assertEqual(cfg.maxTokens, 5, "exportSharedResidue.maxTokens");
      assertEqual(cfg.refillRate, 5, "exportSharedResidue.refillRate");
      assertEqual(cfg.refillIntervalMs, 3600000, "exportSharedResidue.refillIntervalMs");
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: exportCommentReactions is five per hour, ten per day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.exportCommentReactions;
      assertEqual(cfg.dailyLimit, 10, "exportCommentReactions.dailyLimit");
      assertEqual(cfg.maxTokens, 5, "exportCommentReactions.maxTokens");
      assertEqual(cfg.refillRate, 5, "exportCommentReactions.refillRate");
      assertEqual(cfg.refillIntervalMs, 3600000, "exportCommentReactions.refillIntervalMs");
    },
  },
  // BUT-2222. One call per load of "Mina anmälningar".
  {
    name: "RATE_LIMIT_CONFIGS: getMyReportOutcomes is twenty per hour, a hundred per day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.getMyReportOutcomes;
      assertEqual(cfg.dailyLimit, 100, "getMyReportOutcomes.dailyLimit");
      assertEqual(cfg.maxTokens, 20, "getMyReportOutcomes.maxTokens");
      assertEqual(cfg.refillRate, 20, "getMyReportOutcomes.refillRate");
      assertEqual(cfg.refillIntervalMs, 3600000, "getMyReportOutcomes.refillIntervalMs");
    },
  },
  // BUT-2353.
  {
    name: "RATE_LIMIT_CONFIGS: the BUT-2353 callables carry their caps",
    fn: async () => {
      const expected: Record<string, [number, number]> = {
        getMyContentDecisions: [20, 100],
        exportModerationAppeals: [5, 10],
        submitAppeal: [5, 10],
        listOpenAppeals: [30, 200],
        answerAppeal: [30, 200],
        // BUT-818: the moderator's view of a stopped image.
        getQuarantinedImages: [60, 400],
        // BUT-1528.
        listClosedReports: [60, 400],
        reopenReport: [30, 200],
        closeReportedRecipeLink: [30, 200],
        // BUT-1517.
        adminInspectPool: [30, 200],
        adminSetPoolQuarantine: [30, 200],
        // BUT-2329.
        freezeReportEvidence: [30, 200],
        // Admin-vy step C.
        createIngredientChangePr: [10, 30],
        createIngredientChangePrGlobal: [20, 60],
        // BUT-2481.
        revokeOtherSessions: [3, 10],
        // BUT-2590.
        issueSignInPass: [10, 30],
      };
      for (const [name, [perHour, perDay]] of Object.entries(expected)) {
        const cfg = RATE_LIMIT_CONFIGS[name];
        assertEqual(cfg.maxTokens, perHour, `${name}.maxTokens`);
        assertEqual(cfg.refillRate, perHour, `${name}.refillRate`);
        assertEqual(cfg.refillIntervalMs, 3600000, `${name}.refillIntervalMs`);
        assertEqual(cfg.dailyLimit, perDay, `${name}.dailyLimit`);
      }
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: exportErasureResidue is five per hour, ten per day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.exportErasureResidue;
      assertEqual(cfg.dailyLimit, 10, "exportErasureResidue.dailyLimit");
      assertEqual(cfg.maxTokens, 5, "exportErasureResidue.maxTokens");
      assertEqual(cfg.refillRate, 5, "exportErasureResidue.refillRate");
      assertEqual(cfg.refillIntervalMs, 3600000, "exportErasureResidue.refillIntervalMs");
    },
  },
  // BUT-2331. Reports filed per reporter; `onReportCreated` charges it.
  {
    name: "RATE_LIMIT_CONFIGS: reportContent is ten per hour, twenty per day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.reportContent;
      assertEqual(cfg.dailyLimit, 20, "reportContent.dailyLimit");
      assertEqual(cfg.maxTokens, 10, "reportContent.maxTokens");
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: reportContentCsam daily cap is 50",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.reportContentCsam.dailyLimit,
        50,
        "reportContentCsam.dailyLimit"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: reportContentMisattribution is twenty per hour, fifty per day",
    fn: async () => {
      const cfg = RATE_LIMIT_CONFIGS.reportContentMisattribution;
      assertEqual(cfg.dailyLimit, 50, "reportContentMisattribution.dailyLimit");
      assertEqual(cfg.maxTokens, 20, "reportContentMisattribution.maxTokens");
    },
  },
  // BUT-2609. The shared cap must stay under half of YouTube's 10 000 a day,
  // because two UTC days can fall inside one of YouTube's.
  {
    name: "RATE_LIMIT_CONFIGS: fetchYoutubeVideo is thirty a day, 4 500 across all callers",
    fn: async () => {
      const own = RATE_LIMIT_CONFIGS[YOUTUBE_KEY];
      assertEqual(own.maxTokens, 10, "fetchYoutubeVideo.maxTokens");
      assertEqual(own.refillRate, 5, "fetchYoutubeVideo.refillRate");
      assertEqual(own.refillIntervalMs, 60000, "fetchYoutubeVideo.refillIntervalMs");
      assertEqual(own.dailyLimit, 30, "fetchYoutubeVideo.dailyLimit");
      const shared = RATE_LIMIT_CONFIGS[YOUTUBE_GLOBAL_KEY];
      assertEqual(shared.maxTokens, 300, "fetchYoutubeVideoGlobal.maxTokens");
      assertEqual(shared.refillRate, 300, "fetchYoutubeVideoGlobal.refillRate");
      assertEqual(shared.refillIntervalMs, 60000, "fetchYoutubeVideoGlobal.refillIntervalMs");
      assertEqual(shared.dailyLimit, 4500, "fetchYoutubeVideoGlobal.dailyLimit");
    },
  },
  // BUT-2800: newly rate-limited callables carrying a daily cap.
  {
    name: "RATE_LIMIT_CONFIGS: BUT-2800 callables carry their daily caps",
    fn: async () => {
      assertEqual(RATE_LIMIT_CONFIGS.logSignInFailure.dailyLimit, 100, "logSignInFailure.dailyLimit");
      assertEqual(RATE_LIMIT_CONFIGS.exportAuditLogs.dailyLimit, 20, "exportAuditLogs.dailyLimit");
      assertEqual(RATE_LIMIT_CONFIGS.exportMfaRecoveryData.dailyLimit, 10, "exportMfaRecoveryData.dailyLimit");
      assertEqual(RATE_LIMIT_CONFIGS.scheduleAccountDeletion.dailyLimit, 10, "scheduleAccountDeletion.dailyLimit");
      assertEqual(RATE_LIMIT_CONFIGS.cancelAccountDeletion.dailyLimit, 20, "cancelAccountDeletion.dailyLimit");
    },
  },
  // The coverage promise itself, rather than a count of the entries that keep
  // it. Every previous wording quantified ("three", then "FOUR") and went stale
  // by ADDITION with its own bytes untouched — twice. This case fails on the
  // NEXT unpinned `dailyLimit` instead of quietly permitting it.
  {
    name: "RATE_LIMIT_CONFIGS: every dailyLimit entry is pinned by a case above",
    fn: async () => {
      const pinned = [
        "structureRecipe",
        "ocrRecipeImage",
        "shadowCompareImport",
        "importRecipe",
        "createChatGroup",
        "ensureCategoryChat",
        "sendGroupInvitations",
        "sendListInvitations",
        "sendRecipeInvitations",
        "shareRecipeCopies",
        "createRecipeLink",
        "getLinkedRecipe",
        "findUserByEmail",
        "submitFoodCorrection",
        "setHouseholdRecipeShare",
        "mergeOwnPantryIntoHousehold",
        "mergeOwnMealBoxesIntoHousehold",
        "setHomeHousehold",
        "exportSharedResidue",
        "exportCommentReactions",
        "getMyReportOutcomes",
        "getMyContentDecisions",
        "submitAppeal",
        "listOpenAppeals",
        "answerAppeal",
        "getQuarantinedImages",
        "listClosedReports",
        "reopenReport",
        "closeReportedRecipeLink",
        "adminInspectPool",
        "adminSetPoolQuarantine",
        "freezeReportEvidence",
        "createIngredientChangePr",
        "createIngredientChangePrGlobal",
        "exportModerationAppeals",
        "exportErasureResidue",
        "reportContent",
        "reportContentCsam",
        "reportContentMisattribution",
        "revokeOtherSessions",
        "issueSignInPass",
        "fetchYoutubeVideo",
        "fetchYoutubeVideoGlobal",
        "logSignInFailure",
        "exportAuditLogs",
        "exportMfaRecoveryData",
        "scheduleAccountDeletion",
        "cancelAccountDeletion",
      ];
      const capped = Object.entries(RATE_LIMIT_CONFIGS)
        .filter(([, cfg]) => cfg.dailyLimit !== undefined)
        .map(([name]) => name);
      const unpinned = capped.filter((name) => !pinned.includes(name));
      assertEqual(
        unpinned.join(",") || "(none)",
        "(none)",
        "dailyLimit entries with no pinning case"
      );
    },
  },

  // ---- BUT-1692: the batch bucket is denominated in NOTIFICATIONS, so its
  // maxTokens and the callable's batch cap are ONE decision held in two files.
  // Raise the cap alone and every full-size batch is denied outright; raise the
  // bucket alone and it hands out burst budget no caller can spend. Pin them to
  // each other so the next edit to either has to touch this test. ----
  {
    name: "RATE_LIMIT_CONFIGS: sendNotificationBatch bucket equals the callable's batch cap",
    fn: async () => {
      assertEqual(
        RATE_LIMIT_CONFIGS.sendNotificationBatch.maxTokens,
        MAX_BATCH_NOTIFICATIONS,
        "sendNotificationBatch.maxTokens == MAX_BATCH_NOTIFICATIONS"
      );
      // The relation alone stays green when BOTH numbers move together, which
      // is exactly how the abuse budget would be raised by accident. One
      // literal anchor, matching the daily-cap cases above, so a retune is a
      // conscious edit.
      assertEqual(
        MAX_BATCH_NOTIFICATIONS,
        100,
        "MAX_BATCH_NOTIFICATIONS (the abuse budget per batch)"
      );
    },
  },
  {
    name: "RATE_LIMIT_CONFIGS: sendNotificationBatch refills at sendNotification's rate",
    fn: async () => {
      // BUT-1664's other half: the sustained PER-NOTIFICATION budget must not
      // depend on which path a caller uses, or batching becomes the cheap way
      // to spam.
      assertEqual(
        RATE_LIMIT_CONFIGS.sendNotificationBatch.refillRate,
        RATE_LIMIT_CONFIGS.sendNotification.refillRate,
        "sendNotificationBatch.refillRate == sendNotification.refillRate"
      );
      assertEqual(
        RATE_LIMIT_CONFIGS.sendNotificationBatch.refillIntervalMs,
        RATE_LIMIT_CONFIGS.sendNotification.refillIntervalMs,
        "sendNotificationBatch.refillIntervalMs == sendNotification's"
      );
    },
  },

  // ---- BUT-1862: the payload the four groups/ callables now carry ----
  {
    name: "enforceRateLimit: a denial carries retryAfterSeconds in details and writes the violation row",
    fn: async () => {
      // The assertion BUT-1862 exists for. The four groups/ callables used to
      // hand-roll a TWO-argument HttpsError, so `details` was absent and
      // `ChatGroupErrorMapper` fell back to a flat 60 seconds. Widening the
      // wiring test's regex to accept either spelling keeps the operation KEY
      // pinned across the move but makes the two forms interchangeable to it —
      // measured: reverting a call site to the bare form left that suite fully
      // green. Nothing else pins the payload, so this does.
      const fake = fakeRateLimitDb({
        tokens: 0,
        lastRefill: Timestamp.now(),
        operationType: "createChatGroup",
        updatedAt: Timestamp.now(),
        dayKey: liveTodayKey(),
        dailyCount: 0,
      });
      __setFirestoreForTest(fake.db);
      try {
        let caught: unknown;
        try {
          await enforceRateLimit("user-denied", "createChatGroup");
        } catch (e) {
          caught = e;
        }
        const err = caught as
          | { code?: string; details?: { retryAfterSeconds?: number } }
          | undefined;

        assertEqual(err !== undefined, true, "the denial throws");
        assertEqual(
          typeof err?.details?.retryAfterSeconds,
          "number",
          "retryAfterSeconds reaches details — a bare two-argument HttpsError " +
            "leaves this undefined and the client guesses 60 seconds"
        );
        assertEqual(
          (err?.details?.retryAfterSeconds ?? 0) > 0,
          true,
          "and it is a real wait, not a zero the client would round away"
        );

        // The accepted cost, pinned so it cannot disappear silently: moving to
        // `enforceRateLimit` starts writing a Firestore row on every denial.
        const rows = fake.added["system_events"] ?? [];
        assertEqual(rows.length, 1, "exactly one violation row per denial");
        assertEqual(
          rows[0].type,
          "rate_limit_violation",
          "row carries the type the monitoring reads"
        );
        assertEqual(
          rows[0].operationType,
          "createChatGroup",
          "and names the operation that was denied"
        );
        assertEqual(
          rows[0].userIdHash !== "user-denied",
          true,
          "the uid is hashed, never raw — this row is monitoring, not an "
            + "account identifier store"
        );
      } finally {
        __setFirestoreForTest(null);
      }
    },
  },
];

/** Same shape as production's utcDayKey (0-based month), for live `new Date()`. */
function liveTodayKey(): string {
  const now = new Date();
  return `${now.getUTCFullYear()}-${now.getUTCMonth()}-${now.getUTCDate()}`;
}

interface FakeDbHandle {
  db: Firestore;
  /** Payloads passed to transaction.set/update, in order. */
  writes: Record<string, unknown>[];
  added: Record<string, Record<string, unknown>[]>;
  getStored: () => Record<string, unknown> | undefined;
}

/**
 * Minimal Firestore double for the checkRateLimit transaction: one rate-limit
 * doc, transaction.get returns it, set/update record the payload and mutate
 * the stored doc (so back-to-back calls see each other's writes, like the
 * real transaction commit). Mirrors llm-sample-capture.test.ts's fakeDb.
 */
function fakeRateLimitDb(
  initial: Record<string, unknown> | undefined
): FakeDbHandle {
  let stored: Record<string, unknown> | undefined = initial
    ? { ...initial }
    : undefined;
  const writes: Record<string, unknown>[] = [];
  const added: Record<string, Record<string, unknown>[]> = {};
  const docRef = {}; // identity token; the fake tracks a single doc
  const db = {
    collection: (name: string) => ({
      doc: (_id: string) => docRef,
      // BUT-1862: `logRateLimitViolation` goes through this same seam on
      // purpose (see its own comment), so capturing `add` is what makes the
      // violation row assertable without an emulator. Without it the row is
      // written into a TypeError the limiter swallows, and the accepted cost
      // of moving to `enforceRateLimit` would be pinned nowhere.
      add: async (data: Record<string, unknown>) => {
        (added[name] ??= []).push(data);
        return {} as unknown;
      },
    }),
    runTransaction: async <T>(fn: (tx: unknown) => Promise<T>): Promise<T> => {
      const tx = {
        get: async (_ref: unknown) => ({
          exists: stored !== undefined,
          data: () => stored,
        }),
        update: (_ref: unknown, data: Record<string, unknown>) => {
          stored = { ...stored, ...data };
          writes.push(data);
        },
        set: (_ref: unknown, data: Record<string, unknown>) => {
          stored = { ...data };
          writes.push(data);
        },
      };
      return fn(tx);
    },
  } as unknown as Firestore;
  return { db, writes, added, getStored: () => stored };
}

runTests("BUT-1477: per-user daily caps", cases);
