/**
 * The text of the notifications someone may send before the recipient has
 * accepted them. The server writes it: a caller's own text would reach a person
 * who has not answered yet.
 */

import { Firestore, getFirestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import {
  NotificationLocale,
  readRecipientLocale,
} from "../shared/notification-locale";
import type { NotifiableRequestType } from "./client-notification-types";

const MAX_NAME = 60;
const MAX_RECIPE_TITLE = 120;

interface RequestText {
  title: string;
  body: (name: string, recipeTitle: string) => string;
}

/** Same wording as the app's; `notification_types_contract_test.dart` compares them. */
export const REQUEST_TEXTS: Record<
  NotifiableRequestType,
  Record<NotificationLocale, RequestText>
> = {
  friend: {
    sv: {
      title: "Ny vänskapsförfrågan",
      body: (name) => `${name} vill bli vän med dig`,
    },
    en: {
      title: "New friend request",
      body: (name) => `${name} wants to be your friend`,
    },
  },
  recipeShareRequest: {
    sv: {
      title: "Receptförfrågan",
      body: (name, title) => `${name} vill se ditt recept ”${title}”`,
    },
    en: {
      title: "Recipe request",
      body: (name, title) => `${name} wants to see your recipe “${title}”`,
    },
  },
};

export const UNKNOWN_SENDER: Record<NotificationLocale, string> = {
  sv: "Okänd användare",
  en: "Unknown user",
};

/** One line, so a name cannot lay out text of its own in the notice. */
function oneLine(value: unknown, max: number): string {
  if (typeof value !== "string") return "";
  return value.replace(/[\p{C}\p{Z}\s]+/gu, " ").trim().slice(0, max);
}

export interface RequestNotification {
  title: string;
  body: string;
  data: Record<string, string>;
}

export async function buildRequestNotification(opts: {
  request: NotifiableRequestType;
  callerUid: string;
  targetUserId: string;
  data: Record<string, string>;
  db?: Firestore;
  getLocale?: typeof readRecipientLocale;
}): Promise<RequestNotification> {
  const { request, callerUid, targetUserId, data, getLocale = readRecipientLocale } = opts;
  const db = opts.db ?? getFirestore();

  const isRecipe = request === "recipeShareRequest";
  const recipeId = data.targetId;
  if (isRecipe && (!recipeId || recipeId.includes("/"))) {
    throw new HttpsError("invalid-argument", "A recipe id is required");
  }

  const [profile, recipe, locale] = await Promise.all([
    db.collection("public_profiles").doc(callerUid).get(),
    isRecipe
      ? db.collection("users").doc(targetUserId)
        .collection("recipes").doc(recipeId).get()
      : null,
    getLocale(targetUserId).catch(() => null),
  ]);
  if (recipe && !recipe.exists) {
    // Same answer as for a stranger, so it says nothing about the recipe.
    throw new HttpsError(
      "permission-denied",
      "Not authorized to send notifications to this user"
    );
  }

  const language = locale ?? "sv";
  const senderName = oneLine(profile.get("displayName"), MAX_NAME);
  const recipeTitle = oneLine(recipe?.get("core.title"), MAX_RECIPE_TITLE);
  const text = REQUEST_TEXTS[request][language];

  const kept: Record<string, string> = {
    route: data.route,
    targetId: data.targetId ?? "",
    notificationType: data.notificationType,
    fromUserId: callerUid,
    senderUserId: callerUid,
  };
  if (senderName) kept.fromUserName = senderName;
  if (isRecipe) kept.recipeId = recipeId;
  // Read by the app to open the request; neither is shown as text.
  for (const key of ["type", "requestId"] as const) {
    const value = data[key];
    if (typeof value === "string" && /^[\w-]{1,128}$/.test(value)) kept[key] = value;
  }

  return {
    title: text.title,
    body: text.body(senderName || UNKNOWN_SENDER[language], recipeTitle),
    data: kept,
  };
}
