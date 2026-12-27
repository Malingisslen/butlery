/** What every mode of `structureRecipe` shares: the stop switch and the errors
 *  the app may see. */

import { getFirestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";

/**
 * BUT-439: kill-switch flag bag, returned by the test seam below. Both
 * fields are optional; missing/undefined means "not killed" (fail open).
 */
export interface KillSwitchConfig {
  aiEnabled?: boolean;
  llmParserEnabled?: boolean;
}

/**
 * Test seam for the BUT-439 kill-switch lookup. Production resolves to a
 * Firestore read of `system/config`; tests inject a stub returning the
 * desired flag combination.
 */
export type LoadKillSwitch = () => Promise<KillSwitchConfig | undefined>;

async function defaultLoadKillSwitch(): Promise<KillSwitchConfig | undefined> {
  const configDoc = await getFirestore().doc("system/config").get();
  if (!configDoc.exists) return undefined;
  const data = configDoc.data() as KillSwitchConfig | undefined;
  return data;
}

/**
 * BUT-439: dual-control kill switch; undefined means the call may go on.
 *   - `aiEnabled` (master): kills ALL Vertex calls across the app.
 *   - `llmParserEnabled` (per-feature): kills ONLY the recipe-parse
 *     pipeline (structureRecipe + the OCR text-mode retry path).
 *     Use this when AI is functional but a specific prompt regression
 *     is producing junk output and the parse pipeline must be paused
 *     without taking down OCR vision and other LLM-fronted features.
 *
 * Both flags fail open on missing doc / missing field — this is a
 * resilience choice (see docs/ops/llm-kill-switch-runbook.md). A failed read
 * throws, which the caller turns into an `internal` HttpsError (fail closed
 * for the user, but not silently bypassed).
 */
export async function killSwitchRefusal(
  load: LoadKillSwitch = defaultLoadKillSwitch
): Promise<{ reason: string; error: string } | undefined> {
  const config = await load();
  if (config?.aiEnabled === false) {
    return { reason: "kill_switch_ai", error: "AI-funktioner är tillfälligt avstängda." };
  }
  if (config?.llmParserEnabled === false) {
    return {
      reason: "kill_switch_llm_parser",
      error: "AI-receptolkning är tillfälligt avstängd.",
    };
  }
  return undefined;
}

/** The error the app gets, and what the timing log says about it. */
export function asCallableError(error: unknown): {
  error: HttpsError;
  log: Record<string, unknown>;
} {
  if (error instanceof HttpsError) {
    return { error, log: { reason: "https_error", code: error.code } };
  }
  if (error instanceof Error && error.message.includes("rate limit")) {
    return {
      error: new HttpsError(
        "resource-exhausted",
        "AI-tjänsten är tillfälligt överbelastad. Försök igen om en stund."
      ),
      log: { reason: "rate_limited" },
    };
  }
  return {
    error: new HttpsError(
      "internal",
      "Ett fel uppstod vid AI-bearbetning. Försök igen."
    ),
    log: { reason: "internal_error" },
  };
}
