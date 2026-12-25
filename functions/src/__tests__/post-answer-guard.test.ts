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
    yieldText: null,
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

/** The guard's answer for a text that does hold the recipe. */
function kept(recipe: ExtractedRecipe, text: string): ExtractedRecipe {
  const result = keepWhatTextSays(recipe, text);
  if (!result) throw new Error(`refused: ${text}`);
  return result;
}

const steps = (text: string, recipe: ExtractedRecipe) =>
  JSON.stringify(kept(recipe, text).instructions);

const numbers = (text: string, rest: Partial<ExtractedRecipe>) => {
  const r = kept(answer(["ägg"], [], rest), `Ägg\n${text}`);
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
        kept(answer(["tomater", "lök", "vitlök"], [step]), text).instructions.length,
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
    name: "the model's own yield is dropped: the app reads the post",
    fn: () =>
      assertEqual(
        kept(answer(["ägg"], [], { yieldText: "20 bullar" }), "Ägg\nger 20 bullar").yieldText,
        null,
        "yield",
      ),
  },
  {
    name: "guessed portions are dropped",
    fn: () => assertEqual(numbers("6 ägg och 4 dl mjölk", { portions: 4 }), "[null,null,null]", "no portions"),
  },
  {
    name: "the description goes, the ingredients stay",
    fn: () => {
      const r = kept(answer(["ägg", "mjölk"], [], { description: "Fantastisk!" }), "ägg mjölk");
      assertEqual(r.description, null, "description");
      assertEqual(r.ingredients.length, 2, "ingredients");
    },
  },
  {
    name: "a whole list made up from the dish's name is refused",
    fn: () => {
      const soup = answer(["körsbärstomater", "gul lök", "vitlök", "olivolja", "grönsaksbuljong", "grädde", "salt"], []);
      for (const text of [
        "Rostad tomatsoppa, det bästa på hösten 😍 #tomatsoppa #recept",
        "Rostad tomatsoppa, det bästa på hösten 😍 #lök #vitlök #grädde #olivolja #salt",
        "Roasted tomato soup, the best thing in the fall #soup",
      ]) {
        assertEqual(keepWhatTextSays(soup, text), null, text);
      }
    },
  },
  {
    name: "a list keeps every ingredient, also one the text spells another way",
    fn: () => {
      const foods = ["vitlök", "tomatpuré", "crème fraîche", "sojasås", "räkor"];
      const text = "2 vitlöksklyftor 2 msk tomarpuré 1 dl creme freiche 2 msk #sojasås 200 g räkor";
      assertEqual(kept(answer(foods, []), text).ingredients.length, foods.length, "all kept");
    },
  },
  {
    name: "foods named only in the steps are from the text",
    fn: () => {
      const text = "Koka pastan, fräs vitlöken i smör och rör ner parmesanen.";
      assertEqual(kept(answer(["pasta", "vitlök", "smör", "parmesan"], []), text).ingredients.length, 4, "kept");
    },
  },
  {
    name: "a foreign list answered in Swedish is kept, with and without amounts",
    fn: () => {
      const foods = ["mjöl", "smör", "ägg", "socker"];
      for (const text of [
        "2 cups flour 1/2 cup butter 3 eggs 1 cup sugar",
        "What you need for this: flour, butter, eggs, sugar and a bit of love",
        "200 g Mehl\n100 g Butter\n3 Eier\n50 g Zucker",
      ]) {
        assertEqual(kept(answer(foods, []), text).ingredients.length, 4, text);
      }
    },
  },
  {
    name: "a Swedish or Finnish list answered in English is kept",
    fn: () => {
      const foods = ["flour", "sugar", "eggs", "butter", "cocoa powder", "salt"];
      for (const text of [
        "Kladdkaka\n1,5 dl vetemjöl\n3 dl socker\n2 ägg\n100 g smör\n4 msk kakao\n1 krm salt",
        "Suklaakakku\n2 dl vehnäjauhoja\n3 dl sokeria\n2 kananmunaa\n100 g voita\n4 rkl kaakaota ja 1 tl suolaa",
      ]) {
        assertEqual(kept(answer(foods, []), text).ingredients.length, 6, text);
      }
    },
  },
  {
    name: "a foreign list that looks Swedish by a letter or a word is kept",
    fn: () => {
      const lists: Array<[string, string[]]> = [
        ["Käsenudeln\n200 g Käse\n100 g Nudeln\n3 Eier\n2 EL Öl", ["ost", "pasta", "ägg", "olja"]],
        [
          "Pannukakku\n3 dl vehnäjauhoja\n1 dl sokeria\n2 kananmunaa\n50 g voita\n8 dl maitoa",
          ["vetemjöl", "socker", "ägg", "smör", "mjölk"],
        ],
        ["Middag på 20 min\n400 g kylling\n1 løk\n3 dl fløte\n2 dl ris", ["kyckling", "lök", "grädde", "ris"]],
        [
          "I love these cookies so much I make them weekly!\n200 g flour\n2 eggs\n100 g butter\n90 g sugar",
          ["mjöl", "ägg", "smör", "socker"],
        ],
      ];
      for (const [text, foods] of lists) {
        assertEqual(kept(answer(foods, []), text).ingredients.length, foods.length, text);
      }
    },
  },
  {
    name: "times and portions are no list for a made-up recipe",
    fn: () => {
      const text = "Godaste soppan på 30 min till 4 personer! Ugnen på 200° i 25 min #middag";
      assertEqual(keepWhatTextSays(answer(["tomat", "lök", "grädde"], []), text), null, "refused");
    },
  },
  {
    name: "loose dots and bold letters are read as the letters they stand for",
    fn: () => {
      const foods = ["grädde", "lök", "räkor"];
      const text = "2 dl grädde, 1 lök, 200 g räkor";
      assertEqual(kept(answer(foods, []), text.normalize("NFD")).ingredients.length, 3, "NFD");
      const bold = "2 dl 𝐦𝐣𝐨𝐥𝐤, 𝟏 𝐨𝐬𝐭";
      assertEqual(kept(answer(["mjolk", "ost"], []), bold).ingredients.length, 2, "bold");
    },
  },
  {
    name: "a long hostile text is judged quickly",
    fn: () => {
      const soup = answer(["lök", "grädde"], []);
      const started = Date.now();
      for (const part of ["#", "1 a#", "a ", " -", "\t \t", "½ ", "#a "]) {
        keepWhatTextSays(soup, part.repeat(Math.floor(50000 / part.length)));
      }
      assertEqual(Date.now() - started < 5000, true, `${Date.now() - started} ms`);
    },
  },
  {
    name: "a step of small words and foods is kept when the text says it",
    fn: () => {
      const text =
        "Gräddsås\n25 g smör\n3 msk vetemjöl\n4 dl grädde\nsalt och peppar efter smak\n" +
        "Smält smöret. Ha ner vetemjöl. Ner med grädde, salt och peppar.";
      const said = ["Smält smöret.", "Ha ner vetemjöl.", "Ner med grädde, salt och peppar."];
      const foods = ["smör", "vetemjöl", "grädde", "salt", "peppar"];
      assertEqual(steps(text, answer(foods, said)), JSON.stringify(said), "all three");
      // The first is only a row of the list; the others no sentence says.
      const invented = ["Salt och peppar.", "Ha i vetemjöl och grädde.", "Ner med smör."];
      assertEqual(steps(text, answer(foods, invented)), "[]", "no invented step");
      const split = "Sås\n2 dl grädde\n1 msk smör och salt\nHa i 2 dl grädde. Ner med\nsmör och salt.";
      const whole = ["Ha i 2 dl grädde.", "Ner med smör och salt."];
      assertEqual(steps(split, answer(["grädde", "smör", "salt"], whole)), JSON.stringify(whole), "amounts and breaks");
      const row = ["1 msk smör och salt"];
      assertEqual(steps(split, answer(["grädde", "smör", "salt"], row)), "[]", "a row is no step");
      const grown = ["Ner med grädde, salt och peppar, oregano, timjan och rosmarin."];
      assertEqual(steps(text, answer([...foods, "oregano", "timjan", "rosmarin"], grown)), "[]", "nothing added");
    },
  },
];

runTests("post-answer-guard", cases);
