/**
 * The recipe behind an open link, for the app (BUT-681): the same fields as
 * the page `butlery.se/r/{code}` shows, decided by the same check.
 *
 * Any signed-in caller may ask, a guest too, and neither age nor account age
 * is asked for: the page shows the same to anyone without signing in.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { Firestore, getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { logger } from "firebase-functions/logger";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isLinkCode, readLinkedRecipe, recipeLinksOn } from "../recipes/recipe-link-store";
import { buildLinkAnswer, LinkedRecipeAnswer } from "../recipes/recipe-link-view";

export interface GetLinkedRecipeRequest {
  code: string;
}

export const getLinkedRecipe = onCall<GetLinkedRecipeRequest>(
  { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
  async (request): Promise<LinkedRecipeAnswer> => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign-in required.");
    await enforceRateLimit(request.auth.uid, "getLinkedRecipe");
    const code = (request.data as { code?: unknown } | null | undefined)?.code;
    const answer = await answerLinkedRecipe(getFirestore(), getStorage().bucket().name, code);
    // Neither the code nor the caller: who opened which recipe is kept nowhere.
    logger.info("recipe_link.read", { found: answer !== null });
    // One answer for every reason, so it never says that a recipe existed.
    if (!answer) throw new HttpsError("not-found", "recipe-link-gone");
    return answer;
  },
);

/** Null for every link that shows nothing, a malformed code and the switch off included. */
export async function answerLinkedRecipe(
  db: Firestore,
  bucket: string,
  code: unknown,
): Promise<LinkedRecipeAnswer | null> {
  if (!isLinkCode(code) || !(await recipeLinksOn(db))) return null;
  const linked = await readLinkedRecipe(db, code);
  return linked && buildLinkAnswer(linked, code, bucket);
}
