/**
 * The feed row for recipes a person put on their profile (BUT-2525):
 * `activity_events/published_{uid}_{yyyymmdd}`, one per person and Stockholm
 * day however many recipes. Only `reconcilePublicRecipe` writes it, in the
 * transaction that writes or removes the profile copy, so a row never names a
 * recipe that is not on the profile. `firestore.rules` keeps clients off the
 * type and the id. Pure, so every transition can be tested without an emulator.
 */

import { DocumentData, DocumentSnapshot, Timestamp } from "firebase-admin/firestore";
import { stockholmDay } from "../family/household-away";

export const PUBLISHED_TYPE = "published";

export interface PublishedRecipe {
  id: string;
  title: string;
  imageUrl: string | null;
  publishedAt: Timestamp;
}

export function publishedEventId(uid: string, publishedAt: Timestamp): string {
  const day = stockholmDay(publishedAt.toDate()).replace(/-/g, "");
  return `${PUBLISHED_TYPE}_${uid}_${day}`;
}

/**
 * Whether new feed rows are written, from `system/config`. An app that does
 * not know the type reads it as a cooked recipe, so this stays off until the
 * versions in use know it. Rows already written are still kept up to date and
 * taken away when it is off.
 */
export function publishedFeedOn(config: DocumentSnapshot): boolean {
  return config.get("publishedFeedEnabled") === true;
}

/** Opt-out, as in the app: missing is on. */
export function sharesPublished(profile: DocumentSnapshot): boolean {
  if (profile.get("isHidden") === true) return false;
  if (profile.get("shareActivityToFeed") === false) return false;
  const types = profile.get("activityFeedEventTypes") as DocumentData | undefined;
  return types?.[PUBLISHED_TYPE] !== false;
}

/** The entry for a profile copy as it is stored, its photo the public one. */
export function publishedEntry(copy: DocumentData, publishedAt: Timestamp): PublishedRecipe {
  const images = Array.isArray(copy.imageUrls) ? copy.imageUrls : [];
  const image = copy.thumbnailUrl ?? images[0];
  return {
    id: copy.id as string,
    title: copy.title as string,
    imageUrl: typeof image === "string" ? image : null,
    publishedAt,
  };
}

/** The recipes of [row], or null when it is missing or not the server's own. */
export function publishedRecipes(row: DocumentSnapshot, uid: string): PublishedRecipe[] | null {
  if (!row.exists || row.get("actorId") !== uid || row.get("type") !== PUBLISHED_TYPE) return null;
  const stored = row.get("extraData.recipes");
  return Array.isArray(stored) ? (stored as PublishedRecipe[]) : [];
}

/** [recipes] with [entry] in place of any earlier one for the same recipe. */
export function withEntry(recipes: PublishedRecipe[], entry: PublishedRecipe): PublishedRecipe[] {
  return [...recipes.filter((r) => r.id !== entry.id), entry].sort(
    (a, b) => a.publishedAt.toMillis() - b.publishedAt.toMillis(),
  );
}

/**
 * The whole row for a non-empty [recipes], oldest first. The newest one names
 * the row and dates it, so the feed sorts it by the latest addition.
 */
export function publishedRow(
  uid: string,
  displayName: unknown,
  recipes: PublishedRecipe[],
): DocumentData {
  const latest = recipes[recipes.length - 1];
  return {
    actorId: uid,
    actorDisplayName: typeof displayName === "string" && displayName !== "" ? displayName : "?",
    type: PUBLISHED_TYPE,
    recipeId: latest.id,
    recipeTitle: latest.title,
    extraData: { recipes },
    createdAt: latest.publishedAt,
  };
}
