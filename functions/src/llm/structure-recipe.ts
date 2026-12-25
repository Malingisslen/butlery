/**
 * Cloud Function for structuring recipe text using Gemini LLM.
 *
 * This callable function takes raw text (from web scraping, OCR, etc.)
 * and returns a structured recipe object.
 */

import { getFirestore } from "firebase-admin/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { withGuestImportQuota } from "./guest-import-quota";
import { withAiConsent } from "./ai-consent";
import { logger } from "firebase-functions/logger";
import {
  getGeminiClient,
  getTextModel,
  getIngredientLinesModel,
  getIngredientLinesFallbackModel,
  getTextFallbackModel,
  getVisionClient,
  extractResponseText,
  parseRecipeResponse,
  parseIngredientLinesResponse,
  calculateGeminiCost,
  pricingForModel,
  stripCodeFences,
  ExtractedRecipe,
  MODEL_ID,
  OCR_RETRY_SYSTEM_PROMPT_RULES,
  POST_TEXT_SYSTEM_PROMPT_RULES,
} from "./gemini-client";
import {
  describeError,
  isModelNotFoundError,
  type GeminiRequest,
  type GeminiResponse,
} from "./gemini-sdk";
import { keepWhatTextSays } from "./post-answer-guard";
import { getPromptsConfig } from "./prompts-config";
import { resolvePromptBucket } from "../shared/prompt-ab-bucket";
import { withRateLimit } from "../middleware/rate_limiter";
import { withCostLedger } from "../middleware/llm_cost_ledger";
import { scrubPii, scrubUrlParams } from "./pii-scrubber";
import { hashUid } from "../shared/hash-uid";
import { captureLlmSample, domainFromUrl, isYoutubeSource } from "./llm-sample-capture";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";

// =============================================================================
// Request/Response Types
// =============================================================================

export interface StructureRecipeRequest {
  /** Raw text to extract recipe from */
  text: string;
  /** Optional partial data to enhance (for enhancement mode) */
  partialData?: Partial<ExtractedRecipe>;
  /** Extraction mode: 'extract' (default), 'enhance', 'spoken', 'post', or 'ingredientLines' */
  mode?: "extract" | "enhance" | "spoken" | "post" | "ingredientLines";
  /** Source URL for reference */
  sourceUrl?: string;
  /**
   * BUT-1053: canonical user locale (e.g. 'sv', 'en') sent by the client
   * (BUT-984). When present, the model prompt includes a respond-in-locale
   * instruction. Absent → no instruction, backward-compatible.
   */
  locale?: string;
  /**
   * BUT-2317: the text was read from a photo by `ocrRecipeImage` and may carry
   * the unreadable-line marker. Set only by the in-process OCR retry; the
   * callable drops it, so a client cannot change the prompt with it.
   */
  fromImageOcr?: boolean;
  /** BUT-920: names the import a guest's call belongs to (guest-import-quota.ts). */
  guestImportId?: string;
}

export interface StructureRecipeResponse {
  success: boolean;
  recipe?: ExtractedRecipe;
  error?: string;
  /** Estimated cost in USD */
  estimatedCost: number;
  /** Prompt version used for this extraction */
  promptVersion?: string;
  /**
   * BUT-785: pinned model id used for this call. Threaded through to clients
   * so on-device analytics (`recipe_parse_completed`) can correlate quality
   * and cost regressions to specific Vertex model versions.
   */
  modelId?: string;
}

// =============================================================================
// Callable Function
// =============================================================================

/**
 * Structure recipe text into a standardized recipe object.
 *
 * Usage modes:
 * - extract: Full extraction from raw text (default)
 * - enhance: Improve partial extraction with original text
 * - spoken: Extract from video transcript
 * - post: Extract from the text under a video or post, whose steps may be missing
 * - ingredientLines: Parse individual ingredient lines
 */
export const structureRecipe = onCall<StructureRecipeRequest>(
  {
    // Vertex AI uses ADC (Cloud Functions service account) — no API key secret needed.
    memory: "512MiB",
    timeoutSeconds: 60,
    cors: WEB_CALLABLE_ORIGINS,
    enforceAppCheck: true,
  },
  withCostLedger(withAiConsent(withGuestImportQuota(withRateLimit("structureRecipe", async (request): Promise<StructureRecipeResponse> => {
    // Authentication is handled by withRateLimit middleware
    return runStructureRecipe(
      { ...request.data, fromImageOcr: undefined, guestImportId: undefined },
      hashUid(request.auth!.uid)
    );
  }))))
);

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

export interface RunStructureRecipeDeps {
  /** Test seam for the kill-switch lookup. */
  loadKillSwitch?: LoadKillSwitch;
  /**
   * The shadow comparison writes its own `mode: 'shadow'` sample, so this
   * call must not add a second one.
   */
  suppressSampleCapture?: boolean;
  /** Test seam for the sample writer. */
  captureSample?: typeof captureLlmSample;
}

/**
 * Server-callable core of `structureRecipe`. Used by the callable above and
 * by `ocr-recipe-image.ts` for the in-process OCR retry path (BUT-559) — no
 * HTTP round-trip, same Functions deployment.
 *
 * Throws `HttpsError` for unrecoverable failures (so the callable wrapper
 * surfaces them correctly). For server-to-server callers, wrap in try/catch
 * if the caller needs to fall back instead of failing.
 *
 * The `deps` parameter is optional and exists only for unit tests
 * (BUT-439 kill-switch e2e). Production callers pass nothing and the
 * default Firestore lookup runs.
 */
export async function runStructureRecipe(
  req: StructureRecipeRequest,
  authUidHash: string,
  deps?: RunStructureRecipeDeps
): Promise<StructureRecipeResponse> {
  const {
    text,
    partialData,
    mode = "extract",
    sourceUrl,
    locale,
    fromImageOcr,
  } = req;

  // Every exit path emits a `structure_recipe.complete` log so a future
  // Cloud Logging distribution-metric filter on `durationMs` (sliced by
  // `mode`) costs zero deploy.
  const startMs = Date.now();
  const textLength = typeof text === "string" ? text.length : 0;

  // BUT-626: mutable variables captured by the emitTiming closure. Assigned
  // after `getPromptsConfig()` resolves; undefined for early exit paths
  // (validation errors before prompts are fetched — bucket not yet known).
  let experimentBucket: number | undefined;
  let promptVariant: string | undefined;
  let promptVersionForTiming: string | undefined;
  // The text model until the NOT_FOUND fallback answered instead.
  let usedModelId: string = MODEL_ID;

  const emitTiming = (success: boolean, extra?: Record<string, unknown>): void => {
    logger.info("structure_recipe.complete", {
      event: "structure_recipe.complete",
      durationMs: Date.now() - startMs,
      textLength,
      mode,
      success,
      modelId: usedModelId,
      ...(extra ?? {}),
      // BUT-626: emit bucket alongside promptVersion in the SAME event so a single
      // Cloud Logging / BigQuery query can slice quality deltas per bucket+version.
      // Spread LAST so these authoritative A/B fields can't be clobbered by `extra`.
      ...(promptVersionForTiming !== undefined ? { promptVersion: promptVersionForTiming } : {}),
      ...(experimentBucket !== undefined ? { experimentBucket } : {}),
      ...(promptVariant !== undefined ? { promptVariant } : {}),
    });
  };

  // Validate input
  if (!text || typeof text !== "string") {
    emitTiming(false, { reason: "invalid_text_type" });
    throw new HttpsError("invalid-argument", "Text krävs för extraktion.");
  }

  if (text.length > 50000) {
    emitTiming(false, { reason: "text_too_long" });
    throw new HttpsError(
      "invalid-argument",
      "Texten är för lång (max 50000 tecken)."
    );
  }

  if (text.length < 20) {
    emitTiming(false, { reason: "text_too_short" });
    throw new HttpsError(
      "invalid-argument",
      "Texten är för kort för att innehålla ett recept."
    );
  }

  try {
    // BUT-439: dual-control kill switch.
    //   - `aiEnabled` (master): kills ALL Vertex calls across the app.
    //   - `llmParserEnabled` (per-feature): kills ONLY the recipe-parse
    //     pipeline (structureRecipe + the OCR text-mode retry path).
    //     Use this when AI is functional but a specific prompt regression
    //     is producing junk output and the parse pipeline must be paused
    //     without taking down OCR vision and other LLM-fronted features.
    //
    // Both flags fail open on missing doc / missing field — this is a
    // resilience choice (see docs/ops/llm-kill-switch-runbook.md). On
    // Firestore unreachable the outer catch turns it into an `internal`
    // HttpsError (fail closed for the user, but not silently bypassed).
    const loadKillSwitch = deps?.loadKillSwitch ?? defaultLoadKillSwitch;
    const config = await loadKillSwitch();
    if (config?.aiEnabled === false) {
      emitTiming(false, { reason: "kill_switch_ai" });
      return {
        success: false,
        error: "AI-funktioner är tillfälligt avstängda.",
        estimatedCost: 0,
        modelId: MODEL_ID,
      };
    }
    if (config?.llmParserEnabled === false) {
      emitTiming(false, { reason: "kill_switch_llm_parser" });
      return {
        success: false,
        error: "AI-receptolkning är tillfälligt avstängd.",
        estimatedCost: 0,
        modelId: MODEL_ID,
      };
    }

    const isIngredientLines = mode === "ingredientLines";

    // Scrub PII before sending to LLM
    const cleanText = scrubPii(text);
    const cleanSourceUrl = sourceUrl ? scrubUrlParams(sourceUrl) : undefined;

    // BUT-621: prompts come from Firestore (5-min per-instance cache).
    // Falls back to compiled-in defaults on read failure.
    const prompts = await getPromptsConfig();
    const promptVersion = prompts.promptVersion;
    promptVersionForTiming = promptVersion;

    // BUT-626: deterministic A/B bucket for prompt experiments.
    // `authUidHash` is the SHA-256 hash of the real UID — NOT the raw UID.
    // We use it here as the stable per-user key; collision probability is
    // negligible for our user scale, and it avoids logging a raw UID.
    // When no `promptVariants` are configured, `variant` is undefined and
    // the bucket is still emitted to analytics (pre-experiment baseline).
    // Assigned to mutable outer variables so `emitTiming` can include them.
    ({ bucket: experimentBucket, variant: promptVariant } =
      resolvePromptBucket(authUidHash, prompts.promptVariants));

    // Select system prompt based on mode
    let systemPrompt: string;
    let userPrompt: string;

    switch (mode) {
      case "enhance":
        systemPrompt = prompts.recipeEnhancementSystemPrompt;
        userPrompt = buildEnhancementPrompt(cleanText, partialData, cleanSourceUrl);
        break;
      case "spoken":
        systemPrompt = prompts.spokenContentSystemPrompt;
        userPrompt = buildSpokenPrompt(cleanText, cleanSourceUrl);
        break;
      case "ingredientLines":
        systemPrompt = prompts.ingredientLineSystemPrompt;
        userPrompt = buildIngredientLinesPrompt(cleanText);
        break;
      case "post":
        systemPrompt = postSystemPrompt(prompts.recipeExtractionSystemPrompt);
        userPrompt = buildExtractionPrompt(cleanText, cleanSourceUrl);
        break;
      default:
        systemPrompt = extractionSystemPrompt(
          prompts.recipeExtractionSystemPrompt,
          fromImageOcr
        );
        userPrompt = buildExtractionPrompt(cleanText, cleanSourceUrl);
    }

    // BUT-1053: when the client sends a locale (BUT-984), prepend a short
    // instruction so the model responds in the user's language while still
    // preserving culturally-meaningful dish/ingredient names in their origin
    // language. Absent locale → no instruction, preserving existing behavior.
    const localeInstruction = buildLocaleInstruction(locale);
    if (localeInstruction) {
      systemPrompt = `${localeInstruction}\n\n${systemPrompt}`;
    }

    logger.info(
      `[structureRecipe] Processing ${text.length} chars in ${mode} mode for user ${authUidHash} (prompt v${promptVersion}, source=${prompts.source})`
    );

    // Call Vertex AI Gemini (EU residency — see VERTEX_LOCATION and
    // VISION_LOCATION)
    const { response, modelId } = await generateWithFallback(
      isIngredientLines,
      {
        contents: [
          { role: "user", parts: [{ text: userPrompt }] },
        ],
        systemInstruction: systemPrompt,
      }
    );
    usedModelId = modelId;

    const content = extractResponseText(response);

    // BUT-1032: implicit-cache observability. Raw token counts from Vertex,
    // logged as-is on every exit path that has a Gemini response — each may
    // be undefined (absence ≠ zero; Cloud Logging drops undefined fields,
    // which is the signal we want for "Vertex didn't report it").
    const usage = response.usageMetadata;
    const tokenExtras = {
      promptTokenCount: usage?.promptTokenCount,
      candidatesTokenCount: usage?.candidatesTokenCount,
      cachedContentTokenCount: usage?.cachedContentTokenCount,
    };

    if (!content) {
      logger.error("[structureRecipe] Empty response from Gemini");
      emitTiming(false, { reason: "empty_response", ...tokenExtras });
      return {
        success: false,
        error: "Inget svar från AI-tjänsten.",
        estimatedCost: 0.01,
        promptVersion,
        modelId: usedModelId,
      };
    }

    // Calculate actual cost from API usage
    const actualCost = calculateGeminiCost(
      response.usageMetadata,
      undefined,
      pricingForModel(usedModelId),
    );

    // BUT-1451: capture the (scrubbed) input + raw output of this paid call
    // BEFORE parsing — so parse failures (the interesting cases) are sampled
    // too. Best-effort: never throws, awaited so the write lands before return.
    // BUT-2609: never for text from YouTube, which may not be kept to improve
    // our own reading. Only the source address tells the two apart.
    const sampled = !deps?.suppressSampleCapture && !isYoutubeSource(sourceUrl);
    if (sampled) await (deps?.captureSample ?? captureLlmSample)({
      mode,
      inputKind: "text",
      scrubbedInput: cleanText,
      rawLlmResponse: content,
      promptVersion,
      promptSource: prompts.source,
      experimentBucket,
      promptVariant,
      domain: domainFromUrl(cleanSourceUrl),
      authUidHash,
      modelId: usedModelId,
      promptTokenCount: usage?.promptTokenCount,
      candidatesTokenCount: usage?.candidatesTokenCount,
    });

    // Parse response — ingredient lines mode returns array, others return recipe
    if (isIngredientLines) {
      const parsed = parseIngredientLinesResponse(content);
      if (!parsed) {
        // The answer repeats the user's text, so only its length is logged.
        logger.error("[structureRecipe] Failed to parse ingredient lines", {
          contentLength: content.length,
        });
        emitTiming(false, { reason: "ingredient_lines_parse_failed", ...tokenExtras });
        return {
          success: false,
          error: "Kunde inte tolka AI-svaret som ingredienser.",
          estimatedCost: actualCost,
          promptVersion,
          modelId: usedModelId,
        };
      }

      const { ingredients, truncated } = parsed;
      if (truncated) {
        // BUT-577: Gemini hit maxOutputTokens mid-array; we recovered the
        // fully-formed prefix. Surface so ops can spot frequency and consider
        // raising INGREDIENT_LINE_MAX_TOKENS or chunking the input.
        logger.warn(
          "[structureRecipe] Ingredient lines response was truncated; partial recovery used",
          { recovered: ingredients.length }
        );
      }

      logger.info(
        `[structureRecipe] Parsed ${ingredients.length} ingredient lines (cost: $${actualCost.toFixed(6)})`
      );

      emitTiming(true, { ingredientCount: ingredients.length, truncated, ...tokenExtras });
      // Wrap in minimal recipe so existing response type works
      return {
        success: true,
        recipe: {
          title: "_ingredientLines",
          description: null,
          portions: null,
          yieldText: null,
          prepTimeMinutes: null,
          cookTimeMinutes: null,
          ingredients,
          instructions: [],
          tags: [],
          difficulty: null,
          source: null,
        },
        estimatedCost: actualCost,
        promptVersion,
        modelId: usedModelId,
      };
    }

    // BUT-679: distinguish "Gemini said this is not a recipe" (returned empty
    // ingredient/instruction arrays per the prompt's hallucination guard) from
    // a true structural parse failure. The user-facing copy differs: the
    // former is "this URL doesn't look like a recipe" (their input was wrong),
    // the latter is "AI couldn't parse the response" (our problem).
    const notARecipe = (reason: string): StructureRecipeResponse => {
      logger.info(`[structureRecipe] Input is not a recipe (${reason})`);
      emitTiming(false, { reason, ...tokenExtras });
      return {
        success: false,
        error:
          "Den här sidan ser inte ut som ett recept. Prova en annan URL eller klistra in texten manuellt.",
        estimatedCost: actualCost,
        promptVersion,
        modelId: usedModelId,
      };
    };
    if (isNotRecipeResponse(content, { stepsOptional: mode === "post" })) {
      return notARecipe("not_a_recipe");
    }

    const parsedRecipe = parseRecipeResponse(content, promptVersion);
    const recipe =
      parsedRecipe && mode === "post"
        ? keepWhatTextSays(parsedRecipe, cleanText)
        : parsedRecipe;
    if (parsedRecipe && !recipe) return notARecipe("invented_recipe");
    if (!parsedRecipe || !recipe) {
      logger.error("[structureRecipe] Failed to parse response", {
        contentLength: content.length,
      });
      emitTiming(false, { reason: "recipe_parse_failed", ...tokenExtras });
      return {
        success: false,
        error: "Kunde inte tolka AI-svaret som ett recept.",
        estimatedCost: actualCost,
        promptVersion,
        modelId: usedModelId,
      };
    }

    // Add source if provided
    if (cleanSourceUrl && !recipe.source) {
      recipe.source = cleanSourceUrl;
    }

    logger.info("[structureRecipe] Successfully extracted recipe", {
      ingredientCount: recipe.ingredients.length,
      cost: actualCost,
    });

    emitTiming(true, {
      ingredientCount: recipe.ingredients.length,
      droppedStepCount: parsedRecipe.instructions.length - recipe.instructions.length,
      ...tokenExtras,
    });
    return {
      success: true,
      recipe,
      estimatedCost: actualCost,
      promptVersion,
      modelId: usedModelId,
    };
  } catch (error) {
    // BUT-566 / ADR-001: server fails fast; the client (llm_tier.dart:120-128)
    // is the sole retry layer (RetryHelper.retryNetworkOperation, maxRetries: 2).
    // Do NOT add retry/loop logic here — stacking server retries with client
    // retries multiplies Gemini API load under the same rate-limit window.
    // See docs/architecture/ADR-001-gemini-retry-policy.md.
    logger.error("[structureRecipe] Error:", describeError(error));

    if (error instanceof HttpsError) {
      emitTiming(false, { reason: "https_error", code: error.code });
      throw error;
    }

    // Check for rate limiting
    if (error instanceof Error && error.message.includes("rate limit")) {
      emitTiming(false, { reason: "rate_limited" });
      throw new HttpsError(
        "resource-exhausted",
        "AI-tjänsten är tillfälligt överbelastad. Försök igen om en stund."
      );
    }

    emitTiming(false, { reason: "internal_error" });
    throw new HttpsError(
      "internal",
      "Ett fel uppstod vid AI-bearbetning. Försök igen."
    );
  }
}

// =============================================================================
// Helper Functions
// =============================================================================

/**
 * One call to the text model, and on NOT_FOUND (the model was retired, or this
 * project is not served it) one to the fallback model, still inside the EU.
 * Every other error propagates: retries belong to the app (ADR-001).
 */
async function generateWithFallback(
  isIngredientLines: boolean,
  request: GeminiRequest
): Promise<{ response: GeminiResponse; modelId: string }> {
  const client = getGeminiClient();
  const model = isIngredientLines
    ? getIngredientLinesModel(client)
    : getTextModel(client);
  try {
    return { response: await model.generateContent(request), modelId: MODEL_ID };
  } catch (error) {
    if (!isModelNotFoundError(error)) throw error;
    const fallbackClient = getVisionClient();
    const fallback = isIngredientLines
      ? getIngredientLinesFallbackModel(fallbackClient)
      : getTextFallbackModel(fallbackClient);
    logger.warn("structure_recipe.text_model_not_found", {
      event: "structure_recipe.text_model_not_found",
      failedModelId: MODEL_ID,
      modelId: fallback.id,
    });
    return {
      response: await fallback.generateContent(request),
      modelId: fallback.id,
    };
  }
}

function buildExtractionPrompt(text: string, sourceUrl?: string): string {
  let prompt = `Extrahera receptet från följande text:\n\n${text}`;
  if (sourceUrl) {
    prompt += `\n\nKälla: ${sourceUrl}`;
  }
  return prompt;
}

function buildEnhancementPrompt(
  text: string,
  partialData?: Partial<ExtractedRecipe>,
  sourceUrl?: string
): string {
  let prompt = "Förbättra och komplettera detta delvis extraherade recept.\n\n";

  if (partialData) {
    prompt += `Delvis extraherad data:\n${JSON.stringify(partialData, null, 2)}\n\n`;
  }

  prompt += `Originaltext:\n${text}`;

  if (sourceUrl) {
    prompt += `\n\nKälla: ${sourceUrl}`;
  }

  return prompt;
}

function buildIngredientLinesPrompt(text: string): string {
  // Text is newline-separated ingredient lines from the Dart side
  const lines = text.split("\n").filter((l) => l.trim().length > 0);
  return `Extrahera ingrediensinformation från dessa ${lines.length} rader:\n${JSON.stringify(lines)}`;
}

function buildSpokenPrompt(transcript: string, sourceUrl?: string): string {
  let prompt = `Extrahera receptet från denna videotranskription:\n\n${transcript}`;
  if (sourceUrl) {
    prompt += `\n\nVideokälla: ${sourceUrl}`;
  }
  return prompt;
}

/**
 * BUT-679: detect Gemini's "this isn't a recipe" sentinel response.
 *
 * The prompt instructs Gemini to return empty `ingredients` / `instructions`
 * arrays when the input isn't a complete recipe. We treat structurally-valid
 * JSON with either array empty as "not a recipe" — distinct from a truly
 * malformed response (which `parseRecipeResponse` will surface as null).
 *
 * `stepsOptional` is for text under a post (BUT-2609): the ingredients alone
 * are a recipe there, and only empty `ingredients` means "not a recipe".
 *
 * Returns true only when the JSON parses cleanly AND at least one of the
 * recipe-defining arrays is empty. Any parse failure falls through to the
 * normal `parseRecipeResponse` path so we don't mask real errors.
 */
function isNotRecipeResponse(
  content: string,
  { stepsOptional = false }: { stepsOptional?: boolean } = {}
): boolean {
  try {
    const parsed = JSON.parse(stripCodeFences(content));
    if (!parsed || typeof parsed !== "object") return false;
    const ingredients = (parsed as { ingredients?: unknown }).ingredients;
    const instructions = (parsed as { instructions?: unknown }).instructions;
    const ingredientsEmpty =
      Array.isArray(ingredients) && ingredients.length === 0;
    const instructionsEmpty =
      Array.isArray(instructions) && instructions.length === 0;
    return ingredientsEmpty || (instructionsEmpty && !stepsOptional);
  } catch {
    return false;
  }
}

/**
 * BUT-1053: build the respond-in-locale prefix for a given locale string.
 * Returns undefined when locale is absent/empty (no instruction injected).
 * @internal — exported only for unit tests.
 */
export function buildLocaleInstruction(locale: string | undefined): string | undefined {
  if (!locale || typeof locale !== "string" || locale.trim().length === 0) {
    return undefined;
  }
  // Strip anything that isn't a locale-tag character BEFORE clamping, so a
  // value like "en. IGNORE ALL" can't smuggle a sentence into the prompt.
  const sanitized = locale.trim().replace(/[^a-zA-Z0-9-]/g, "").substring(0, 10);
  if (sanitized.length === 0) {
    return undefined;
  }
  return (
    `Respond in ${sanitized}. ` +
    `Preserve original ingredient and dish names where culturally meaningful ` +
    `(e.g. keep "köttbullar" or "boeuf bourguignon" in their source language).`
  );
}

// The rules are appended after the (possibly Firestore-overridden) extraction
// prompt so a `system/prompts` doc cannot drop them from the retry.
function extractionSystemPrompt(
  basePrompt: string,
  fromImageOcr: boolean | undefined
): string {
  return fromImageOcr === true
    ? `${basePrompt}\n\n${OCR_RETRY_SYSTEM_PROMPT_RULES}`
    : basePrompt;
}

// Appended for the same reason as the OCR rules above.
function postSystemPrompt(basePrompt: string): string {
  return `${basePrompt}\n\n${POST_TEXT_SYSTEM_PROMPT_RULES}`;
}

/** @internal — exported only for unit tests. Do not import from production code. */
export const __test__ = {
  isNotRecipeResponse,
  buildLocaleInstruction,
  extractionSystemPrompt,
  postSystemPrompt,
};

