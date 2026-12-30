/**
 * The two questions about a web page's lines (`pageLines`, `skippedLines` in
 * `structureRecipe`). Their instructions are fixed in the code: neither
 * `system/prompts` nor the respond-in-locale line touches them, since the app
 * needs quotes in the page's own words.
 */

import { HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import {
  calculateGeminiCost,
  extractResponseText,
  getGeminiClient,
  getPageLinesFallbackModel,
  getPageLinesModel,
  getVisionClient,
  pricingForModel,
  VISION_MODEL,
} from "./gemini-client";
import {
  describeError,
  geminiSdk,
  isModelNotFoundError,
  type GeminiRequest,
  type GeminiResponse,
} from "./gemini-sdk";
import { captureLlmSample, domainFromUrl, isYoutubeSource } from "./llm-sample-capture";
import {
  buildPageLinesPrompt,
  buildSkippedLinesPrompt,
  lineNumbers,
  MAX_ASKED_LINES,
  PAGE_LINES_PROMPT_VERSION,
  PAGE_LINES_SYSTEM_PROMPT,
  parsePageLinesAnswer,
  parseSkippedLinesAnswer,
  preparePageLines,
  SKIPPED_LINES_SYSTEM_PROMPT,
  type InputProblem,
  type PageLinesInput,
} from "./page-lines";
import { scrubUrlParams } from "./pii-scrubber";
import { asCallableError, killSwitchRefusal } from "./structure-recipe-shared";
import type {
  RunStructureRecipeDeps,
  StructureRecipeRequest,
  StructureRecipeResponse,
} from "./structure-recipe";

export type PageLinesMode = "pageLines" | "skippedLines";

export const isPageLinesMode = (mode: unknown): mode is PageLinesMode =>
  mode === "pageLines" || mode === "skippedLines";

interface Question {
  input: PageLinesInput;
  systemPrompt: string;
  userPrompt: string;
  asked: number[];
}

function readQuestion(
  mode: PageLinesMode,
  req: StructureRecipeRequest
): Question | InputProblem {
  const input = preparePageLines(req.lines, req.pageTitle);
  if ("problem" in input) return input;
  if (mode === "pageLines") {
    return {
      input,
      systemPrompt: PAGE_LINES_SYSTEM_PROMPT,
      userPrompt: buildPageLinesPrompt(input),
      asked: [],
    };
  }
  const chosen = lineNumbers(req.chosenLines, input.lines.length);
  const asked = lineNumbers(req.askedLines, input.lines.length);
  if (!chosen || !asked) return { problem: "invalid_line_numbers" };
  if (asked.length === 0) return { problem: "no_asked_lines" };
  if (asked.length > MAX_ASKED_LINES) return { problem: "too_many_asked_lines" };
  return {
    input,
    systemPrompt: SKIPPED_LINES_SYSTEM_PROMPT,
    userPrompt: buildSkippedLinesPrompt(input, chosen, asked),
    asked,
  };
}

/**
 * Asks the photo profile's model, which was the better one at this in the
 * measurement, and on NOT_FOUND the text profile's. Both answer inside the EU.
 */
async function generate(
  request: GeminiRequest
): Promise<{ response: GeminiResponse; modelId: string }> {
  const model = getPageLinesModel(getVisionClient());
  try {
    return { response: await model.generateContent(request), modelId: model.id };
  } catch (error) {
    if (!isModelNotFoundError(error)) throw error;
    const fallback = getPageLinesFallbackModel(getGeminiClient());
    logger.warn("structure_recipe.page_lines_model_not_found", {
      event: "structure_recipe.page_lines_model_not_found",
      failedModelId: model.id,
      modelId: fallback.id,
    });
    return { response: await fallback.generateContent(request), modelId: fallback.id };
  }
}

export async function runPageLines(
  mode: PageLinesMode,
  req: StructureRecipeRequest,
  authUidHash: string,
  deps?: RunStructureRecipeDeps
): Promise<StructureRecipeResponse> {
  const startMs = Date.now();
  let modelId: string = VISION_MODEL;
  const emitTiming = (success: boolean, extra?: Record<string, unknown>): void => {
    logger.info("structure_recipe.complete", {
      event: "structure_recipe.complete",
      durationMs: Date.now() - startMs,
      mode,
      success,
      modelId,
      promptVersion: PAGE_LINES_PROMPT_VERSION,
      ...(extra ?? {}),
    });
  };
  const failed = (
    reason: string,
    error: string,
    estimatedCost: number,
    extra?: Record<string, unknown>
  ): StructureRecipeResponse => {
    emitTiming(false, { reason, ...(extra ?? {}) });
    return {
      success: false,
      reason,
      error,
      estimatedCost,
      promptVersion: PAGE_LINES_PROMPT_VERSION,
      modelId,
    };
  };

  try {
    const refusal = await killSwitchRefusal(deps?.loadKillSwitch);
    if (refusal) return failed(refusal.reason, refusal.error, 0);

    const question = readQuestion(mode, req);
    if ("problem" in question) {
      throw new HttpsError("invalid-argument", "Sidans rader kan inte läsas.", {
        reason: question.problem,
      });
    }
    const { input, userPrompt, asked } = question;

    const answered = await generate({
      contents: [{ role: "user", parts: [{ text: userPrompt }] }],
      systemInstruction: question.systemPrompt,
    });
    modelId = answered.modelId;
    const { response } = answered;
    const content = extractResponseText(response);
    const usage = response.usageMetadata;
    const extras = {
      lineCount: input.lines.length,
      textLength: input.numbered.length,
      promptTokenCount: usage?.promptTokenCount,
      candidatesTokenCount: usage?.candidatesTokenCount,
      cachedContentTokenCount: usage?.cachedContentTokenCount,
    };
    if (!content) {
      return failed("empty_response", "Inget svar från AI-tjänsten.", 0.01, extras);
    }
    const cost = calculateGeminiCost(usage, undefined, pricingForModel(modelId));

    // BUT-2609: text from YouTube may not be kept to improve our own reading.
    if (!deps?.suppressSampleCapture && !isYoutubeSource(req.sourceUrl)) {
      await (deps?.captureSample ?? captureLlmSample)({
        mode,
        inputKind: "text",
        scrubbedInput: userPrompt,
        rawLlmResponse: content,
        promptVersion: PAGE_LINES_PROMPT_VERSION,
        promptSource: "default",
        domain:
          typeof req.sourceUrl === "string"
            ? domainFromUrl(scrubUrlParams(req.sourceUrl))
            : undefined,
        authUidHash,
        modelId,
        promptTokenCount: usage?.promptTokenCount,
        candidatesTokenCount: usage?.candidatesTokenCount,
      });
    }

    // An answer cut at the token cap can end between two ingredients and still
    // be read, so it is never used.
    const unreadable = (reason: string) =>
      failed(reason, "Kunde inte tolka AI-svaret.", cost, extras);
    if (response.candidates?.[0]?.finishReason === geminiSdk().FinishReason.MAX_TOKENS) {
      return unreadable("answer_truncated");
    }

    const answer = {
      success: true,
      ...(input.commentsOmitted ? { commentsOmitted: true } : {}),
      estimatedCost: cost,
      promptVersion: PAGE_LINES_PROMPT_VERSION,
      modelId,
    };
    if (mode === "skippedLines") {
      const verdicts = parseSkippedLinesAnswer(content, asked);
      if (!verdicts) return unreadable("answer_unreadable");
      emitTiming(true, {
        ...extras,
        askedCount: asked.length,
        recipeCount: verdicts.filter((v) => v.kind === "recipe").length,
      });
      return { ...answer, skippedLines: verdicts };
    }

    const read = parsePageLinesAnswer(content, input.lines);
    if (read.kind === "unreadable") return unreadable("answer_unreadable");
    if (read.kind === "not_a_recipe") {
      return failed("not_a_recipe", "Den här sidan ser inte ut som ett recept.", cost, extras);
    }
    emitTiming(true, {
      ...extras,
      ingredientCount: read.recipe.groups.reduce((n, g) => n + g.rows.length, 0),
      unplacedIngredients: read.recipe.unplacedIngredients,
    });
    return { ...answer, pageLines: read.recipe };
  } catch (error) {
    // Retries belong to the app (ADR-001).
    logger.error("[structureRecipe] Error:", describeError(error));
    const mapped = asCallableError(error);
    emitTiming(false, mapped.log);
    throw mapped.error;
  }
}
