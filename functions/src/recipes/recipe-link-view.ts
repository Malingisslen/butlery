/**
 * What a stranger sees of a recipe behind an open link (BUT-681), and nothing
 * else: every field is picked by name. The page's HTML is built from this and
 * never from the recipe, so a field added to the recipe stays private until
 * someone adds it here.
 */

import { DocumentData } from "firebase-admin/firestore";
import { buildPublicCopy, coreOf, isOwnStorageImage } from "./public-recipe-copy";
import { parseDownloadUrl, StorageObject } from "./public-recipe-images";

export interface IngredientRow {
  /** "1 ½ dl", or "" when the line does not start with an amount. */
  amount: string;
  rest: string;
}

export interface Section<T> {
  heading: string;
  rows: T[];
}

export interface RecipeLinkView {
  title: string;
  /** "45 min", "4 portioner". */
  facts: string[];
  source: { site: string; url: string | null } | null;
  ingredients: Section<IngredientRow>[];
  steps: Section<string>[];
  /** Names of parts the recipe points at but does not hold. */
  missingParts: string[];
}

/** `TimeFormatUtils.formatCookingTime` in the app. */
function timeText(minutes: number): string {
  if (minutes < 60) return `${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m === 0 ? `${h} h` : `${h} h ${m} min`;
}

/** A known number of portions wins over the yield text, as in `RecipeCore`. */
function makesText(portions: unknown, yieldText: unknown): string | null {
  if (typeof portions === "number" && portions > 0) {
    return portions === 1 ? "1 portion" : `${String(portions).replace(".", ",")} portioner`;
  }
  const makes = typeof yieldText === "string" ? yieldText.trim().replace(/^ger\s+/i, "") : "";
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
export function sourceOf(value: unknown): RecipeLinkView["source"] {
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

export function buildLinkView(uid: string, recipeId: string, recipe: DocumentData): RecipeLinkView {
  const copy = buildPublicCopy(uid, recipeId, recipe);
  const minutes = copy.timeMinutes as number | null;
  const makes = makesText(copy.portions, copy.yieldText);

  const lines = copy.ingredients as string[];
  const structured = (copy.structuredIngredients ?? []) as DocumentData[];
  // The app drops the structured rows when they no longer match the text.
  const aligned =
    structured.length === lines.length && structured.every((row, i) => row.raw === lines[i]);
  const steps = copy.instructions as string[];
  const stepHeadings = (copy.instructionSections ?? []) as string[];
  const parts = (copy.embeddedParts ?? []) as DocumentData[];

  return {
    title: (copy.title as string).trim() || "Recept",
    facts: [minutes ? timeText(Math.round(minutes)) : null, makes].filter(
      (fact): fact is string => fact !== null,
    ),
    source: sourceOf(coreOf(recipe)?.sourceUrl),
    ingredients: sections(lines.map(ingredientRow), (i) =>
      aligned ? (structured[i].section ?? "") : "",
    ),
    steps: sections(steps, (i) => (stepHeadings.length === steps.length ? stepHeadings[i] : "")),
    missingParts: parts
      .filter((part) => part.status !== "ready")
      .map((part) => part.sourceTitle || part.heading || "en del av rätten"),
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
