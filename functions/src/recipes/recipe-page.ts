/**
 * `butlery.se/r/<code>` and its photo, `/r/<code>/bild` (BUT-681). Open to
 * anyone, reached through the rewrite on the hosting site `web`.
 *
 * Every link that shows nothing, whatever the reason, gets the same status,
 * headers and page.
 *
 * Region and instance ceiling: inherited via `setGlobalOptions` in index.ts.
 */

import { Firestore, getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { logger } from "firebase-functions/logger";
import { onRequest } from "firebase-functions/v2/https";
import { FAILED_HTML, NOT_FOUND_HTML, recipeLinkHtml } from "./recipe-link-html";
import { loadLinkPhoto } from "./recipe-link-photo";
import { readLinkedRecipe, recipeLinksOn } from "./recipe-link-store";
import { buildLinkView, linkPhoto } from "./recipe-link-view";
import { StorageObject } from "./public-recipe-images";

/** How long a closed link may live on in Google's network and in a browser. */
const CACHE = "public, max-age=300, s-maxage=300";
const HTML = "text/html; charset=utf-8";
const SWITCH_MS = 60_000;

/**
 * The same as `firebase.json` gives `/r/**`, said here too: Hosting leaves its
 * own headers off a 404 that comes from a function (measured on butlery.se
 * 2026-12-27; the emulator does not show it). A test keeps the two equal.
 */
export const PAGE_HEADERS: Record<string, string> = {
  "Strict-Transport-Security": "max-age=63072000; includeSubDomains; preload",
  "Content-Security-Policy":
    "default-src 'none'; script-src 'none'; style-src 'self'; connect-src 'none'; img-src 'self'; " +
    "font-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'none'; object-src 'none'",
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "no-referrer",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
  "X-Robots-Tag": "noindex",
};

export interface PageAnswer {
  status: number;
  headers: Record<string, string>;
  body: string | Buffer;
}

export interface PageDeps {
  db: Firestore;
  bucket: string;
  linksOn: () => Promise<boolean>;
  loadPhoto: (object: StorageObject) => Promise<Buffer | null>;
}

const NOT_FOUND: PageAnswer = {
  status: 404,
  headers: { "Content-Type": HTML, "Cache-Control": CACHE },
  body: NOT_FOUND_HTML,
};

const PATH = /^\/r\/([A-Za-z0-9]{22})(\/bild)?$/;

/** [url] is the path with its query, as the reader's browser asked for it. */
export async function answerRecipePage(url: string, deps: PageDeps): Promise<PageAnswer> {
  const [path, ...query] = url.split("?");
  const match = PATH.exec(path);
  if (!match) return NOT_FOUND;
  // Chats and ads add parameters, and each would be a page of its own in the
  // cache. Sent on before anything is read.
  if (query.length > 0) {
    return { status: 302, headers: { Location: path, "Cache-Control": CACHE }, body: "" };
  }
  const [, code, wantsPhoto] = match;

  const linked = await readLinkedRecipe(deps.db, code);
  if (!linked || !(await deps.linksOn())) return NOT_FOUND;
  const { ownerId, recipeId, recipe } = linked;
  const object = linkPhoto(ownerId, recipeId, recipe, deps.bucket);

  if (wantsPhoto) {
    const photo = object ? await deps.loadPhoto(object) : null;
    if (!photo) return NOT_FOUND;
    return {
      status: 200,
      headers: { "Content-Type": "image/jpeg", "Cache-Control": CACHE },
      body: photo,
    };
  }
  return {
    status: 200,
    headers: { "Content-Type": HTML, "Cache-Control": CACHE },
    body: recipeLinkHtml(buildLinkView(ownerId, recipeId, recipe), code, object !== null),
  };
}

let linksSwitch: { on: boolean; readAtMs: number } | null = null;

/** The switch, read at most once a minute per instance. */
async function linksOnCached(db: Firestore): Promise<boolean> {
  if (!linksSwitch || Date.now() - linksSwitch.readAtMs > SWITCH_MS) {
    linksSwitch = { on: await recipeLinksOn(db), readAtMs: Date.now() };
  }
  return linksSwitch.on;
}

export const recipePage = onRequest(
  { invoker: "public", memory: "1GiB" },
  async (request, response) => {
    response.set(PAGE_HEADERS);
    if (request.method !== "GET" && request.method !== "HEAD") {
      response.status(405).set("Allow", "GET, HEAD").send("");
      return;
    }
    let answer: PageAnswer;
    try {
      const db = getFirestore();
      answer = await answerRecipePage(request.url, {
        db,
        bucket: getStorage().bucket().name,
        linksOn: () => linksOnCached(db),
        loadPhoto: loadLinkPhoto,
      });
    } catch (error) {
      // Not the message: Storage and Firestore put the path, with the uid, in it.
      const { name, code } = (error ?? {}) as { name?: unknown; code?: unknown };
      logger.error("recipe_page.failed", { name: String(name), code: String(code) });
      answer = {
        status: 503,
        headers: { "Content-Type": HTML, "Cache-Control": "no-store" },
        body: FAILED_HTML,
      };
    }
    response.status(answer.status).set(answer.headers).send(answer.body);
  },
);
