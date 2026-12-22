/**
 * OCR rawText auto-retry orchestrator (BUT-559).
 *
 * When `ocrRecipeImage`'s image-mode parse fails but Gemini returned legible
 * `rawText`, this module retries by feeding that rawText into
 * `structureRecipe`'s text-mode pipeline. Same Functions deployment, no HTTP
 * round-trip.
 *
 * Budget guard: the parent OCR function has `timeoutSeconds: 120`. We require
 * `MIN_REMAINING_BUDGET_MS` left before invoking the retry — enough for a
 * typical `structureRecipe` call (its own `timeoutSeconds: 60`) plus margin
 * for cold-start, network jitter, and response packaging.
 *
 * The orchestrator is dependency-injected (via `RetryDeps`) so tests can run
 * without spinning up Vertex AI or Firebase Admin.
 */

import { logger } from "firebase-functions/logger";
import type { ExtractedRecipe } from "./gemini-client";
import type {
  StructureRecipeRequest,
  StructureRecipeResponse,
} from "./structure-recipe";

// =============================================================================
// Public types
// =============================================================================

export type RetryOutcome =
  | "success"
  | "failure"
  | "skipped_budget"
  | "skipped_no_text"
  | "skipped_user_limit"
  | "skipped_global_limit"
  | null;

export interface RetryResult {
  /** Recipe parsed by the structureRecipe retry, if any. */
  recipe?: ExtractedRecipe;
  /** Additional cost the retry incurred (Gemini text-mode). */
  additionalCost: number;
  /** 0 if no retry attempted, 1 if attempted (success or failure). */
  retryCount: 0 | 1;
  /** Observability classifier. */
  retryOutcome: RetryOutcome;
  /** Prompt version used by the retry, when applicable. */
  promptVersion?: string;
  /** Id of the model that answered the retry, when there was an answer. */
  modelId?: string;
}

export interface RetryDeps {
  /**
   * Test seam — production resolves to `runStructureRecipe`. Returns the
   * full response (including `success: false` for parse failures) and may
   * throw `HttpsError` for hard failures (which we catch and treat as a
   * recoverable failure outcome).
   */
  structureRecipe: (
    req: StructureRecipeRequest,
    authUidHash: string
  ) => Promise<StructureRecipeResponse>;
  /**
   * BUT-1561: the global aggregate LLM cap gate. The retry calls
   * `runStructureRecipe` directly (not the `withRateLimit`-wrapped callable),
   * so without this the retry's Vertex call bypassed `checkGlobalLimit` and
   * the shared `system/llmLimits` counter under-reported real Vertex volume.
   * Production resolves to `checkGlobalLimit`; when the dep is omitted (unit
   * tests that don't exercise the cap) it defaults to allow. Returning `false`
   * skips the retry and falls back to raw text — the same user-visible outcome
   * as a failed retry, but without spending the budget the cap is protecting.
   */
  checkGlobalLimit?: () => Promise<boolean>;
  /**
   * BUT-1655: the PER-USER cap gate. Like `checkGlobalLimit`, the retry calls
   * `runStructureRecipe` directly rather than the `withRateLimit`-wrapped
   * callable, so without this the retry never consumed the caller's per-user
   * `structureRecipe` bucket (token bucket + BUT-1477 daily cap) — a user could
   * make one extra structureRecipe call per import beyond their budget. Checked
   * BEFORE `checkGlobalLimit` so a user already over their own cap can't inflate
   * the shared `system/llmLimits` counter (the ordering BUT-1577 established for
   * the wrapped path). Production resolves to `checkRateLimit(uid,
   * 'structureRecipe') → allowed`; omitted → allow (unit tests not exercising
   * the cap). Returning `false` skips the retry and falls back to raw text — the
   * same user-visible outcome as a failed retry, without spending the budget.
   */
  checkUserLimit?: () => Promise<boolean>;
  /** Test seam for time. Production resolves to `Date.now`. */
  now?: () => number;
  /** Override the budget threshold (ms). Default `MIN_REMAINING_BUDGET_MS`. */
  minRemainingBudgetMs?: number;
  /** Total parent-function timeout (ms). Default `OCR_FUNCTION_TIMEOUT_MS`. */
  totalBudgetMs?: number;
  /**
   * BUT-1053: canonical user locale (e.g. 'sv', 'en') forwarded from the
   * parent OCR request. Threaded into the structureRecipe retry request so
   * the respond-in-locale instruction applies on the retry path too.
   */
  locale?: string;
}

// =============================================================================
// Budget constants
// =============================================================================

/**
 * Total OCR function timeout in ms. Mirrors `timeoutSeconds: 120` on
 * `ocrRecipeImage` — keep in sync if that value changes.
 */
export const OCR_FUNCTION_TIMEOUT_MS = 120_000;

/**
 * Minimum remaining wall time required to attempt the retry.
 *
 * `structureRecipe` itself runs at `timeoutSeconds: 60`. We need its full
 * 60s ceiling plus a 5s margin for ADC token resolution, network jitter,
 * and the post-call response packaging in `ocrRecipeImage`. Total: 65s.
 */
export const MIN_REMAINING_BUDGET_MS = 65_000;

// =============================================================================
// Orchestrator
// =============================================================================

/**
 * Run the structureRecipe retry path for a failed OCR image-mode parse.
 *
 * Decision tree:
 *  - `rawText` empty/whitespace → skip (`retryOutcome = 'skipped_no_text'`)
 *  - elapsed time leaves < `minRemainingBudgetMs` of headroom → skip
 *    (`retryOutcome = 'skipped_budget'`)
 *  - per-user cap tripped (`checkUserLimit()` → false) → skip
 *    (`retryOutcome = 'skipped_user_limit'`) — checked before the global cap so
 *    an over-cap user never increments the shared counter (BUT-1577 ordering)
 *  - global LLM cap tripped (`checkGlobalLimit()` → false) → skip
 *    (`retryOutcome = 'skipped_global_limit'`)
 *  - structureRecipe returns success → forward recipe
 *    (`retryOutcome = 'success'`)
 *  - structureRecipe returns success: false OR throws → record attempt,
 *    fall back to raw text (`retryOutcome = 'failure'`)
 */
export async function runOcrRetry(
  rawText: string | null | undefined,
  ocrStartMs: number,
  authUidHash: string,
  deps: RetryDeps
): Promise<RetryResult> {
  const now = deps.now ?? Date.now;
  const minRemaining =
    deps.minRemainingBudgetMs ?? MIN_REMAINING_BUDGET_MS;
  const totalBudget = deps.totalBudgetMs ?? OCR_FUNCTION_TIMEOUT_MS;

  // Guard 1: no text to retry on.
  if (!rawText || rawText.trim().length === 0) {
    return {
      additionalCost: 0,
      retryCount: 0,
      retryOutcome: "skipped_no_text",
    };
  }

  // Guard 2: budget. If we've already burned more than `totalBudget -
  // minRemaining`, don't even start — the structureRecipe call would
  // probably exceed the parent function's timeout.
  const elapsedMs = now() - ocrStartMs;
  const remainingMs = totalBudget - elapsedMs;
  if (remainingMs < minRemaining) {
    logger.info(
      `[ocrRetry] Skipping retry — budget exceeded ` +
        `(elapsed=${elapsedMs}ms, remaining=${remainingMs}ms, ` +
        `min_required=${minRemaining}ms)`
    );
    return {
      additionalCost: 0,
      retryCount: 0,
      retryOutcome: "skipped_budget",
    };
  }

  // Guard 3: structureRecipe enforces a 20-char minimum. Skip if rawText is
  // below the threshold — there's nothing the LLM can do with that little
  // text, and we'd just throw `invalid-argument`.
  if (rawText.trim().length < 20) {
    return {
      additionalCost: 0,
      retryCount: 0,
      retryOutcome: "skipped_no_text",
    };
  }

  // Guard 4 (BUT-1655): the PER-USER cap. Checked BEFORE the global cap so a
  // user already over their own `structureRecipe` budget can't inflate the
  // shared `system/llmLimits` counter — the ordering BUT-1577 established for
  // the `withRateLimit` path, applied here to the retry's direct
  // `runStructureRecipe` call. `checkRateLimit` (the production resolver) is
  // check-and-consume in one transaction and fails CLOSED on Firestore error,
  // so a false result skips the retry and falls back to raw text without
  // spending the budget. Omitted dep → allow (unit tests not exercising caps).
  if (deps.checkUserLimit) {
    const withinUserLimit = await deps.checkUserLimit();
    if (!withinUserLimit) {
      logger.info(
        "[ocrRetry] Skipping retry — per-user cap reached; " +
          "falling back to rawText"
      );
      return {
        additionalCost: 0,
        retryCount: 0,
        retryOutcome: "skipped_user_limit",
      };
    }
  }

  // Guard 5 (BUT-1561): the global aggregate LLM cap. `checkGlobalLimit`
  // atomically checks AND increments the shared `system/llmLimits` counter, so
  // calling it here both bills the retry's real Vertex call against the global
  // budget (fixing the under-count) and stops the retry when the cap is tripped.
  // Only reached once the text/budget/per-user guards pass, so a skipped retry
  // never inflates the counter. Omitted dep → allow (unit tests not exercising
  // caps).
  if (deps.checkGlobalLimit) {
    const withinGlobalLimit = await deps.checkGlobalLimit();
    if (!withinGlobalLimit) {
      logger.warn(
        "[ocrRetry] Skipping retry — global LLM cap reached; " +
          "falling back to rawText"
      );
      return {
        additionalCost: 0,
        retryCount: 0,
        retryOutcome: "skipped_global_limit",
      };
    }
  }

  // Attempt the retry.
  try {
    const result = await deps.structureRecipe(
      // BUT-2317: rawText came from the image reader, so the retry keeps its
      // unreadable-line marker instead of guessing.
      { text: rawText, mode: "extract", locale: deps.locale, fromImageOcr: true },
      authUidHash
    );

    if (result.success && result.recipe) {
      return {
        recipe: result.recipe,
        additionalCost: result.estimatedCost,
        retryCount: 1,
        retryOutcome: "success",
        promptVersion: result.promptVersion,
        modelId: result.modelId,
      };
    }

    // structureRecipe returned a structured failure (parse error, kill
    // switch, etc). The attempt was made — bill the cost, mark failure.
    return {
      additionalCost: result.estimatedCost ?? 0,
      retryCount: 1,
      retryOutcome: "failure",
      promptVersion: result.promptVersion,
    };
  } catch (error) {
    // structureRecipe threw (HttpsError, rate limit, network, etc).
    // We swallow the error and fall back to the rawText response — losing
    // partial success here is exactly what BUT-559 is fixing.
    logger.warn(
      "[ocrRetry] structureRecipe threw during retry, falling back to rawText",
      error
    );
    return {
      additionalCost: 0,
      retryCount: 1,
      retryOutcome: "failure",
    };
  }
}
