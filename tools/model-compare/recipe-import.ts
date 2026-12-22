/**
 * The recipes, prompt and gold scoring shared by the model comparison
 * (vertex-import.ts). Nothing here is imported by the app or the Cloud
 * Functions.
 */

import * as fs from "fs";
import * as path from "path";
import { scrubPii } from "../../functions/src/llm/pii-scrubber";

// A site page whose stripped text is shorter than this carries its recipe only
// in hidden structured data, which the app reads without AI.
const MIN_SITE_TEXT_CHARS = 300;

const nullable = (type: string) => ({ anyOf: [{ type }, { type: "null" }] });

export const RECIPE_JSON_SCHEMA = {
  type: "object",
  properties: {
    title: { type: "string" },
    description: nullable("string"),
    portions: nullable("number"),
    prepTimeMinutes: nullable("number"),
    cookTimeMinutes: nullable("number"),
    ingredients: {
      type: "array",
      items: {
        type: "object",
        properties: {
          amount: nullable("number"),
          unit: nullable("string"),
          name: { type: "string" },
          preparation: nullable("string"),
          section: nullable("string"),
        },
        required: ["amount", "unit", "name", "preparation", "section"],
        additionalProperties: false,
      },
    },
    instructions: { type: "array", items: { type: "string" } },
    tags: { type: "array", items: { type: "string" } },
    difficulty: nullable("string"),
    source: nullable("string"),
  },
  required: [
    "title", "description", "portions", "prepTimeMinutes", "cookTimeMinutes",
    "ingredients", "instructions", "tags", "difficulty", "source",
  ],
  additionalProperties: false,
};

export interface Gold {
  title: string;
  steps: number;
  ingredients: { key: string; allergen?: string | null }[];
  headings: string[];
}

export interface Case {
  id: string;
  kind: "site" | "text";
  url?: string;
  text: string;
  gold: Gold;
}

export interface PageScore {
  id: string;
  kind: "site" | "text";
  titleClose: boolean;
  ingredientsFound: number;
  ingredientsGold: number;
  allergenFound: number;
  allergenGold: number;
  headingsAsIngredients: number;
  stepsMatch: boolean;
  stepsNear: boolean;
  error?: string;
  gotTitle?: string;
  gotSteps?: number;
  missedKeys: string[];
}

const norm = (s: string): string => s.trim().toLowerCase();

export function loadCases(inputsPath: string, repoRoot: string): Case[] {
  const importGate = path.join(repoRoot, "test/import_gate");
  const siteGold = JSON.parse(
    fs.readFileSync(path.join(importGate, "sites/gold.json"), "utf8")
  ) as Record<string, Gold>;
  const siteInputs = JSON.parse(fs.readFileSync(inputsPath, "utf8")) as {
    id: string;
    url: string;
    text: string;
  }[];

  const cases: Case[] = [];
  for (const input of siteInputs) {
    if (input.text.length < MIN_SITE_TEXT_CHARS) {
      console.log(`skipping ${input.id}: no recipe in the visible text`);
      continue;
    }
    cases.push({ id: input.id, kind: "site", url: input.url, text: input.text, gold: siteGold[input.id] });
  }

  const textDir = path.join(importGate, "text");
  for (const file of fs.readdirSync(textDir).filter((f) => f.endsWith(".txt")).sort()) {
    const id = file.replace(/\.txt$/, "");
    cases.push({
      id,
      kind: "text",
      text: fs.readFileSync(path.join(textDir, file), "utf8"),
      gold: JSON.parse(fs.readFileSync(path.join(textDir, `${id}.gold.json`), "utf8")) as Gold,
    });
  }
  return cases;
}

/** The user prompt `structureRecipe` sends for pasted text or a web page. */
export function buildUserPrompt(c: Case): string {
  return (
    `Extrahera receptet från följande text:\n\n${scrubPii(c.text)}` +
    (c.url ? `\n\nKälla: ${c.url}` : "")
  );
}

export function score(c: Case, recipe: { title: string; ingredients: { name: string }[]; instructions: string[] } | undefined, error?: string): PageScore {
  const names = (recipe?.ingredients ?? []).map((i) => norm(i.name));
  const has = (key: string) => names.some((n) => n.includes(norm(key)));
  const allergens = c.gold.ingredients.filter((i) => i.allergen);
  const title = recipe ? norm(recipe.title) : "";
  const goldTitle = norm(c.gold.title);
  const steps = recipe?.instructions.length ?? 0;
  return {
    id: c.id,
    kind: c.kind,
    titleClose: title !== "" && (title.includes(goldTitle) || goldTitle.includes(title)),
    ingredientsFound: c.gold.ingredients.filter((i) => has(i.key)).length,
    ingredientsGold: c.gold.ingredients.length,
    allergenFound: allergens.filter((i) => has(i.key)).length,
    allergenGold: allergens.length,
    headingsAsIngredients: names.filter((n) =>
      c.gold.headings.some((h) => norm(h) === n || `${norm(h)}:` === n)
    ).length,
    stepsMatch: steps === c.gold.steps,
    stepsNear: Math.abs(steps - c.gold.steps) <= 1,
    ...(error !== undefined ? { error } : {}),
    gotTitle: recipe?.title,
    gotSteps: recipe ? steps : undefined,
    missedKeys: c.gold.ingredients.filter((i) => !has(i.key)).map((i) => i.key),
  };
}
