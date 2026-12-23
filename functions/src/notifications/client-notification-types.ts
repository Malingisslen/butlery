/**
 * The closed list of notifications an app may ask the server to send.
 *
 * The app's copy is `NotificationStrategy` in
 * `lib/services/notifications/`, compared by
 * `notification_types_contract_test.dart`. Types the server sends itself
 * (moderation, digest, win-back) are absent on purpose: a client naming one is
 * refused.
 */

import { HttpsError } from "firebase-functions/v2/https";
import type { ClientNotificationCategory } from "../shared/preference-aware-push";
import type { NotificationRoute } from "../shared/notification-payload";

/** What a not-yet-friend may ask, as `social_requests.type` stores it. */
export type NotifiableRequestType = "friend" | "recipeShareRequest";

export interface ClientNotificationType {
  category: ClientNotificationCategory;
  route: NotificationRoute;
  /** `row` leaves a row in the recipient's list; `silent` may never show text. */
  delivery: "row" | "push_only" | "silent";
  /**
   * The pending request that lets someone who is not a friend send this type.
   * Such a type always gets the server's text, never the caller's.
   */
  request?: NotifiableRequestType;
}

export const CLIENT_NOTIFICATION_TYPES: Readonly<Record<string, ClientNotificationType>> = {
  friend_request_received: {
    category: "friends", route: "/friend_request", delivery: "row", request: "friend",
  },
  friend_request_accepted: { category: "friends", route: "/friends", delivery: "row" },
  friend_online: { category: "friends", route: "/friends", delivery: "push_only" },
  recipe_share_request: {
    category: "friends", route: "/recipe", delivery: "row", request: "recipeShareRequest",
  },
  recipe_shared: { category: "recipes", route: "/recipe", delivery: "row" },
  cook_snap_added: { category: "recipes", route: "/recipe", delivery: "row" },
  rating_notice: { category: "recipes", route: "/recipe", delivery: "row" },
  comment_posted: { category: "recipes", route: "/comment_thread", delivery: "row" },
  comment_reply: { category: "recipes", route: "/comment_thread", delivery: "row" },
  comment_mention: { category: "recipes", route: "/comment_thread", delivery: "row" },
  comment_like: { category: "recipes", route: "/comment_thread", delivery: "row" },
  collaboration_invite: { category: "collaboration", route: "/recipe", delivery: "row" },
  collaboration_enabled: { category: "collaboration", route: "/recipe", delivery: "row" },
  member_removed: { category: "collaboration", route: "/recipe", delivery: "silent" },
  shopping_list_update: { category: "shopping", route: "/home", delivery: "silent" },
  activity_digest: { category: "social", route: "/home", delivery: "push_only" },
  // The chat itself holds the message, so its text is not copied to the list.
  new_message: { category: "messaging", route: "/conversation", delivery: "push_only" },
};

/** FCM refuses a larger message, so nothing that could be delivered is lost. */
const MAX_DATA_LENGTH = 4096;

/**
 * The entry for what the caller asked to send, or `invalid-argument`.
 *
 * `claimedSilent` is what the caller sent and may be any JSON value; callers branch
 * on the returned `silent`, never on the claim, or a truthy non-boolean is
 * judged as one kind of push and sent as the other.
 */
export function requireClientNotificationType(
  data: Record<string, string> | undefined,
  claimedSilent: unknown
): { notificationType: string; spec: ClientNotificationType; silent: boolean } {
  const notificationType = data?.notificationType;
  const spec =
    typeof notificationType === "string" &&
    Object.prototype.hasOwnProperty.call(CLIENT_NOTIFICATION_TYPES, notificationType)
      ? CLIENT_NOTIFICATION_TYPES[notificationType]
      : undefined;
  if (!notificationType || !spec) {
    throw new HttpsError("invalid-argument", "Unknown notification type");
  }
  if (data?.route !== spec.route) {
    throw new HttpsError("invalid-argument", "Wrong route for the notification type");
  }
  const silent = spec.delivery === "silent";
  if ((claimedSilent ?? false) !== silent) {
    throw new HttpsError("invalid-argument", "Wrong delivery for the notification type");
  }
  const targetId: unknown = data.targetId;
  if (targetId !== undefined && typeof targetId !== "string") {
    throw new HttpsError("invalid-argument", "targetId must be a string");
  }
  if (JSON.stringify(data).length > MAX_DATA_LENGTH) {
    throw new HttpsError("invalid-argument", "data is too large");
  }
  return { notificationType, spec, silent };
}
