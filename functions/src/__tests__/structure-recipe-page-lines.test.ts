/**
 * The two page-line modes of `structureRecipe`, driven through the real
 * library with fetch replaced: which model is asked, what it is sent, what is
 * charged and stored, and what each failure tells the app.
 *
 * Run: npx ts-node src/__tests__/structure-recipe-page-lines.test.ts
 */

import { assertEqual, runTests, UnitCase } from "./_unit-runner";
import { captureRequests, stubGeminiAuth, type CapturedRequest } from "./_gemini-test-seams";
import { getGeminiClient, getVisionClient, TEXT_MODEL, VISION_MODEL } from "../llm/gemini-client";
import type { LlmSampleInput } from "../llm/llm-sample-capture";
import {
  PAGE_LINES_PROMPT_VERSION,
  PAGE_LINES_SYSTEM_PROMPT,
  SKIPPED_LINES_SYSTEM_PROMPT,
} from "../llm/page-lines";
import {
  runStructureRecipe,
  structureRecipe,
  type KillSwitchConfig,
  type StructureRecipeRequest,
  type StructureRecipeResponse,
} from "../llm/structure-recipe";

process.env.GOOGLE_CLOUD_PROJECT = "structure-recipe-page-lines-test";

const LINES = ["Bullar", "2 dl mjölk", "1 ägg", "Vispa ihop allt.", "Kontakt: anna@example.com"];
const POINTED = JSON.stringify({
  recipe: true,
  title: [0],
  groups: [{ head: null, rows: [1, 2] }],
  steps: [3],
});

const failure = (status: number): Response =>
  new Response(JSON.stringify({ error: { code: status, message: "x" } }), {
    status,
    headers: { "content-type": "application/json" },
  });

const answer = (text: string, finishReason = "STOP"): Response =>
  new Response(
    JSON.stringify({
      candidates: [{ content: { role: "model", parts: [{ text }] }, finishReason }],
      // 1M tokens each way, so the cost is the sum of the two rates.
      usageMetadata: { promptTokenCount: 1_000_000, candidatesTokenCount: 1_000_000 },
    }),
    { status: 200, headers: { "content-type": "application/json" } },
  );

interface Ran {
  sent: CapturedRequest[];
  samples: LlmSampleInput[];
  result?: StructureRecipeResponse;
  error?: { code?: string; details?: { reason?: string } };
}

async function run(
  answers: Response[],
  req: Record<string, unknown> = {},
  killSwitch: KillSwitchConfig = {},
): Promise<Ran> {
  stubGeminiAuth(getGeminiClient());
  stubGeminiAuth(getVisionClient());
  const out: Ran = { sent: [], samples: [] };
  out.sent = await captureRequests(
    async () => {
      try {
        out.result = await runStructureRecipe(
          { mode: "pageLines", lines: LINES, pageTitle: "Bullar", ...req } as unknown as StructureRecipeRequest,
          "test-hash",
          {
            loadKillSwitch: async () => killSwitch,
            captureSample: async (s) => {
              out.samples.push(s);
            },
          },
        );
      } catch (e) {
        out.error = e as Ran["error"];
      }
    },
    (n) => {
      const next = answers[n - 1];
      if (!next) throw new Error(`unexpected request ${n}`);
      return next;
    },
  );
  return out;
}

const systemOf = (r: CapturedRequest): unknown =>
  (r.body.systemInstruction as { parts: Array<{ text: string }> }).parts[0].text;
const userOf = (r: CapturedRequest): string =>
  (r.body.contents as Array<{ parts: Array<{ text: string }> }>)[0].parts[0].text;

const cases: UnitCase[] = [
  {
    name: "the first question asks 3.1 once with the measured instruction and scrubbed lines",
    fn: async () => {
      const { sent, result, samples } = await run([answer(POINTED)], {
        locale: "en",
        sourceUrl: "https://www.example.se/bullar?token=abc",
      });
      assertEqual(sent.length, 1, "requests");
      assertEqual(sent[0].url.pathname.includes(VISION_MODEL), true, sent[0].url.pathname);
      assertEqual(systemOf(sent[0]), PAGE_LINES_SYSTEM_PROMPT, "no locale line in front");
      assertEqual(
        userOf(sent[0]),
        "Sidans titel: Bullar\n\n0|Bullar\n1|2 dl mjölk\n2|1 ägg\n3|Vispa ihop allt.\n4|Kontakt: [EMAIL]",
        "user prompt",
      );
      assertEqual(result?.success, true, "success");
      assertEqual(JSON.stringify(result?.pageLines?.groups), '[{"head":null,"rows":[{"lines":[1]},{"lines":[2]}]}]', "rows");
      assertEqual(result?.recipe, undefined, "no recipe in the model's words");
      assertEqual(result?.modelId, VISION_MODEL, "modelId");
      assertEqual(result?.promptVersion, PAGE_LINES_PROMPT_VERSION, "promptVersion");
      assertEqual(result?.estimatedCost.toFixed(6), "1.925000", "cost at 3.1's rate");
      assertEqual(samples.length, 1, "samples");
      assertEqual(samples[0].mode, "pageLines", "sample mode");
      assertEqual(samples[0].domain, "example.se", "sample domain");
      assertEqual(samples[0].scrubbedInput?.includes("anna@"), false, "sample is scrubbed");
    },
  },
  {
    name: "a 404 asks 2.5 the same question, and it is charged at 2.5's rate",
    fn: async () => {
      const { sent, result, samples } = await run([failure(404), answer(POINTED)]);
      assertEqual(sent.length, 2, "requests");
      assertEqual(sent[1].url.pathname.includes(`/locations/europe-west4/publishers/google/models/${TEXT_MODEL}:`), true, sent[1].url.pathname);
      assertEqual(JSON.stringify(sent[1].body.contents), JSON.stringify(sent[0].body.contents), "contents");
      assertEqual(systemOf(sent[1]), systemOf(sent[0]), "system prompt");
      assertEqual(result?.modelId, TEXT_MODEL, "modelId");
      assertEqual(result?.estimatedCost, 0.5, "cost");
      assertEqual(samples[0].modelId, TEXT_MODEL, "sample model");
    },
  },
  {
    name: "no other failure reaches the fallback",
    fn: async () => {
      for (const status of [400, 403, 429, 500, 503]) {
        const { sent, error } = await run([failure(status)]);
        assertEqual(sent.length, 1, `requests after ${status}`);
        assertEqual(error?.code, "internal", `${status} fails the call`);
      }
    },
  },
  {
    name: "the second question gives every asked line a verdict",
    fn: async () => {
      const { sent, result, samples } = await run(
        [answer('{"rows":[{"l":2,"k":"annat"}]}')],
        { mode: "skippedLines", chosenLines: [1], askedLines: [2, 3] },
      );
      assertEqual(systemOf(sent[0]), SKIPPED_LINES_SYSTEM_PROMPT, "system prompt");
      assertEqual(
        userOf(sent[0]).endsWith("\n\nRedan valda ingrediensrader: [1]\nÖverhoppade rader att bedöma: [2,3]"),
        true,
        userOf(sent[0]),
      );
      assertEqual(
        JSON.stringify(result?.skippedLines),
        '[{"line":2,"kind":"other"},{"line":3,"kind":"recipe"}]',
        "verdicts",
      );
      assertEqual(samples[0].mode, "skippedLines", "sample mode");
    },
  },
  {
    name: "an answer cut at the token cap is not used, even when it can be read",
    fn: async () => {
      for (const req of [{}, { mode: "skippedLines", chosenLines: [], askedLines: [2] }]) {
        const { result } = await run([answer(POINTED, "MAX_TOKENS")], req);
        assertEqual(result?.success, false, "success");
        assertEqual(result?.reason, "answer_truncated", "reason");
        assertEqual(result?.estimatedCost.toFixed(6), "1.925000", "still charged");
      }
    },
  },
  {
    name: "each refusal in the answer has its own reason and keeps its cost",
    fn: async () => {
      const reason = async (text: string) => {
        const { result } = await run([answer(text)]);
        assertEqual(result?.success, false, text);
        assertEqual((result?.estimatedCost ?? 0) > 0, true, "charged");
        return result?.reason;
      };
      assertEqual(await reason(""), "empty_response", "empty");
      assertEqual(await reason("Jag kan inte"), "answer_unreadable", "prose");
      assertEqual(await reason('{"recipe":false}'), "not_a_recipe", "no recipe");
    },
  },
  {
    name: "bad input is refused before any request",
    fn: async () => {
      const refused: Array<[Record<string, unknown>, string]> = [
        [{ lines: undefined, text: LINES.join("\n") }, "invalid_lines_type"],
        [{ lines: ["a ".repeat(4000), ..."bcdefgh".split("").map((c) => `${c} `.repeat(4000))] }, "page_too_long"],
        [{ mode: "skippedLines", chosenLines: [99], askedLines: [2] }, "invalid_line_numbers"],
        [{ mode: "skippedLines", chosenLines: [1] }, "invalid_line_numbers"],
        [{ mode: "skippedLines", chosenLines: [1], askedLines: [] }, "no_asked_lines"],
        [{ mode: "someNewMode", text: LINES.join("\n") }, "unknown_mode"],
        [{ mode: 1, text: LINES.join("\n") }, "unknown_mode"],
      ];
      for (const [req, why] of refused) {
        const { sent, error } = await run([], req);
        assertEqual(sent.length, 0, `requests for ${why}`);
        assertEqual(error?.code, "invalid-argument", why);
        assertEqual(error?.details?.reason, why, "reason");
      }
    },
  },
  {
    name: "either stop switch answers without a request or a cost",
    fn: async () => {
      for (const off of [{ aiEnabled: false }, { llmParserEnabled: false }]) {
        const { sent, result } = await run([], {}, off);
        assertEqual(sent.length, 0, "requests");
        assertEqual(result?.success, false, "success");
        assertEqual(result?.estimatedCost, 0, "cost");
        assertEqual(result?.reason?.startsWith("kill_switch"), true, result?.reason ?? "");
      }
    },
  },
  {
    name: "a page from YouTube is read but not sampled",
    fn: async () => {
      const { result, samples } = await run([answer(POINTED)], {
        sourceUrl: "https://www.youtube.com/watch?v=abc",
      });
      assertEqual(result?.success, true, "success");
      assertEqual(samples.length, 0, "samples");
    },
  },
  {
    name: "the callable refuses a caller who is not signed in, in these modes too",
    fn: async () => {
      let code: string | undefined;
      const sent = await captureRequests(async () => {
        try {
          await structureRecipe.run({
            data: { mode: "pageLines", lines: LINES },
          } as unknown as Parameters<typeof structureRecipe.run>[0]);
        } catch (e) {
          code = (e as { code?: string }).code;
        }
      });
      assertEqual(code, "unauthenticated", "code");
      assertEqual(sent.length, 0, "requests");
    },
  },
];

runTests("structure-recipe-page-lines", cases);
