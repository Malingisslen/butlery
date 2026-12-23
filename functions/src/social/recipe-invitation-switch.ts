/**
 * The server's own switch for recipe invitations: sending and accepting are
 * refused unless `system/config.recipeInvitationsEnabled` is true. The app's
 * flag stops only the app. Ending and leaving never ask, since getting out of
 * something must always work.
 */

import { Firestore } from "firebase-admin/firestore";

const SWITCH_COLLECTION = "system";
const SWITCH_DOC = "config";
const SWITCH_FIELD = "recipeInvitationsEnabled";

export async function recipeInvitationsOn(db: Firestore): Promise<boolean> {
  const config = await db.collection(SWITCH_COLLECTION).doc(SWITCH_DOC).get();
  return config.data()?.[SWITCH_FIELD] === true;
}
