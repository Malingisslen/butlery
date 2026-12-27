/**
 * The page behind an open recipe link (BUT-681): what reaches a stranger and
 * what never does. Who may see it at all is `recipe-page.integration.test.ts`.
 *
 * Run: npx ts-node src/__tests__/recipe-page.test.ts
 */

import { readFileSync } from "fs";
import { join } from "path";
import sharp from "sharp";
import { recipeLinkHtml } from "../recipes/recipe-link-html";
import { PHOTO_HEIGHT, PHOTO_WIDTH, shrinkPhoto } from "../recipes/recipe-link-photo";
import { recipePage } from "../recipes/recipe-page";
import {
  buildLinkAnswer, buildLinkView, ingredientRow, LinkedRecipeAnswer, linkPhoto, sourceOf,
} from "../recipes/recipe-link-view";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const UID = "owner1";
const CODE = "Ab3dEf6hIj9kLm2nOp5qRs";
const BUCKET = "butlery-test.appspot.com";
const ROOT = join(__dirname, "../../..");

function photoUrl(path: string, bucket = BUCKET): string {
  return `https://firebasestorage.googleapis.com/v0/b/${bucket}/o/${encodeURIComponent(path)}?alt=media&token=SECRETtoken`;
}
const OWN = photoUrl(`users/${UID}/recipes/kott.jpg`);

function html(core: Record<string, unknown>, top: Record<string, unknown> = {}): string {
  const recipe = { type: 0, core, ...top };
  const photo = linkPhoto(UID, "r1", recipe, BUCKET);
  return recipeLinkHtml(buildLinkView(UID, "r1", recipe), CODE, photo !== null);
}
function answer(core: Record<string, unknown>, top: Record<string, unknown> = {}): LinkedRecipeAnswer {
  return buildLinkAnswer({ ownerId: UID, recipeId: "r1", recipe: { type: 0, core, ...top } }, CODE, BUCKET);
}
function has(page: string, text: string, msg: string): void {
  if (!page.includes(text)) throw new Error(`${msg}: missing ${text}`);
}
function lacks(page: string, text: string, msg: string): void {
  if (page.includes(text)) throw new Error(`${msg}: found ${text}`);
}

/** Every text field a recipe can hold, each with a value that names it. */
const FULL = {
  core: {
    id: "SECRETid",
    title: "SHOWNtitle",
    description: "SECRETdescription",
    createdBy: "SECRETcreatedBy",
    portions: 4,
    yieldText: "SECRETyield",
    timeMinutes: 80,
    prepTimeMinutes: 7001,
    cookTimeMinutes: 7002,
    ingredients: ["5 dl SHOWNflour", "SHOWNsalt"],
    structuredIngredients: [
      { raw: "5 dl SHOWNflour", name: "SECRETname", amount: 7003, unit: "SECRETunit", note: "SECRETnote", section: "SHOWNdough", ingredientId: "SECRETingredientId" },
      { raw: "SHOWNsalt", name: "SECRETname2", section: "SHOWNdough" },
    ],
    instructions: ["SHOWNstep1", "SHOWNstep2"],
    instructionSections: ["SHOWNbake", "SHOWNbake"],
    embeddedParts: [
      { heading: "SECRETheading", sourceTitle: "SHOWNmissing", status: "missing", scale: 1, sourceRecipeId: "SECRETpartId", sourceIngredients: ["SECRETpartRow"] },
      { heading: "SECRETready", sourceTitle: "SECRETreadyTitle", status: "ready", scale: 1 },
    ],
    mealType: "SECRETmealType",
    cuisine: "SECRETcuisine",
    difficulty: "SECRETdifficulty",
    imageUrls: [OWN],
    thumbnailUrl: photoUrl(`users/${UID}/recipes/thumbnails/SECRETthumb.jpg`),
    sourceUrl: "https://SECRETuser:SECRETpass@www.shown-site.se/recept?id=7&utm_source=SECRETutm&igsh=SECRETigsh#SECRETanchor",
    sourceAuthor: "SECRETauthor",
    sourceArtefact: { type: "SECRETartefact", text: "SECRETsourceText" },
    tagResult: { allergens: { gluten: "SECRETallergen" }, diets: ["SECRETdiet"] },
    tagOverrides: { x: "SECREToverride" },
    userTags: ["SECRETtag"],
    heirloom: { story: "SECRETstory", from: "SECRETfrom", sourceImageUrl: "SECRETheirloom" },
    nutritionInfo: { kcal: "SECRETkcal" },
    cookCount: 7004,
    lastCookedAt: "SECRETcooked",
    notes: "SECRETnotes",
    rating: "SECRETrating",
    variants: [{ name: "SECRETvariant" }],
    futureField: "SECRETfuture",
  },
  ownerName: "SECRETownerName",
  userId: UID,
  personalData: { notes: "SECRETpersonal", rating: 7005 },
  socialData: null,
};

function onlyAllowed(sent: string): void {
  for (const shown of ["title", "flour", "salt", "dough", "step1", "step2", "bake", "missing"]) {
    has(sent, `SHOWN${shown}`, "a shown field");
  }
  has(sent, "https://www.shown-site.se/recept?id=7\"", "the source without tracking");
  lacks(sent, "SECRET", "a private field");
  lacks(sent, "SECRET".toLowerCase(), "a private field in a host name");
  lacks(sent, UID, "the owner's id");
  lacks(sent, "r1", "the recipe's id");
  lacks(sent, "firebasestorage", "the storage address");
  for (const n of [7001, 7002, 7003, 7004, 7005]) lacks(sent, String(n), "a private number");
}

const cases: UnitCase[] = [
  {
    name: "only the allowed fields reach the page",
    fn: () => {
      const page = html(FULL.core, { ...FULL, core: FULL.core });
      onlyAllowed(page);
      has(page, "1 h 20 min · 4 portioner", "time and portions");
    },
  },
  {
    name: "only the allowed fields reach the app",
    fn: () => {
      const sent = answer(FULL.core, { ...FULL, core: FULL.core });
      onlyAllowed(JSON.stringify(sent));
      assertEqual(JSON.stringify(sent), JSON.stringify({
        title: "SHOWNtitle",
        timeMinutes: 80,
        portions: 4,
        yieldText: null,
        source: { site: "shown-site.se", url: "https://www.shown-site.se/recept?id=7" },
        ingredients: [{ heading: "SHOWNdough", rows: ["5 dl SHOWNflour", "SHOWNsalt"] }],
        steps: [{ heading: "SHOWNbake", rows: ["SHOWNstep1", "SHOWNstep2"] }],
        missingParts: ["SHOWNmissing"],
        photoUrl: `https://butlery.se/r/${CODE}/bild`,
      }), "the whole answer");
    },
  },
  {
    name: "a recipe with nothing but a name still answers every field",
    fn: () => {
      assertEqual(JSON.stringify(answer({ title: "  ", yieldText: " Ger 20 bullar ", sourceUrl: "http://gammal.se/x",
        portions: 0, timeMinutes: 0, imageUrls: ["https://www.ica.se/bild.jpg"] })), JSON.stringify({
        title: "Recept", timeMinutes: null, portions: null, yieldText: "Ger 20 bullar",
        source: { site: "gammal.se", url: null }, ingredients: [], steps: [], missingParts: [], photoUrl: null,
      }), "the answer");
    },
  },
  {
    name: "ingredients the copy has no room for are said to be missing",
    fn: () => {
      const rows = (n: number) => Array.from({ length: n }, (_, i) => `${i} dl mjöl`);
      assertEqual(answer({ title: "A", ingredients: rows(200) }).missingParts.length, 0, "200 rows");
      assertEqual(answer({ title: "A", ingredients: rows(201) }).missingParts.length, 1, "201 rows");
      assertEqual(answer({ title: "A", ingredients: ["x".repeat(2001)] }).missingParts.length, 1, "a cut row");
      has(html({ title: "A", ingredients: rows(201) }), "class=\"missing\"", "the page says so too");
    },
  },
  {
    name: "text from a recipe is never markup",
    fn: () => {
      const evil = "\"><script>alert(1)</script><img src=x onerror='a()'>";
      const page = html({
        title: evil, yieldText: evil, ingredients: [evil, `2 dl ${evil}`], instructions: [evil],
        structuredIngredients: [{ raw: evil, section: evil }, { raw: `2 dl ${evil}`, section: evil }],
        instructionSections: [evil], embeddedParts: [{ sourceTitle: evil, status: "missing" }],
        sourceUrl: "https://a.se/\"><script>x</script>",
      });
      lacks(page, "<script", "script");
      lacks(page, "<img", "image");
      lacks(page, "'a()'", "raw quote");
    },
  },
  {
    name: "a source that is not a web address is left out, http is text only",
    fn: () => {
      for (const bad of ["javascript:alert(1)", "data:text/html,x", "Mormors bok", "https://localhost/x", null, 7]) {
        assertEqual(sourceOf(bad), null, String(bad));
      }
      const page = html({ title: "A", sourceUrl: "http://www.gammal.se/recept" });
      has(page, "Från gammal.se", "the site");
      lacks(page, "http://www.gammal.se", "an http link");
      has(html({ title: "A", sourceUrl: "https://ny.se/x" }), "rel=\"nofollow ugc noopener noreferrer\"", "rel");
    },
  },
  {
    name: "only the owner's own photo of the dish is used",
    fn: () => {
      const pick = (core: Record<string, unknown>) =>
        linkPhoto(UID, "r1", { type: 0, core: { title: "A", ...core } }, BUCKET)?.path ?? null;
      assertEqual(pick({ imageUrls: [OWN] }), `users/${UID}/recipes/kott.jpg`, "own");
      assertEqual(pick({ imageUrls: ["https://www.ica.se/bild.jpg", OWN] }), `users/${UID}/recipes/kott.jpg`, "after a site's");
      const never: Record<string, string> = {
        site: "https://www.ica.se/bild.jpg",
        stranger: photoUrl("users/other/recipes/a.jpg"),
        copied: photoUrl(`users/${UID}/recipes/shared_a.jpg`),
        heirloom: photoUrl(`users/${UID}/recipes/r1/heirloom/a.jpg`),
        avatar: photoUrl(`users/${UID}/avatars/a.jpg`),
        climbing: photoUrl(`users/${UID}/recipes/../a.jpg`),
        bucket: photoUrl(`users/${UID}/recipes/a.jpg`, "another-bucket"),
      };
      for (const [name, url] of Object.entries(never)) assertEqual(pick({ imageUrls: [url] }), null, name);
      assertEqual(pick({ imageUrls: [OWN], sourceArtefact: { type: "photoOcr" } }), null, "a scanned page");
    },
  },
  {
    name: "without a photo of their own the chat gets Butlery's picture",
    fn: () => {
      const page = html({ title: "A", imageUrls: ["https://www.ica.se/bild.jpg"] });
      has(page, "content=\"https://butlery.se/delat-recept.png\"", "og:image");
      lacks(page, "<img", "photo on the page");
      lacks(page, "ica.se", "the site's address");
      has(html({ title: "A", imageUrls: [OWN] }), `content="https://butlery.se/r/${CODE}/bild"`, "own og:image");
    },
  },
  {
    name: "a reader can report the recipe by mail, and the button opens the app",
    fn: () => {
      const page = html({ title: "A" });
      const mail = /href="(mailto:[^"]+)">Anmäl</.exec(page)?.[1].replace(/&amp;/g, "&") ?? "";
      has(mail, "mailto:support@butlery.se?", "the address");
      has(decodeURIComponent(mail), `https://butlery.se/r/${CODE}`, "the recipe's address in the mail");
      has(page, `href="https://app.butlery.se/s/${CODE}">Spara i Butlery<`, "the app");
      has(page, "<meta name=\"robots\" content=\"noindex\">", "noindex");
    },
  },
  {
    name: "portions, yield and time read as in the app",
    fn: () => {
      const facts = (core: Record<string, unknown>) =>
        buildLinkView(UID, "r1", { core: { title: "A", ...core } }).facts.join("|");
      assertEqual(facts({ portions: 1, timeMinutes: 45 }), "45 min|1 portion", "one");
      assertEqual(facts({ portions: 0, yieldText: "Ger 20 bullar", timeMinutes: 120 }), "2 h|Ger 20 bullar", "yield");
      assertEqual(facts({ portions: 4, yieldText: "20 bullar" }), "4 portioner", "portions win");
      assertEqual(facts({ timeMinutes: 0 }), "", "unknown");
    },
  },
  {
    name: "the amount is set apart without changing the line",
    fn: () => {
      const amounts: Record<string, string> = {
        "500 g blandfärs": "500 g",
        "1 ½ dl mjölk": "1 ½ dl",
        "1 1/2 dl mjölk": "1 1/2 dl",
        "½ tsk salt": "½ tsk",
        "4-5 vitlöksklyftor": "4-5",
        "2,5 dl grädde": "2,5 dl",
        "ca 2 dl vatten": "ca 2 dl",
        "1 gul lök": "1",
        "1 lime": "1",
        "salt": "",
        "100%ig choklad": "",
        "500 g": "500",
      };
      for (const [line, amount] of Object.entries(amounts)) {
        const row = ingredientRow(line);
        assertEqual(row.amount, amount, line);
        assertEqual([row.amount, row.rest].filter(Boolean).join(" "), line, `${line} kept`);
      }
    },
  },
  {
    name: "a source names nobody who shared it, and a huge one costs nothing",
    fn: () => {
      const is = (from: string, to: string) => assertEqual(sourceOf(from)?.url, to, from);
      is("https://www.tiktok.com/@kock/video/7?sec_user_id=SECRET&u_code=x", "https://www.tiktok.com/@kock/video/7");
      is("https://www.instagram.com/p/abc/?x=SECRET", "https://www.instagram.com/p/abc/");
      is("https://a.se/r?id=7&mkt_tok=x&_ga=y&utm_a=1&utm_a=2", "https://a.se/r?id=7");
      is("https://a.se/r?q=a%20b", "https://a.se/r?q=a%20b");
      const huge = `https://a.se/?${Array.from({ length: 60000 }, (_, i) => `utm_${i}=1`).join("&")}`;
      const before = Date.now();
      assertEqual(sourceOf(huge), null, "huge");
      if (Date.now() - before > 100) throw new Error("a huge address is slow");
    },
  },
  {
    name: "headings are dropped when they no longer match the rows",
    fn: () => {
      const view = buildLinkView(UID, "r1", { core: {
        title: "A", ingredients: ["2 ägg", "salt"], instructions: ["a", "b"],
        structuredIngredients: [{ raw: "3 ägg", section: "Deg" }, { raw: "salt", section: "Deg" }],
        instructionSections: ["Deg"],
      } });
      assertEqual(view.ingredients.map((s) => s.heading).join(), "", "ingredients");
      assertEqual(view.steps.length, 1, "steps");
      assertEqual(view.ingredients[0].rows.length, 2, "no row is lost");
    },
  },
  {
    name: "the photo is made small and loses what the camera stored",
    fn: async () => {
      const taken = await sharp({ create: { width: 3000, height: 4000, channels: 3, background: "#a33" } })
        .withExif({ IFD0: { Model: "SECRETphone" }, IFD3: { GPSLatitude: "59/1 20/1 0/1" } })
        .jpeg().toBuffer();
      if (!(await sharp(taken).metadata()).exif) throw new Error("the test photo has no exif");
      const small = await shrinkPhoto(taken);
      if (!small) throw new Error("no photo");
      const meta = await sharp(small).metadata();
      assertEqual(meta.exif, undefined, "exif");
      assertEqual(meta.xmp, undefined, "xmp");
      assertEqual(`${meta.format} ${meta.width}x${meta.height}`, `jpeg ${PHOTO_WIDTH}x${PHOTO_HEIGHT}`, "size");
      assertEqual(await shrinkPhoto(Buffer.from("not a photo")), null, "not a photo");
      assertEqual(await shrinkPhoto(taken.subarray(0, taken.length / 2)), null, "half a photo");
    },
  },
  {
    name: "a small file that unpacks to a huge picture is refused before it is unpacked",
    fn: async () => {
      const wide = (width: number, height: number) =>
        sharp({ create: { width, height, channels: 4, background: "#a33" }, limitInputPixels: false });
      const deep = await wide(5000, 4900).toColourspace("rgb16").png({ progressive: true }).toBuffer();
      assertEqual((await sharp(deep).metadata()).depth, "ushort", "depth");
      assertEqual(await shrinkPhoto(deep), null, "16 bits per colour");
      assertEqual(await shrinkPhoto(await wide(6000, 5000).jpeg().toBuffer()), null, "30 million pixels");
      const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"><rect width="9" height="9"/></svg>';
      assertEqual((await sharp(Buffer.from(svg)).metadata()).format, "svg", "the svg is readable");
      assertEqual(await shrinkPhoto(Buffer.from(svg)), null, "svg");
      assertEqual(await shrinkPhoto(await wide(90, 90).gif().toBuffer()), null, "gif");
      if (!(await shrinkPhoto(await wide(90, 90).webp().toBuffer()))) throw new Error("webp is refused");
      if (!(await shrinkPhoto(await wide(4000, 3000).png().toBuffer()))) throw new Error("a phone photo is refused");
    },
  },
  {
    name: "every answer carries the site's headers itself, the ones without a recipe too",
    fn: async () => {
      type Block = { source: string; headers: { key: string; value: string }[] };
      const web = JSON.parse(readFileSync(join(ROOT, "firebase.json"), "utf8"))
        .hosting.find((h: { target: string }) => h.target === "web");
      const site = Object.fromEntries((web.headers as Block[]).filter((b) => ["**", "/r/**"].includes(b.source))
        .flatMap((b) => b.headers.map((h) => [h.key, h.value])));
      assertEqual(Object.keys(site).length, 7, "headers in firebase.json");
      const ask = (method: string) => new Promise<{ status: number; sent: Record<string, string> }>((done) => {
        const sent: Record<string, string> = {};
        let status = 0;
        const response = {
          set: (name: string | Record<string, string>, value?: string) => {
            Object.assign(sent, typeof name === "string" ? { [name]: value } : name);
            return response;
          },
          status: (code: number) => { status = code; return response; },
          send: () => done({ status, sent }),
          on: () => response,
        };
        void recipePage({ method, url: "/r/x", headers: {} } as never, response as never);
      });
      // No Firebase app is started here, so the GET is the page's own failure.
      for (const [method, status] of [["PUT", 405], ["GET", 503]] as const) {
        const answer = await ask(method);
        assertEqual(answer.status, status, method);
        for (const [name, value] of Object.entries(site)) assertEqual(answer.sent[name], value, `${method} ${name}`);
      }
    },
  },
  {
    name: "the site sends /r/ here, out of search engines, with one policy",
    fn: () => {
      const config = JSON.parse(readFileSync(join(ROOT, "firebase.json"), "utf8"));
      type Block = { source: string; headers: { key: string; value: string }[] };
      const web = config.hosting.find((h: { target: string }) => h.target === "web");
      assertEqual(JSON.stringify(web.rewrites),
        JSON.stringify([{ source: "/r/**", function: { functionId: "recipePage", region: "europe-west1" } }]), "rewrites");
      const value = (source: string, key: string) =>
        (web.headers as Block[]).find((b) => b.source === source)?.headers.find((h) => h.key === key)?.value;
      assertEqual(value("/r/**", "X-Robots-Tag"), "noindex", "robots");
      assertEqual(value("/r/**", "Referrer-Policy"), "no-referrer", "referrer");
      assertEqual(value("/r/**", "Content-Security-Policy"), undefined, "a second policy");
      const csp = value("**", "Content-Security-Policy") ?? "";
      for (const rule of ["script-src 'none'", "img-src 'self'", "style-src 'self'", "font-src 'self'"]) has(csp, rule, "csp");
      const page = html({ title: "A", imageUrls: [OWN] });
      lacks(page, "<style", "inline style, which the policy stops");
      lacks(page, "style=", "inline style");
      if (new RegExp(web.redirects[0].regex.replace("?P<", "?<")).test(`/r/${CODE}`)) {
        throw new Error("the app redirect catches /r/");
      }
    },
  },
];

runTests("The page behind an open recipe link", cases);
