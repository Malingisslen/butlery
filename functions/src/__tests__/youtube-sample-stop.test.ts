/**
 * BUT-2609: `runStructureRecipe` stores no AI sample for text from YouTube.
 *
 * The AI call runs through the real library with fetch replaced, so the
 * sample writer is reached on the same path as in production.
 *
 * Run: npx ts-node src/__tests__/youtube-sample-stop.test.ts
 */

import { assertEqual, runTests, UnitCase } from "./_unit-runner";
import { captureRequests, stubGeminiAuth } from "./_gemini-test-seams";
import { getGeminiClient } from "../llm/gemini-client";
import { isYoutubeSource } from "../llm/llm-sample-capture";
import { runStructureRecipe, type StructureRecipeRequest } from "../llm/structure-recipe";

process.env.GOOGLE_CLOUD_PROJECT = "youtube-sample-stop-test";

const RECIPE = JSON.stringify({
  title: "Pannkakor",
  ingredients: [{ amount: 3, unit: "dl", name: "mjölk" }],
  instructions: ["Vispa ihop allt."],
});

async function samplesFor(
  sourceUrl: string | undefined,
  mode: StructureRecipeRequest["mode"],
  aiText = RECIPE,
): Promise<number> {
  stubGeminiAuth(getGeminiClient());
  let samples = 0;
  const sent = await captureRequests(
    () =>
      runStructureRecipe(
        { text: "Pannkakor: 3 dl mjölk. Vispa ihop allt.", mode, sourceUrl },
        "test-hash",
        {
          loadKillSwitch: async () => ({}),
          captureSample: async () => {
            samples++;
          },
        },
      ),
    () =>
      new Response(
        JSON.stringify({ candidates: [{ content: { role: "model", parts: [{ text: aiText }] } }] }),
        { status: 200, headers: { "content-type": "application/json" } },
      ),
  );
  assertEqual(sent.length, 1, "the AI was asked");
  return samples;
}

/** Runs [work] and returns everything it logged as one string. */
async function loggedBy(work: () => Promise<unknown>): Promise<string> {
  const lines: string[] = [];
  const streams = [process.stdout, process.stderr];
  const real = streams.map((s) => s.write);
  for (const s of streams) {
    s.write = ((chunk: unknown) => {
      lines.push(String(chunk));
      return true;
    }) as typeof s.write;
  }
  try {
    await work();
  } finally {
    streams.forEach((s, i) => (s.write = real[i]));
  }
  return lines.join("");
}

const cases: UnitCase[] = [
  {
    name: "no sample in any mode when the source is YouTube, readable answer or not",
    fn: async () => {
      const url = "https://www.youtube.com/watch?v=dQw4w9WgXcQ";
      for (const mode of ["extract", "enhance", "spoken", "post", "ingredientLines"] as const) {
        assertEqual(await samplesFor(url, mode), 0, mode);
      }
      assertEqual(await samplesFor(url, "extract", "not json"), 0, "unreadable answer");
    },
  },
  {
    name: "every other source is still sampled once",
    fn: async () => {
      assertEqual(await samplesFor("https://www.ica.se/recept/pannkakor/", "extract"), 1, "web page");
      assertEqual(await samplesFor(undefined, "extract"), 1, "pasted text");
      assertEqual(await samplesFor("https://www.tiktok.com/@t/video/1", "post"), 1, "a post");
    },
  },
  {
    name: "the address as the app sends it, stripped of its query, still stops the sample",
    fn: async () => {
      // Pinned from the app's side in youtube_source_reaches_server_test.dart.
      const sent = "https://www.youtube.com/watch?#";
      for (const mode of ["extract", "enhance", "spoken", "post", "ingredientLines"] as const) {
        assertEqual(await samplesFor(sent, mode), 0, mode);
      }
    },
  },
  {
    name: "structureRecipe logs an unreadable ingredient-line answer by its length only",
    fn: async () => {
      const answer = "Mormors hemliga sås: grädde och cashew";
      const all = await loggedBy(() => samplesFor(undefined, "ingredientLines", answer));
      const log = all
        .split("\n")
        .filter((l) => l.includes("[structureRecipe]"))
        .join("\n");
      assertEqual(log.includes("Failed to parse ingredient lines"), true, "the failure is logged");
      assertEqual(log.includes(`"contentLength":${answer.length}`), true, "with its length");
      assertEqual(/Mormors|cashew/.test(log), false, "never the answer");
    },
  },
  {
    name: "every form of a YouTube address is recognised, and only those",
    fn: async () => {
      for (const url of [
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "https://m.youtube.com/watch?v=dQw4w9WgXcQ",
        "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
        "http://youtube.com/shorts/dQw4w9WgXcQ",
        "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ",
        "https://youtu.be/dQw4w9WgXcQ?si=x",
        "HTTPS://YOUTU.BE/dQw4w9WgXcQ",
        "youtu.be/dQw4w9WgXcQ",
        " www.youtube.com/live/dQw4w9WgXcQ ",
        "https://www.youtube.com./watch?v=dQw4w9WgXcQ",
      ]) {
        assertEqual(isYoutubeSource(url), true, url);
      }
      for (const url of [
        undefined, 1, "", "not a url",
        "https://notyoutube.com/x",
        "https://youtube.com.example.se/x",
        "https://example.se/?u=https://youtu.be/dQw4w9WgXcQ",
      ]) {
        assertEqual(isYoutubeSource(url), false, String(url));
      }
    },
  },
];

void runTests("BUT-2609: no AI samples from YouTube text", cases);
