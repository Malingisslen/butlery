/**
 * The two calls behind "Skicka länk" and "Stäng av länken" (BUT-681).
 *
 * Opening checks who may: the caller's own recipe, an account that has given
 * its age and is past the first hour. People aged 15 to 17 may (Malin
 * 2026-12-26), unlike showing a recipe on the profile, so
 * `sync-public-recipe.ts` and its `minor` refusal are not reused here. Closing
 * asks for a signed-in caller and nothing more, since taking something back
 * must always work.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { Firestore, getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { enforceRateLimit } from "../middleware/rate_limiter";
import {
  closeOwnRecipeLink,
  isLinkCode,
  linkUrl,
  openRecipeLink,
} from "../recipes/recipe-link-store";
import { assertAccountMatured, assertAgeCompliant } from "../shared/caller-eligibility";
import { hashUid } from "../shared/hash-uid";
import { isValidDocId } from "../shared/valid-doc-id";

export interface CreateRecipeLinkRequest {
  recipeId: string;
  /** The code a close just turned off, to turn the same link on again. */
  reopenCode?: string | null;
}

export interface CreateRecipeLinkResponse {
  code: string;
  url: string;
}

export interface CloseRecipeLinkResponse {
  closed: boolean;
}

/** The server's own switch, so nothing opens before the page exists. Missing is off. */
async function recipeLinksOn(db: Firestore): Promise<boolean> {
  const config = await db.collection("system").doc("config").get();
  return config.data()?.recipeLinksEnabled === true;
}

function recipeIdOf(data: unknown): string {
  const recipeId = (data as { recipeId?: unknown } | null | undefined)?.recipeId;
  if (!isValidDocId(recipeId)) {
    throw new HttpsError("invalid-argument", "recipeId is required.");
  }
  return recipeId;
}

export const createRecipeLink = onCall<CreateRecipeLinkRequest>(
  { enforceAppCheck: true },
  async (request): Promise<CreateRecipeLinkResponse> => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign-in required.");
    const recipeId = recipeIdOf(request.data);
    const reopen = request.data.reopenCode ?? null;
    if (reopen !== null && !isLinkCode(reopen)) {
      throw new HttpsError("invalid-argument", "reopenCode is not a link code.");
    }
    const db = getFirestore();
    assertAgeCompliant(request.auth);
    await assertAccountMatured(db, request.auth);
    await enforceRateLimit(request.auth.uid, "createRecipeLink");
    return createRecipeLinkWithDeps(db, request.auth.uid, recipeId, reopen);
  },
);

export async function createRecipeLinkWithDeps(
  db: Firestore,
  uid: string,
  recipeId: string,
  reopenCode: string | null,
): Promise<CreateRecipeLinkResponse> {
  if (!(await recipeLinksOn(db))) {
    throw new HttpsError("failed-precondition", "recipe-links-off");
  }
  const { code, refusal } = await openRecipeLink(db, uid, recipeId, reopenCode);
  logger.info("recipe_link.create", { uid_hash: hashUid(uid), refusal: refusal ?? null });
  if (!code) throw new HttpsError("failed-precondition", refusal ?? "account-gone");
  return { code, url: linkUrl(code) };
}

export const closeRecipeLink = onCall<{ recipeId: string }>(
  { enforceAppCheck: true },
  async (request): Promise<CloseRecipeLinkResponse> => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign-in required.");
    const recipeId = recipeIdOf(request.data);
    await enforceRateLimit(request.auth.uid, "closeRecipeLink");
    const closed = await closeOwnRecipeLink(getFirestore(), request.auth.uid, recipeId);
    logger.info("recipe_link.close", { uid_hash: hashUid(request.auth.uid), closed });
    return { closed };
  },
);
