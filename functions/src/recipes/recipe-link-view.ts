/**
 * What a stranger sees of a recipe behind an open link (BUT-681), and nothing
 * else: every field is picked by name in [linkFields]. The page and the answer
 * to the app are built from it and never from the recipe, so a field added to
 * the recipe stays private until someone adds it here.
 */

import { DocumentData } from "firebase-admin/firestore";
import { buildPublicCopy, coreOf, isOwnStorageImage } from "./public-recipe-copy";
import { parseDownloadUrl, StorageObject } from "./public-recipe-images";
import { LinkedRecipe, linkPhotoUrl } from "./recipe-link-store";

export interface IngredientRow {
  /** "1 ½ dl", or "" when the line does not start with an amount. */
  amount: string;
  rest: string;
}

export interface Section<T> {
  heading: string;
  rows: T[];
}

/** The whole list of what may leave the house, before anyone formats it. */
interface LinkFields {
  title: string;
  timeMinutes: number | null;
  portions: number | null;
  /** Null when the portions are known, which win. */
  yieldText: string | null;
  source: { site: string; url: string | null } | null;
  ingredients: Section<string>[];
  steps: Section<string>[];
  /** Names of parts the recipe points at but does not hold. */
  missingParts: string[];
}

/** What `getLinkedRecipe` answers the app. */
export interface LinkedRecipeAnswer extends LinkFields {
  /** The photo as the page serves it, never its address in Storage. */
  photoUrl: string | null;
}

export interface RecipeLinkView {
  title: string;
  /** "45 min", "4 portioner". */
  facts: string[];
  source: LinkFields["source"];
  ingredients: Section<IngredientRow>[];
  steps: Section<string>[];
  missingParts: string[];
}

/** `TimeFormatUtils.formatCookingTime` in the app. */
function timeText(minutes: number): string {
  if (minutes < 60) return `${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m === 0 ? `${h} h` : `${h} h ${m} min`;
}

function makesText({ portions, yieldText }: LinkFields): string | null {
  if (portions !== null) {
    return portions === 1 ? "1 portion" : `${String(portions).replace(".", ",")} portioner`;
  }
  const makes = (yieldText ?? "").replace(/^ger\s+/i, "");
  return makes ? `Ger ${makes}` : null;
}

/** Parameters that follow a reader or name the person who shared the page. */
const TRACKING =
  /^(utm_\w+|msclkid|gclid|gbraid|wbraid|dclid|fbclid|yclid|ttclid|mc_cid|mc_eid|igsh|igshid|si|_t|_r|_ga|_gl|mkt_tok|epik|srsltid|mibextid|rcm)$/i;

/** Their share links name the sharer in many ways, and the path is enough. */
const SHARER_IN_QUERY = /(^|\.)(tiktok|instagram|linkedin|pinterest)(\.\w+){1,2}$/;

/** A longer address is no page a person saved, and taking it apart is slow. */
const MAX_SOURCE_URL = 2000;

/** The site a recipe came from. Only an https address becomes a link. */
export function sourceOf(value: unknown): LinkFields["source"] {
  if (typeof value !== "string" || value.length > MAX_SOURCE_URL) return null;
  let url: URL;
  try {
    url = new URL(value.trim());
  } catch {
    return null;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") return null;
  const site = url.hostname.replace(/^(www|m)\./, "");
  if (!site.includes(".")) return null;
  if (url.protocol === "http:") return { site, url: null };
  url.username = "";
  url.password = "";
  url.hash = "";
  if (SHARER_IN_QUERY.test(url.hostname)) {
    url.search = "";
  } else {
    const all = [...url.searchParams];
    const kept = all.filter(([name]) => !TRACKING.test(name));
    if (kept.length < all.length) url.search = new URLSearchParams(kept).toString();
  }
  return { site, url: url.href };
}

const NUMBER = "(?:\\d+(?:[.,/]\\d+)?(?:\\s\\d+/\\d+)?\\s?[½¼¾⅓⅔⅛⅜⅝⅞]?|[½¼¾⅓⅔⅛⅜⅝⅞])";
const UNITS = "kg|hg|g|mg|l|dl|cl|ml|msk|tsk|krm|st|cm|nypor|nypa|klyftor|klyfta|burkar|burk|paket|förp|port";
const AMOUNT = new RegExp(
  `^((?:ca\\.?\\s)?${NUMBER}(?:\\s?[-–]\\s?${NUMBER})?(?:\\s?(?:${UNITS})\\.?(?=\\s))?)\\s+(\\S.*)$`,
  "isu",
);

/** The line as written, with its amount set apart so the page can stress it. */
export function ingredientRow(line: string): IngredientRow {
  const text = line.trim();
  const match = AMOUNT.exec(text);
  return match ? { amount: match[1].trim(), rest: match[2] } : { amount: "", rest: text };
}

/** `IngredientDisplayRow`: neighbours under the same heading share it. */
function sections<T>(rows: T[], headingAt: (i: number) => string): Section<T>[] {
  const out: Section<T>[] = [];
  rows.forEach((row, i) => {
    const heading = headingAt(i).trim();
    const last = out[out.length - 1];
    if (last && last.heading === heading) last.rows.push(row);
    else out.push({ heading, rows: [row] });
  });
  return out;
}

const UNNAMED_PART = "en del av rätten";

function linkFields(uid: string, recipeId: string, recipe: DocumentData): LinkFields {
  const core = coreOf(recipe);
  const copy = buildPublicCopy(uid, recipeId, recipe);
  const minutes = copy.timeMinutes as number | null;
  // A known number of portions wins over the yield text, as in `RecipeCore`.
  const portions = (copy.portions as number | null) || null;
  const yieldText = ((copy.yieldText ?? "") as string).trim();

  const lines = copy.ingredients as string[];
  const structured = (copy.structuredIngredients ?? []) as DocumentData[];
  // The app drops the structured rows when they no longer match the text.
  const aligned =
    structured.length === lines.length && structured.every((row, i) => row.raw === lines[i]);
  const steps = copy.instructions as string[];
  const stepHeadings = (copy.instructionSections ?? []) as string[];
  const parts = (copy.embeddedParts ?? []) as DocumentData[];
  const missingParts = parts
    .filter((part) => part.status !== "ready")
    .map((part) => part.sourceTitle || part.heading || UNNAMED_PART);
  // The copy has a ceiling. A row it left out counts as a missing part, so
  // that a saved copy never reads as free from what the row held.
  const rows: unknown[] = Array.isArray(core?.ingredients) ? core.ingredients : [];
  if (rows.some((row, i) => row !== lines[i])) missingParts.push(UNNAMED_PART);

  return {
    title: (copy.title as string).trim() || "Recept",
    timeMinutes: minutes ? Math.round(minutes) : null,
    portions,
    yieldText: portions === null && yieldText ? yieldText : null,
    source: sourceOf(core?.sourceUrl),
    ingredients: sections(
      lines.map((line) => line.trim()),
      (i) => (aligned ? (structured[i].section ?? "") : ""),
    ),
    steps: sections(steps, (i) => (stepHeadings.length === steps.length ? stepHeadings[i] : "")),
    missingParts,
  };
}

export function buildLinkView(uid: string, recipeId: string, recipe: DocumentData): RecipeLinkView {
  const fields = linkFields(uid, recipeId, recipe);
  return {
    title: fields.title,
    facts: [fields.timeMinutes ? timeText(fields.timeMinutes) : null, makesText(fields)].filter(
      (fact): fact is string => fact !== null,
    ),
    source: fields.source,
    ingredients: fields.ingredients.map(({ heading, rows }) => ({
      heading,
      rows: rows.map(ingredientRow),
    })),
    steps: fields.steps,
    missingParts: fields.missingParts,
  };
}

/** The page's fields as data, for the app to build a recipe from. */
export function buildLinkAnswer(
  { ownerId, recipeId, recipe }: LinkedRecipe,
  code: string,
  bucket: string,
): LinkedRecipeAnswer {
  const photo = linkPhoto(ownerId, recipeId, recipe, bucket);
  return {
    ...linkFields(ownerId, recipeId, recipe),
    photoUrl: photo ? linkPhotoUrl(code) : null,
  };
}

/**
 * The owner's own photo of the recipe, or null. `buildPublicCopy` has already
 * left out other sites' photos, photos copied from another person's recipe
 * and scanned pages. An heirloom photo lies in a folder of its own and is
 * private.
 */
export function linkPhoto(
  uid: string,
  recipeId: string,
  recipe: DocumentData,
  bucket: string,
): StorageObject | null {
  const urls = buildPublicCopy(uid, recipeId, recipe).imageUrls as string[];
  for (const url of urls) {
    const object = isOwnStorageImage(url, uid) ? parseDownloadUrl(url) : null;
    if (object?.bucket !== bucket) continue;
    const file = object.path.slice(`users/${uid}/recipes/`.length);
    if (object.path === `users/${uid}/recipes/${file}` && !file.includes("/")) return object;
  }
  return null;
}
