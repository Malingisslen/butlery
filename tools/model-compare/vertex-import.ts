/**
 * Model comparison for recipe import on Vertex AI (BUT-2596). First probes
 * every model on every EU location, then sends the import gate's recipes, with
 * the production prompt, schema and token cap, to each model that answered,
 * and scores the answers against the gold files and the recipe text itself.
 *
 * A model is written `publisher/id`, with `google` meaning Gemini:
 *   MODELS=google/gemini-3.1-flash-lite,anthropic/claude-haiku-5-5
 *
 * `claude-api/<id>` calls Anthropic's own API (ANTHROPIC_API_KEY) instead, to
 * measure a Claude model the project has no Vertex quota for.
 *
 * Run through .github/workflows/model-compare.yml.
 * Sends only the repository's own test recipes, never user data.
 */

import Anthropic from "@anthropic-ai/sdk";
import { GoogleAuth } from "google-auth-library";
import * as fs from "fs";
import * as path from "path";
import {
  buildUserPrompt,
  Case,
  loadCases,
  PageScore,
  RECIPE_JSON_SCHEMA,
  score,
} from "./recipe-import";
import {
  extractResponseText,
  getGeminiClient,
  getTextModel,
  RECIPE_EXTRACTION_SYSTEM_PROMPT,
} from "../../functions/src/llm/gemini-client";
import {
  bindModel,
  createVertexClient,
  euHostFor,
  geminiErrorStatus,
  ThinkingLevel,
} from "../../functions/src/llm/gemini-sdk";
import { amountErrors, AnswerIngredient, inventedNames } from "./source-checks";

const LOCATIONS = ["europe-west4", "eu"];

const publisherOf = (model: string): string => model.split("/")[0];
const locationsFor = (model: string): string[] =>
  publisherOf(model) === "claude-api" ? ["api"] : LOCATIONS;

interface Answer {
  text: string;
  inputTokens: number;
  outputTokens: number;
  stop: string;
}

interface Recipe {
  title: string;
  ingredients: AnswerIngredient[];
  instructions: string[];
}

interface VertexPage extends PageScore {
  amountsWrong: string[];
  amountsChecked: number;
  invented: string[];
  seconds: number;
}

interface VertexResult {
  model: string;
  location: string;
  inputTokens: number;
  outputTokens: number;
  pages: VertexPage[];
}

const project = process.env.GOOGLE_CLOUD_PROJECT ?? "";
const auth = new GoogleAuth({ scopes: "https://www.googleapis.com/auth/cloud-platform" });

async function askGemini(id: string, location: string, system: string, user: string): Promise<Answer> {
  const production = getTextModel(getGeminiClient()).config;
  const model = bindModel(createVertexClient(project, location), id, {
    ...production,
    // Gemini 3 thinks by default, and thinking bills at the output rate.
    ...(id.startsWith("gemini-2") ? {} : { thinkingConfig: { thinkingLevel: ThinkingLevel.MINIMAL } }),
  });
  const res = await model.generateContent({
    contents: [{ role: "user", parts: [{ text: user }] }],
    systemInstruction: system,
  });
  const usage = res.usageMetadata;
  return {
    text: extractResponseText(res),
    inputTokens: usage?.promptTokenCount ?? 0,
    outputTokens: (usage?.candidatesTokenCount ?? 0) + (usage?.thoughtsTokenCount ?? 0),
    stop: String(res.candidates?.[0]?.finishReason ?? ""),
  };
}

class HttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

async function rawPredict(publisher: string, id: string, location: string, body: object): Promise<unknown> {
  const token = await auth.getAccessToken();
  const url =
    `https://${euHostFor(location)}/v1/projects/${project}/locations/${location}` +
    `/publishers/${publisher}/models/${id}:rawPredict`;
  const res = await fetch(url, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new HttpError(res.status, (await res.text()).slice(0, 300));
  return res.json();
}

async function askClaude(id: string, location: string, system: string, user: string): Promise<Answer> {
  const body = {
    max_tokens: 4000,
    system,
    messages: [{ role: "user", content: user }],
    output_config: { effort: "low", format: { type: "json_schema", schema: RECIPE_JSON_SCHEMA } },
  };
  const res = (location === "api"
    ? await new Anthropic().messages.create({ ...body, model: id } as never)
    : await rawPredict("anthropic", id, location, { ...body, anthropic_version: "vertex-2023-10-16" })) as {
    content: { type: string; text?: string }[];
    stop_reason: string;
    usage: { input_tokens: number; output_tokens: number };
  };
  return {
    text: res.content.find((b) => b.type === "text")?.text ?? "",
    inputTokens: res.usage.input_tokens,
    outputTokens: res.usage.output_tokens,
    stop: res.stop_reason,
  };
}

async function askMistral(id: string, location: string, system: string, user: string): Promise<Answer> {
  const res = (await rawPredict("mistralai", id, location, {
    model: id,
    temperature: 0.3,
    max_tokens: 4000,
    messages: [{ role: "system", content: system }, { role: "user", content: user }],
    response_format: {
      type: "json_schema",
      json_schema: { name: "recipe", strict: true, schema: RECIPE_JSON_SCHEMA },
    },
  })) as {
    choices: { message: { content: string }; finish_reason: string }[];
    usage: { prompt_tokens: number; completion_tokens: number };
  };
  return {
    text: res.choices[0]?.message.content ?? "",
    inputTokens: res.usage.prompt_tokens,
    outputTokens: res.usage.completion_tokens,
    stop: res.choices[0]?.finish_reason ?? "",
  };
}

function ask(model: string, location: string, system: string, user: string): Promise<Answer> {
  const [publisher, id] = model.split("/");
  if (publisher === "google") return askGemini(id, location, system, user);
  if (publisher === "anthropic" || publisher === "claude-api") return askClaude(id, location, system, user);
  if (publisher === "mistralai") return askMistral(id, location, system, user);
  throw new Error(`unknown publisher in ${model}`);
}

function statusOf(e: unknown): string {
  const status = e instanceof HttpError ? e.status : geminiErrorStatus(e);
  const message = e instanceof Error ? e.message.replace(/\s+/g, " ").slice(0, 200) : typeof e;
  return `${status ?? "fel"}: ${message}`;
}

const pause = (ms: number): Promise<void> => new Promise((r) => setTimeout(r, ms));

/** Retries only "too many requests", which says nothing about the answer. */
async function askPatiently(model: string, location: string, user: string): Promise<Answer> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await ask(model, location, RECIPE_EXTRACTION_SYSTEM_PROMPT, user);
    } catch (e) {
      if (attempt >= 4 || !statusOf(e).startsWith("429")) throw e;
      await pause(5000 * 2 ** attempt);
    }
  }
}

async function probe(models: string[], log: (line: string) => void): Promise<Map<string, string>> {
  const served = new Map<string, string>();
  log("| Modell | Plats | Svar |");
  log("|---|---|---|");
  for (const model of models) {
    for (const location of locationsFor(model)) {
      let result: string;
      try {
        await ask(model, location, "Svara enligt schemat.", "Receptet: Kokt ägg. 1 ägg. Koka ägget i 8 minuter.");
        result = "svarar";
        if (!served.has(model)) served.set(model, location);
      } catch (e) {
        result = statusOf(e);
      }
      log(`| ${model} | ${location} | ${result.replace(/\|/g, "/")} |`);
    }
  }
  return served;
}

async function runCase(model: string, location: string, c: Case, answers: Record<string, unknown>[]): Promise<{ page: VertexPage; answer?: Answer }> {
  const started = Date.now();
  let recipe: Recipe | undefined;
  let answer: Answer | undefined;
  let error: string | undefined;
  try {
    answer = await askPatiently(model, location, buildUserPrompt(c));
    recipe = JSON.parse(answer.text) as Recipe;
  } catch (e) {
    error = answer ? `ogiltigt svar (${answer.stop})` : statusOf(e);
  }
  answers.push({ model, id: c.id, recipe, error });
  const ingredients = recipe?.ingredients ?? [];
  const amounts = amountErrors(c.text, c.gold.ingredients.map((i) => i.key), ingredients);
  return {
    answer,
    page: {
      ...score(c, recipe, error),
      amountsWrong: amounts.wrong,
      amountsChecked: amounts.checked,
      invented: inventedNames(c.text, ingredients),
      seconds: (Date.now() - started) / 1000,
    },
  };
}

function summary(results: VertexResult[]): string[] {
  const lines = [
    "",
    "| Modell | Recept | Fel | Titel nära | Ingredienser | Allergener | Mängder rätt | Påhittade | Rubrik som ingrediens | Steg ±1 | Tokens in/ut per recept | Mediantid |",
    "|---|---|---|---|---|---|---|---|---|---|---|---|",
  ];
  const sum = (p: VertexPage[], f: (x: VertexPage) => number): number => p.reduce((s, x) => s + f(x), 0);
  for (const r of results) {
    const p = r.pages;
    const checked = sum(p, (x) => x.amountsChecked);
    const seconds = p.map((x) => x.seconds).sort((a, b) => a - b);
    lines.push(
      `| ${r.model} | ${p.length} | ${p.filter((x) => x.error).length} | ${p.filter((x) => x.titleClose).length} | ` +
        `${sum(p, (x) => x.ingredientsFound)}/${sum(p, (x) => x.ingredientsGold)} | ` +
        `${sum(p, (x) => x.allergenFound)}/${sum(p, (x) => x.allergenGold)} | ` +
        `${checked - sum(p, (x) => x.amountsWrong.length)}/${checked} | ${sum(p, (x) => x.invented.length)} | ` +
        `${sum(p, (x) => x.headingsAsIngredients)} | ${p.filter((x) => x.stepsNear).length} | ` +
        `${Math.round(r.inputTokens / p.length)}/${Math.round(r.outputTokens / p.length)} | ${seconds[Math.floor(seconds.length / 2)].toFixed(1)} s |`
    );
  }
  lines.push("");
  for (const r of results) {
    for (const p of r.pages) {
      const problems = [
        ...(p.error ? [p.error] : []),
        ...(p.missedKeys.length ? [`saknar ${p.missedKeys.join(", ")}`] : []),
        ...(p.amountsWrong.length ? [`mängd ${p.amountsWrong.join("; ")}`] : []),
        ...(p.invented.length ? [`påhittat ${p.invented.join(", ")}`] : []),
        ...(p.stepsNear ? [] : [`${p.gotSteps ?? 0} steg`]),
      ];
      if (problems.length) lines.push(`- ${r.model} / ${p.id}: ${problems.join(" · ")}`);
    }
  }
  return lines;
}

async function main(): Promise<void> {
  const [inputsPath, outPath] = process.argv.slice(2);
    const repoRoot = process.env.REPO_ROOT ?? path.resolve(__dirname, "../..");
  const models = (process.env.MODELS ?? "").split(",").map((m) => m.trim()).filter(Boolean);
  if (!project && models.some((m) => publisherOf(m) !== "claude-api")) {
    throw new Error("GOOGLE_CLOUD_PROJECT is not set");
  }
  const rounds = Number(process.env.ROUNDS ?? "1");
  const log = (line: string): void => {
    console.log(line);
    if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, line + "\n");
  };

  const served = await probe(models, log);
  if (process.env.PROBE_ONLY === "true") return;

  const cases = loadCases(inputsPath, repoRoot);
  const answers: Record<string, unknown>[] = [];
  // Models run side by side; each model gets its recipes one at a time, since
  // the newer Gemini models refuse bursts.
  const results = await Promise.all(
    [...served].map(async ([model, location]) => {
      const result: VertexResult = { model, location, inputTokens: 0, outputTokens: 0, pages: [] };
      for (let round = 0; round < rounds; round++) {
        for (const c of cases) {
          const { page, answer } = await runCase(model, location, c, answers);
          result.pages.push(page);
          result.inputTokens += answer?.inputTokens ?? 0;
          result.outputTokens += answer?.outputTokens ?? 0;
        }
      }
      return result;
    })
  );
  fs.writeFileSync(outPath, JSON.stringify({ results, answers }, null, 2));
  summary(results).forEach(log);
}

main().catch((e) => {
  console.error(statusOf(e));
  process.exitCode = 1;
});
