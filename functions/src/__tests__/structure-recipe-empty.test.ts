/**
 * BUT-679: regression gate for the "Gemini said this isn't a recipe" path.
 *
 * Run with: npx ts-node src/__tests__/structure-recipe-empty.test.ts
 */

import { captureRequests, stubGeminiAuth } from "./_gemini-test-seams";
import {
  getGeminiClient,
  POST_TEXT_SYSTEM_PROMPT_RULES,
  RECIPE_EXTRACTION_SYSTEM_PROMPT,
} from "../llm/gemini-client";
import {
  __test__,
  runStructureRecipe,
  type StructureRecipeRequest,
} from "../llm/structure-recipe";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const { isNotRecipeResponse, extractionSystemPrompt, postSystemPrompt } = __test__;

process.env.GOOGLE_CLOUD_PROJECT = "structure-recipe-empty-test";

/** The answer and the request when the AI finds ingredients and no steps. */
async function readWithoutSteps(
  mode: StructureRecipeRequest["mode"],
  instructions: string[] = [],
  text = "Kladdkaka: 2 ägg, 3 dl socker, 100 g smör"
) {
  stubGeminiAuth(getGeminiClient());
  let answer: Awaited<ReturnType<typeof runStructureRecipe>> | undefined;
  const sent = await captureRequests(
    async () => {
      answer = await runStructureRecipe(
        { text, mode },
        "test-hash",
        { loadKillSwitch: async () => ({}), captureSample: async () => {} }
      );
    },
    () =>
      new Response(
        JSON.stringify({
          candidates: [
            {
              content: {
                role: "model",
                parts: [
                  {
                    text: JSON.stringify({
                      title: "Kladdkaka",
                      ingredients: [{ amount: 2, unit: "st", name: "ägg" }],
                      instructions,
                    }),
                  },
                ],
              },
            },
          ],
        }),
        { status: 200, headers: { "content-type": "application/json" } }
      )
  );
  return { answer, request: JSON.stringify(sent) };
}

const cases: UnitCase[] = [
  {
    name: "empty ingredients → not a recipe",
    fn: () => {
      const content = JSON.stringify({
        title: "Inget recept hittades",
        ingredients: [],
        instructions: ["throwaway"],
      });
      assertEqual(isNotRecipeResponse(content), true, "ingredients empty");
    },
  },
  {
    name: "empty instructions → not a recipe",
    fn: () => {
      const content = JSON.stringify({
        title: "Whatever",
        ingredients: [{ amount: 1, unit: "dl", name: "mjölk" }],
        instructions: [],
      });
      assertEqual(isNotRecipeResponse(content), true, "instructions empty");
    },
  },
  {
    name: "valid recipe → false",
    fn: () => {
      const content = JSON.stringify({
        title: "Pannkakor",
        ingredients: [{ amount: 3, unit: "dl", name: "mjölk" }],
        instructions: ["Vispa ihop allt."],
      });
      assertEqual(isNotRecipeResponse(content), false, "valid recipe");
    },
  },
  {
    name: "malformed JSON → false (falls through to parser)",
    fn: () => {
      assertEqual(
        isNotRecipeResponse("not valid json"),
        false,
        "malformed JSON"
      );
    },
  },
  {
    name: "empty object → false",
    fn: () => {
      assertEqual(isNotRecipeResponse("{}"), false, "fields missing");
    },
  },
  {
    name: "code-fenced JSON → handled via stripCodeFences",
    fn: () => {
      const content =
        "```json\n" +
        JSON.stringify({
          title: "Inget recept",
          ingredients: [],
          instructions: [],
        }) +
        "\n```";
      assertEqual(isNotRecipeResponse(content), true, "code-fenced");
    },
  },
  {
    name: "BUT-2609: a post's ingredients without steps are a recipe",
    fn: () => {
      const content = JSON.stringify({
        title: "Kladdkaka",
        ingredients: [{ amount: 2, unit: "st", name: "ägg" }],
        instructions: [],
      });
      assertEqual(isNotRecipeResponse(content, { stepsOptional: true }), false, "post");
      assertEqual(isNotRecipeResponse(content, {}), true, "every other mode");
    },
  },
  {
    name: "BUT-2609: a post without ingredients is still not a recipe",
    fn: () => {
      for (const instructions of [[], ["Titta på filmen."]]) {
        const content = JSON.stringify({
          title: "Inget recept hittades",
          ingredients: [],
          instructions,
        });
        assertEqual(isNotRecipeResponse(content, { stepsOptional: true }), true, "no food");
      }
    },
  },
  {
    name: "BUT-2609: the post rules come last, also after an override, and only in post mode",
    fn: () => {
      assertEqual(
        postSystemPrompt("OVERRIDE"),
        `OVERRIDE\n\n${POST_TEXT_SYSTEM_PROMPT_RULES}`,
        "after the override"
      );
      assertEqual(
        extractionSystemPrompt(RECIPE_EXTRACTION_SYSTEM_PROMPT, undefined),
        RECIPE_EXTRACTION_SYSTEM_PROMPT,
        "extract unchanged"
      );
      assertEqual(
        RECIPE_EXTRACTION_SYSTEM_PROMPT.includes("ett komplett recept"),
        true,
        "web pages still need steps"
      );
    },
  },
  {
    name: "BUT-2609: only post mode answers with a recipe without steps",
    fn: async () => {
      const rules = POST_TEXT_SYSTEM_PROMPT_RULES.split("\n")[0];
      const post = await readWithoutSteps("post");
      assertEqual(post.answer?.success, true, "post succeeds");
      assertEqual(post.answer?.recipe?.ingredients.length, 1, "with its ingredients");
      assertEqual(post.answer?.recipe?.instructions.length, 0, "and no steps");
      assertEqual(post.request.includes(rules), true, "the post rules were sent");
      for (const mode of [undefined, "extract", "spoken", "enhance"] as const) {
        const other = await readWithoutSteps(mode);
        assertEqual(other.answer?.success, false, `${mode} refuses`);
        assertEqual(other.request.includes(rules), false, `${mode} has no post rules`);
      }
    },
  },
  {
    name: "BUT-2609: steps the text lacks are dropped in post mode only",
    fn: async () => {
      const invented = ["Smält smöret och vispa ner äggen."];
      const post = await readWithoutSteps("post", invented);
      assertEqual(post.answer?.success, true, "post succeeds");
      assertEqual(post.answer?.recipe?.instructions.length, 0, "post drops them");
      const page = await readWithoutSteps("extract", invented);
      assertEqual(page.answer?.recipe?.instructions.length, 1, "extract keeps them");
    },
  },
  {
    name: "BUT-2609: a recipe made up for a post without one is refused, in post mode only",
    fn: async () => {
      const text = "Bästa kladdkakan till helgen 😍 Länk i min profil";
      const post = await readWithoutSteps("post", [], text);
      assertEqual(post.answer?.success, false, "post refuses");
      assertEqual(post.answer?.recipe, undefined, "and hands over nothing");
      const page = await readWithoutSteps("extract", ["Vispa äggen."], text);
      assertEqual(page.answer?.success, true, "extract is unchanged");
    },
  },
];

runTests("BUT-679: isNotRecipeResponse tests", cases);
