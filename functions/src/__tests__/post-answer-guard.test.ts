/**
 * BUT-2609: an answer for a text under a post holds only what the text says.
 *
 * Run with: npx ts-node src/__tests__/post-answer-guard.test.ts
 */

import type { ExtractedRecipe } from "../llm/gemini-client";
import { keepWhatTextSays } from "../llm/post-answer-guard";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

function answer(
  foods: string[],
  instructions: string[],
  rest: Partial<ExtractedRecipe> = {}
): ExtractedRecipe {
  return {
    title: "Rätt",
    description: null,
    portions: null,
    prepTimeMinutes: null,
    cookTimeMinutes: null,
    ingredients: foods.map((f) => {
      const [name, preparation = null] = f.split(", ");
      return { amount: null, unit: null, name, preparation, section: null };
    }),
    instructions,
    tags: [],
    difficulty: null,
    source: null,
    ...rest,
  };
}

const steps = (text: string, recipe: ExtractedRecipe) =>
  JSON.stringify(keepWhatTextSays(recipe, text).instructions);

const numbers = (text: string, rest: Partial<ExtractedRecipe>) => {
  const r = keepWhatTextSays(answer(["ägg"], [], rest), text);
  return JSON.stringify([r.portions, r.prepTimeMinutes, r.cookTimeMinutes]);
};

const TUNA_LIST =
  "Krämig tonfiskröra 😍 2 burkar tonfisk 1 dl majonnäs 1 msk curry 1 rödlök, hackad salt #middag #recept";
const SAUSAGE =
  "Korvgryta. 400 g korv, 1 gul lök, 2 dl grädde. Skär korven i strimlor och stek den i smör. Häll i grädden och låt puttra i 5 minuter.";

const cases: UnitCase[] = [
  {
    name: "steps for a text with only ingredients are dropped",
    fn: () =>
      assertEqual(
        steps(
          TUNA_LIST,
          answer(["tonfisk", "majonnäs", "curry", "rödlök, hackad", "salt"], [
            "Häll av tonfisken och lägg den i en skål.",
            "Hacka rödlöken fint.",
            "Blanda tonfisk, majonnäs, curry och rödlök.",
            "Smaka av med salt och servera.",
          ])
        ),
        "[]",
        "no invented step"
      ),
  },
  {
    name: "steps the text says are kept, also slightly reworded",
    fn: () => {
      const said = [
        "Skär korven i strimlor och stek i smör.",
        "Häll i grädden och låt puttra i 5 minuter.",
      ];
      assertEqual(
        steps(SAUSAGE, answer(["korv", "gul lök", "grädde"], said)),
        JSON.stringify(said),
        "both kept"
      );
    },
  },
  {
    name: "one invented step among real ones goes alone",
    fn: () =>
      assertEqual(
        steps(
          SAUSAGE,
          answer(["korv", "gul lök", "grädde"], [
            "Skär korven i strimlor och stek i smör.",
            "Garnera med persilja och servera tillsammans med ris.",
          ])
        ),
        JSON.stringify(["Skär korven i strimlor och stek i smör."]),
        "only the real one"
      ),
  },
  {
    name: "translated steps are kept when the text holds steps",
    fn: () => {
      const translated = ["Stek kycklingen i olja.", "Tillsätt grädden och låt sjuda."];
      assertEqual(
        steps(
          "2 chicken breasts, 1 cup cream, 2 tbsp oil. Fry the chicken in the oil, add the cream and simmer.",
          answer(["kyckling", "grädde", "olja"], translated)
        ),
        JSON.stringify(translated),
        "kept"
      );
    },
  },
  {
    name: "translated steps are dropped when the text only lists ingredients",
    fn: () =>
      assertEqual(
        steps(
          "The best pasta for a busy day! 1 cup cream, 2 tbsp oil and 200 g pasta",
          answer(["grädde", "olja", "pasta"], ["Koka pastan och blanda med grädden."])
        ),
        "[]",
        "dropped"
      ),
  },
  {
    name: "a text in a third language keeps its steps",
    fn: () => {
      const translated = ["Koka riset i buljongen."];
      assertEqual(
        steps(
          "200 g arroz, 1 l caldo. Cocinar el arroz en el caldo durante veinte minutos, dejar reposar y servir caliente con limón",
          answer(["ris", "buljong"], translated)
        ),
        JSON.stringify(translated),
        "kept"
      );
    },
  },
  {
    name: "a German or Danish text keeps its translated steps",
    fn: () => {
      const translated = ["Koka potatisen mjuk och häll av vattnet."];
      for (const text of [
        "500 g Kartoffeln, 1 Zwiebel. Die Kartoffeln schälen und in Salzwasser kochen, dann mit der Zwiebel in Öl braten und servieren.",
        "500 g kartofler, 1 løg. Kog kartoflerne møre og hæld vandet fra, steg dem så på panden med løg og smør til de er gyldne.",
      ]) {
        assertEqual(steps(text, answer(["potatis", "lök"], translated)), JSON.stringify(translated), text);
      }
    },
  },
  {
    name: "a step whose verb is also the row's preparation is kept",
    fn: () =>
      assertEqual(
        steps("100 g riven ost och pasta. Riv osten. Blanda med pastan.", answer(["ost, riven", "pasta"], ["Riv osten."])),
        JSON.stringify(["Riv osten."]),
        "kept"
      ),
  },
  {
    name: "a long run of the same sign does not stall the check",
    fn: () => {
      const runs = ["1", "⏱", "⏱ ", "1 ", "1a ", "tid ", "klar ", "port ", "a", "1 h 1"].map((s) =>
        s.repeat(49000 / s.length)
      );
      const blanks = ["port", "tid", "1", "klar"].map((s) => s + " ".repeat(49000));
      for (const text of [...runs, ...blanks]) {
        const start = Date.now();
        numbers(text, { portions: 4 });
        assertEqual(Date.now() - start < 1000, true, `under a second: ${text.slice(0, 6)}`);
      }
    },
  },
  {
    name: "a time in hours and minutes is read whole",
    fn: () => {
      for (const time of ["Tid: 1 h 30 min", "Tid: 1 timme och 30 minuter", "Total time: 1 hr 30 min"]) {
        assertEqual(numbers(time, { cookTimeMinutes: 90 }), "[null,null,90]", time);
        assertEqual(numbers(time, { cookTimeMinutes: 60 }), "[null,null,null]", `${time}, not an hour`);
      }
    },
  },
  {
    name: "a step the model worded in full is kept",
    fn: () => {
      const step = "Tillsätt tomaterna och låt sjuda i 20 minuter.";
      const text = "Fräs löken och vitlöken. Ha i tomaterna, sjud 20 min.";
      assertEqual(
        keepWhatTextSays(answer(["tomater", "lök", "vitlök"], [step]), text).instructions.length,
        1,
        "kept"
      );
    },
  },
  {
    name: "times added up from the steps are dropped",
    fn: () =>
      assertEqual(
        numbers("Låt stå i 30 minuter. Låt puttra i 5 minuter.", {
          prepTimeMinutes: 30,
          cookTimeMinutes: 5,
        }),
        "[null,null,null]",
        "no time"
      ),
  },
  {
    name: "times and portions the text states are kept",
    fn: () => {
      assertEqual(
        numbers("🍽️ 4-8 portioner ⏱️ 1,5 h", { portions: 6, cookTimeMinutes: 90 }),
        "[6,null,90]",
        "range and hours"
      );
      assertEqual(
        numbers("Klar på 20 minuter! Räcker till fyra", { portions: 4, cookTimeMinutes: 20 }),
        "[4,null,20]",
        "words"
      );
      assertEqual(
        numbers("Serves 2. Prep time: 10 min, cook time 25 min", {
          portions: 2,
          prepTimeMinutes: 10,
          cookTimeMinutes: 25,
        }),
        "[2,10,25]",
        "English"
      );
    },
  },
  {
    name: "guessed portions are dropped",
    fn: () => assertEqual(numbers("6 ägg och 4 dl mjölk", { portions: 4 }), "[null,null,null]", "no portions"),
  },
  {
    name: "the description goes, the ingredients stay",
    fn: () => {
      const r = keepWhatTextSays(answer(["ägg", "mjölk"], [], { description: "Fantastisk!" }), "ägg mjölk");
      assertEqual(r.description, null, "description");
      assertEqual(r.ingredients.length, 2, "ingredients");
    },
  },
];

runTests("post-answer-guard", cases);
