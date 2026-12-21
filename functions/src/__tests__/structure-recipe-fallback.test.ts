/**
 * The text call's NOT_FOUND fallback, driven through the real library with
 * fetch replaced: which host, model, schema and cap each request carries, and
 * what the answer says about the model that gave it.
 *
 * Run: npx ts-node src/__tests__/structure-recipe-fallback.test.ts
 */

import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import { captureRequests, stubGeminiAuth, type CapturedRequest } from "./_gemini-test-seams";
import {
  getGeminiClient,
  getVisionClient,
  TEXT_MODEL,
  VISION_MODEL,
} from "../llm/gemini-client";
import {
  runStructureRecipe,
  type StructureRecipeRequest,
  type StructureRecipeResponse,
} from "../llm/structure-recipe";

process.env.GOOGLE_CLOUD_PROJECT = "structure-recipe-fallback-test";

const RECIPE = JSON.stringify({
  title: "Pannkakor",
  ingredients: [{ amount: 3, unit: "dl", name: "mjölk" }],
  instructions: ["Vispa ihop allt."],
});

const json = (status: number, body: unknown): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

const failure = (status: number): Response =>
  json(status, { error: { code: status, message: "x" } });

const answer = (text: string): Response =>
  json(200, {
    candidates: [{ content: { role: "model", parts: [{ text }] } }],
    // 1M tokens each way, so the cost is the sum of the two rates.
    usageMetadata: { promptTokenCount: 1_000_000, candidatesTokenCount: 1_000_000 },
  });

async function run(
  answers: Array<() => Response>,
  mode: StructureRecipeRequest["mode"] = "extract",
): Promise<{ sent: CapturedRequest[]; result?: StructureRecipeResponse; error?: unknown }> {
  stubGeminiAuth(getGeminiClient());
  stubGeminiAuth(getVisionClient());
  let result: StructureRecipeResponse | undefined;
  let error: unknown;
  const sent = await captureRequests(
    async () => {
      try {
        result = await runStructureRecipe(
          { text: "Pannkakor: 3 dl mjölk. Vispa ihop allt.", mode },
          "test-hash",
          { loadKillSwitch: async () => ({}), suppressSampleCapture: true },
        );
      } catch (e) {
        error = e;
      }
    },
    (n) => {
      const next = answers[n - 1];
      if (!next) throw new Error(`unexpected request ${n}`);
      return next();
    },
  );
  return { sent, result, error };
}

const config = (r: CapturedRequest): Record<string, unknown> =>
  r.body.generationConfig as Record<string, unknown>;

const cases: UnitCase[] = [
  {
    name: "a working text model gets the only request",
    fn: async () => {
      const { sent, result } = await run([() => answer(RECIPE)]);
      assertEqual(sent.length, 1, "requests");
      assertEqual(result?.success, true, "success");
      assertEqual(result?.modelId, TEXT_MODEL, "modelId");
      assertEqual(result?.estimatedCost, 0.5, "cost at the text rate");
    },
  },
  {
    name: "a 404 sends the same question once to the fallback, inside the EU",
    fn: async () => {
      const { sent, result } = await run([() => failure(404), () => answer(RECIPE)]);
      assertEqual(sent.length, 2, "requests");
      assertEqual(sent[0].url.pathname.includes(TEXT_MODEL), true, "first the text model");
      assertEqual(sent[1].url.host, "aiplatform.eu.rep.googleapis.com", "fallback host");
      assertEqual(
        sent[1].url.pathname.endsWith(
          `/locations/eu/publishers/google/models/${VISION_MODEL}:generateContent`,
        ),
        true,
        sent[1].url.pathname,
      );
      assertEqual(
        JSON.stringify(sent[1].body.contents),
        JSON.stringify(sent[0].body.contents),
        "contents",
      );
      assertEqual(
        JSON.stringify(sent[1].body.systemInstruction),
        JSON.stringify(sent[0].body.systemInstruction),
        "system prompt",
      );
      const { thinkingConfig, ...rest } = config(sent[1]);
      assertEqual(JSON.stringify(rest), JSON.stringify(config(sent[0])), "schema and caps");
      assertEqual(
        (thinkingConfig as { thinkingLevel?: unknown }).thinkingLevel,
        "MINIMAL",
        "thinking",
      );
      assertEqual(result?.success, true, "success");
      assertEqual(result?.recipe?.title, "Pannkakor", "title");
      assertEqual(result?.modelId, VISION_MODEL, "modelId is the model that answered");
      assertEqual(result?.estimatedCost.toFixed(6), "1.925000", "cost at the fallback's rate");
    },
  },
  {
    name: "ingredient lines fall back with their own schema and cap",
    fn: async () => {
      const { sent, result } = await run(
        [
          () => failure(404),
          () => answer(JSON.stringify([{ amount: 3, unit: "dl", name: "mjölk" }])),
        ],
        "ingredientLines",
      );
      assertEqual(sent.length, 2, "requests");
      const { thinkingConfig: _thinking, ...rest } = config(sent[1]);
      assertEqual(JSON.stringify(rest), JSON.stringify(config(sent[0])), "schema and caps");
      assertEqual(result?.success, true, "success");
      assertEqual(result?.modelId, VISION_MODEL, "modelId");
    },
  },
  {
    name: "no other failure reaches the fallback",
    fn: async () => {
      for (const status of [400, 403, 429, 500, 503]) {
        const { sent, error } = await run([() => failure(status)]);
        assertEqual(sent.length, 1, `requests after ${status}`);
        assertEqual(error !== undefined, true, `${status} still fails the call`);
      }
      const network = await run([
        () => {
          throw new Error("fetch failed");
        },
      ]);
      assertEqual(network.sent.length, 1, "requests after a network failure");
      assertEqual(network.error !== undefined, true, "a network failure still fails the call");
    },
  },
  {
    name: "a 404 from both models fails the call after two requests",
    fn: async () => {
      const { sent, error } = await run([() => failure(404), () => failure(404)]);
      assertEqual(sent.length, 2, "requests");
      assertEqual((error as { code?: string }).code, "internal", "error code");
    },
  },
];

runTests("structure-recipe-fallback", cases);
