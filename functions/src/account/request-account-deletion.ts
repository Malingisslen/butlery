/**
 * BUT-788: server-side account deletion.
 *
 * Replaces the prior client-driven cascade that ran in
 * `lib/services/account/account_deletion_service.dart`. Eliminates the
 * auth-context-race: client called `firebaseAuth.user.delete()` directly,
 * which invalidated the session before the Firestore cascade could
 * complete — risking orphaned Firestore data the client could no longer
 * touch, or audit-log rows with the wrong actor.
 *
 * **New flow**
 *
 *   1. Client (`AccountDeletionService.deleteUserAccount`) signs the user
 *      in fresh, then calls this callable.
 *   2. Callable validates `auth_time < 5 min` (re-auth requirement).
 *   3. Cascade module (`account-deletion-cascade.ts`) deletes the user's
 *      own-data across ~25 Firestore collections, run as Admin SDK.
 *   4. Storage prefixes `users/{uid}/` and `quarantine/users/{uid}/` are wiped.
 *   5. `getAuth().deleteUser(uid)` runs LAST. This fires the existing
 *      `onUserDeleted` v1 auth trigger which handles cross-user cleanup
 *      (group memberships, presence rows, notification queues, content
 *      tombstones, report anonymization, etc.).
 *   6. Audit-log entry written to `deletion_audit_logs` with a 180-day TTL
 *      via `expireAt` (matches `cleanupOldAuditLogs` retention).
 *
 * **Re-auth check**: the callable rejects with `failed-precondition` +
 * `requires-recent-login` code if the ID token's `auth_time` is older
 * than 5 minutes. Client surfaces this to the deletion confirmation UI
 * to trigger a re-authentication prompt. A guest is exempt (see
 * `assertRecentSignIn`).
 */

import { deleteRecipeLinks } from "../recipes/recipe-link-store";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { Auth, getAuth } from "firebase-admin/auth";
import { Storage, getStorage } from "firebase-admin/storage";
import {
  DeletionResult,
  runStep,
  probeResidualData,
  deleteRecipes,
  deleteMenus,
  deleteShoppingLists,
  deletePersonalTags,
  deletePersonalTagGroups,
  deleteTagOverridesLog,
  deleteParsingCorrections,
  deleteParseEvents,
  deleteCookSnaps,
  deleteActivityEvents,
  deleteDeepLinks,
  deleteIngredientSuggestions,
  deleteHouseholdAllergenShares,
  deleteRecipeSuggestions,
  deleteMfaRecoveryData,
  deleteGuestQuota,
  deleteFeatureRetentionFlags,
  deleteRetentionAnalytics,
  deleteNotificationEffectiveness,
  deleteWeeklyMenuPlans,
  deletePantryItems,
  deleteFamilyData,
  eraseUidFromHouseholdRows,
  deleteMessages,
  deleteChatGroupMemberships,
  removeFromSharedContent,
  scrubBlockHeldShares,
  deleteCommentsAndRatings,
  scrubRatingRecipeOwner,
  scrubCommentRecipeOwner,
  scrubCommentSharedWith,
  deleteCommentLikes,
  scrubRecipeMemberPermissions,
  scrubMemberRecipeCopies,
  eraseCopiedFrom,
  eraseOwnedRecipeInvitations,
  eraseRecipeInviteSeats,
  scrubCommentReactions,
  scrubMessageReactions,
  deleteUserReports,
  deleteModerationSystemEvents,
  deleteModerationRecord,
  deleteReportHistoryByReporter,
  deleteBlocks,
  deleteBlockMirrors,
  deleteFcmTokens,
  deleteNotificationPreferences,
  deleteNotifications,
  deleteNotificationAnalytics,
  deleteRealtimeMenus,
  deleteRealtimeResources,
  deleteUserPreferences,
  deleteConsentRecords,
  deleteUserSubcollections,
  deleteUserProfile,
  deletePublicProfile,
  deleteFeedback,
  deleteSocialRequests,
  deleteRecipeCookEvents,
  deleteScheduledNotifications,
  anonymizeReportedContentOwner,
  USER_MODERATION,
  userStoragePrefixes,
} from "./account-deletion-cascade";
import { applyErasureHold } from "../moderation/erasure-hold";
import { frozenEvidenceRetained } from "../moderation/freeze-report-evidence";
import { deleteAppealsByAppellant } from "../moderation/appeal-erasure";
import { cleanUserFromLearnedAliases } from "./cascade/learned-aliases";
import { handOverErasedOwnersHouseholdGroups } from "./cascade/group-handover";
import { scrubIngredientChangeRequestAuthors } from "./cascade/ingredient-change-requests";
import { eraseUidFromRecipeGrants } from "../family/household-recipe-access-store";
import { eraseUidFromRecipeShares } from "../family/household-recipe-share-store";
import { eraseUidFromHouseholdDishWishes } from "./cascade/household-dish-wishes";
import { deleteHouseholdAway } from "./cascade/household-away";
import { eraseUidFromOthersWeeklyMenus } from "./cascade/others-weekly-menu-plans";
import { eraseUidFromUsualWeeks } from "./cascade/usual-weeks";
import { eraseConversationIdentity } from "./cascade/conversation-identity";
import { eraseSeatedBy } from "./cascade/chat-group-seats";
import { collectFriendIds, eraseFriendships } from "./cascade/friendships";
import { Collections } from "../shared/collections";
import { reportOnDemandOutcome } from "./erasure-alert-log";
import { ERASURE_NOT_COVERED } from "./erasure-not-covered";
import { CallerAuth, isGuestCaller } from "../shared/caller-eligibility";
import { ERASURE_MARKER_WINDOW_MS } from "../social/hold-shares-on-block";
import {
  REPORTER_RETENTION_BASIS,
  REPORTS,
} from "../moderation/report-status";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";


/** Re-auth window: ID token `auth_time` must be within this many seconds. */
export const REAUTH_MAX_AGE_SECONDS = 5 * 60;

/** GDPR Art. 5(1)(e) — aligns with `cleanup-audit-logs.ts` expireAt TTL. */
const AUDIT_LOG_RETENTION_DAYS = 180;

export interface RequestAccountDeletionRequest {
  /** Free-text reason supplied by the user; surfaces in the audit log. */
  reason?: string;
}

export interface RequestAccountDeletionResponse {
  success: boolean;
  deletedCollections: string[];
  failedCollections: string[];
  errors: string[];
  auditLogId: string | null;
  /**
   * BUT-2046 follow-up: records lawfully KEPT under Art. 17(3), so the client
   * can give the person the Art. 12(4) notice before it logs them out.
   *
   * This list is a hand-written allowlist and the timestamp does not survive
   * the callable boundary as a `Timestamp`, so `holdUntil` is sent as an ISO
   * string. Adding a field to `DeletionResult` does NOT put it here — that gap
   * is the whole reason this field is written down rather than assumed.
   */
  retained: Array<{
    resourceType: string;
    legalBasis: string;
    holdUntil: string;
    provisional: boolean;
  }>;
}

/**
 * Hash an email with SHA-256 for audit storage. Mirrors the prior client
 * implementation (`CryptoUtils.sha256Hash`) so audit-log readers don't
 * need a schema change.
 */
async function sha256Hash(input: string): Promise<string> {
  const { createHash } = await import("crypto");
  return createHash("sha256").update(input).digest("hex");
}

export const requestAccountDeletion = onCall<RequestAccountDeletionRequest>(
  {
    memory: "512MiB",
    timeoutSeconds: 540,
    // CORS allowlist mirrors exportAuditLogs (BUT-770) — same app origins.
    cors: WEB_CALLABLE_ORIGINS,
    // BUT-760: user-facing account callable — App Check defense-in-depth.
    // Inert until App Check flipped to Enforce in console.
    enforceAppCheck: true,
  },
  async (request): Promise<RequestAccountDeletionResponse> => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign-in required.");
    }

    // A token minted before a guest upgraded still says anonymous until it
    // expires, so the exemption is confirmed against the Auth record.
    const linkedProviders = isGuestCaller(request.auth)
      ? (await getAuth().getUser(request.auth.uid)).providerData.length
      : 0;
    assertRecentSignIn(request.auth, Math.floor(Date.now() / 1000), linkedProviders);

    const uid = request.auth.uid;
    const email = request.auth.token.email ?? "";
    const db = getFirestore();
    const reason = await resolveDeletionReason(db, uid, request.data?.reason);

    const result = await runAccountDeletion(uid, email, reason);
    reportOnDemandOutcome(uid, result);
    return result;
  },
);

/**
 * Re-auth gate: token must be < 5 min old. The `auth_time` claim is a
 * unix-seconds timestamp set when the user last authenticated. A stale
 * session token means the user could have walked away from the device;
 * we don't permanently delete data without a fresh credential.
 *
 * BUT-920: a guest (anonymous sign-in) has no credential to re-enter, so the
 * gate would refuse its sign-out erasure for good once the token aged past the
 * window. It is skipped only for a guest token whose Auth record has no
 * linked provider ([linkedProviders] is that record's providerData length).
 */
export function assertRecentSignIn(
  auth: CallerAuth & { token?: { auth_time?: unknown } },
  nowSec: number,
  linkedProviders: number,
): void {
  if (isGuestCaller(auth) && linkedProviders === 0) return;
  const authTimeSec = auth.token?.auth_time;
  if (typeof authTimeSec !== "number") {
    throw new HttpsError(
      "unauthenticated",
      "Missing auth_time claim — re-authenticate.",
    );
  }
  if (nowSec - authTimeSec > REAUTH_MAX_AGE_SECONDS) {
    throw new HttpsError(
      "failed-precondition",
      "Recent sign-in required (re-authenticate within last 5 minutes).",
      { code: "requires-recent-login" },
    );
  }
}

/**
 * The reason the audit row records. BUT-950: "Radera nu" on the pending page
 * sends none, and the one the user gave when scheduling is on the request.
 */
export async function resolveDeletionReason(
  database: Firestore,
  uid: string,
  raw: unknown,
): Promise<string> {
  if (typeof raw === "string" && raw.length > 0) return raw;
  const pending = await database
    .collection(Collections.accountDeletionRequests)
    .doc(uid)
    .get();
  const stored = pending.get("reason");
  return typeof stored === "string" && stored.length > 0
    ? stored
    : "user_request";
}

/** Production entry point — wraps the cascade with the live Firestore. */
export async function runAccountDeletion(
  uid: string,
  email: string,
  reason: string,
): Promise<RequestAccountDeletionResponse> {
  return runAccountDeletionWithDeps(
    {
      db: getFirestore(),
      auth: getAuth(),
      storage: getStorage(),
    },
    uid,
    email,
    reason,
  );
}

export async function deleteAccountDeletionRequest(
  database: Firestore,
  uid: string,
): Promise<boolean> {
  await database
    .collection(Collections.accountDeletionRequests)
    .doc(uid)
    .delete();
  return true;
}

/** Dependency-injected core — exposed for tests. */
export interface DeletionDeps {
  db: Firestore;
  auth: Auth;
  storage: Storage;
}

export interface DeletionRunOptions {
  /**
   * BUT-2514: leave `account_deletion_requests/{uid}` standing. The scheduler
   * sets it and removes the request itself once the run is done, so a run that
   * dies halfway still has something to be retried from.
   */
  keepRequest?: boolean;
}

export async function runAccountDeletionWithDeps(
  deps: DeletionDeps,
  uid: string,
  email: string,
  reason: string,
  options: DeletionRunOptions = {},
): Promise<RequestAccountDeletionResponse> {
  const { db: database, auth, storage } = deps;
  logger.info("[requestAccountDeletion] starting", { uid_prefix: uid.slice(0, 6) });

  const result: DeletionResult = {
    deletedCollections: [],
    failedCollections: [],
    errors: [],
    retained: [],
  };

  // BUT-2169: first, so every `blocks` delete below fires a release that finds
  // it. The scrubs clear held entries naming this user, but a hold committed
  // after a scrub would otherwise be released by tier 1's own `blocks` delete
  // and put this user back on someone else's share. Not a `runStep`: it erases
  // nothing.
  //
  // Never deleted here, only by its TTL: a release that checked the account
  // before the Auth delete can still be working through its rows afterwards,
  // and only the marker stops it there. Kept after a failed Auth delete too,
  // because the scrubs have already cleared every held entry naming this user,
  // so no release has anything of theirs to bring back.
  const erasureMarker = database
    .collection(Collections.erasuresInProgress)
    .doc(uid);
  const markerStartedAtMs = Date.now();
  try {
    await erasureMarker.set({
      startedAtMs: markerStartedAtMs,
      expireAt: Timestamp.fromMillis(
        markerStartedAtMs + 2 * ERASURE_MARKER_WINDOW_MS,
      ),
    });
  } catch (err) {
    result.errors.push(
      `erasure_marker: ${err instanceof Error ? err.message : String(err)}`,
    );
    logger.error("[requestAccountDeletion] erasure marker write failed", { err });
  }

  // BUT-2046 follow-up: evaluate the legal hold BEFORE tier 1, because steps
  // inside it, the residual probe, and the `onUserDeleted` trigger afterwards
  // all need the answer — and an answer computed twice at two times is two
  // answers. It is EVALUATED once here and READ everywhere else; the daily
  // sweep recomputes only whether the case is still open, never the scope.
  //
  // A failure here is a failure of the erasure, not a silent "no hold":
  // `applyErasureHold` reports one through `ok`, which `runStep` records in
  // `failedCollections` exactly as it records a throw. Falling through to
  // `retained: []` would erase evidence the law says to keep, quietly.
  // NOT a collection name: `deletedCollections` is the ops-readable record of
  // what an erasure removed, and this step removes nothing — under a hold it
  // WRITES. A collection-shaped name there would put two answers about one
  // document in the same audit row, beside `retained` saying it was kept.
  await runStep("erasure_hold_evaluated", result, async () => {
    const outcome = await applyErasureHold(database, uid);
    // Assigned BEFORE the failure is reported: `ok: false` means the erasure is
    // incomplete, but `retained` is still the authoritative answer, and losing
    // it would let the steps below destroy what the hold decided to keep.
    result.retained = outcome.retained;
    return outcome.ok;
  });
  // BUT-2329: a copy a moderator froze stays whatever the erasure does, and
  // the person is owed the notice for it. Not a collection name, for the
  // reason given on the step above.
  await runStep("frozen_report_evidence_evaluated", result, async () => {
    const record = await frozenEvidenceRetained(database, uid);
    if (record) result.retained.push(record);
    return true;
  });
  // Scoped to the resource rather than to `retained` being non-empty — see the
  // note on `held` in `probeResidualData`, which must agree with this line.
  const held = result.retained.some(
    (r) => r.resourceType === USER_MODERATION,
  );

  // BUT-2169: BEFORE tier 1, because tier 1's `blocks` delete fires the
  // release in `holdSharesOnBlock`, and a held entry still naming this user
  // would put them back on someone else's share after the erasure.
  await runStep("shared_content_block_held", result, () =>
    scrubBlockHeldShares(database, uid),
  );
  // Hushållet: before tier 1 (`group-handover.ts`). Not a collection name,
  // for the reason given on `erasure_hold_evaluated`.
  await runStep("household_group_handover", result, () =>
    handOverErasedOwnersHouseholdGroups(database, uid, { auth }));

  // BUT-2605: after the handover, which moves some of the seats to the new
  // owner, and while the friend rows stand. Ships with its probe leg.
  await runStep("chat_group_seats", result, () =>
    eraseSeatedBy(database, uid),
  );

  // Before tier 1, whose recipe deletes would otherwise turn the invited
  // people's reading copies into recipes of their own (`onTrashItemDeleted`,
  // `syncPublicRecipe`). Ships with their probe legs.
  await runStep("recipe_invite_seats", result, () =>
    eraseRecipeInviteSeats(database, uid),
  );
  await runStep("recipe_invitations_owned", result, () =>
    eraseOwnedRecipeInvitations(database, uid),
  );
  await runStep("recipe_copied_from", result, () => eraseCopiedFrom(database, uid));

  // Tier 1 (parallel): own content + own writes on cross-user surfaces.
  const tier1: Array<[string, () => Promise<boolean>]> = [
    ["recipes", () => deleteRecipes(database, uid)],
    ["menus", () => deleteMenus(database, uid)],
    ["shopping_lists", () => deleteShoppingLists(database, uid)],
    ["personal_tags", () => deletePersonalTags(database, uid)],
    ["personal_tag_groups", () => deletePersonalTagGroups(database, uid)],
    ["tag_overrides_log", () => deleteTagOverridesLog(database, uid)],
    ["parsing_corrections", () => deleteParsingCorrections(database, uid)],
    // The import log. Ships with its probe leg; the TTL stays as the backstop.
    ["parse_events", () => deleteParseEvents(database, uid)],
    // Was only in `onUserDeleted`, which runs after the residual probe, so the
    // probe could not check it.
    ["learned_aliases", () => cleanUserFromLearnedAliases(database, uid)],
    // An admin's uid on ingredient proposals; the proposals stay. Ships with
    // its two probe legs.
    [
      "ingredient_change_requests",
      () => scrubIngredientChangeRequestAuthors(database, uid),
    ],
    ["cook_snaps", () => deleteCookSnaps(database, uid)],
    ["activity_events", () => deleteActivityEvents(database, uid)],
    // BUT-2463: the user's short links and their clicks. Ships with its probe leg.
    ["deep_links", () => deleteDeepLinks(database, uid)],
    // BUT-681: the open links to the user's recipes. Ships with its probe leg.
    ["recipe_links", () => deleteRecipeLinks(database, uid)],
    // BUT-2028: uid-keyed rows no erasure path reached. Ships with its probe
    // leg; may find zero rows until a client first writes one.
    [
      "ingredient_suggestions",
      () => deleteIngredientSuggestions(database, uid),
    ],
    // BUT-1693: a member's shared allergen list. Ships with its probe leg;
    // finds zero rows while the feature flag is off.
    [
      "household_allergen_shares",
      () => deleteHouseholdAllergenShares(database, uid),
    ],
    // P5-U27b: suggestions to shared recipes, both as suggester and as the
    // recipe's owner. Ships with its two probe legs.
    ["recipe_suggestions", () => deleteRecipeSuggestions(database, uid)],
    // P6-U09: the backup-code hashes and the per-account wrong-code counter,
    // both keyed by the uid. Ships with its two existence probe legs.
    ["mfa_recovery_data", () => deleteMfaRecoveryData(database, uid)],
    // BUT-920: a guest's AI-import count, keyed by the uid. Ships with its
    // existence probe leg.
    ["guest_quota", () => deleteGuestQuota(database, uid)],
    // BUT-1789: one behavioural row per active day, kept forever until now.
    ["feature_retention", () => deleteFeatureRetentionFlags(database, uid)],
    // BUT-1800: `analytics/retention/events` and `analytics/lapsed_users/events`.
    ["retention_analytics", () => deleteRetentionAnalytics(database, uid)],
    ["weekly_menu_plans", () => deleteWeeklyMenuPlans(database, uid)],
    ["pantry_items", () => deletePantryItems(database, uid)],
    ["family_data", () => deleteFamilyData(database, uid, auth)],
    ["household_dish_wishes", () => eraseUidFromHouseholdDishWishes(database, uid)],
    ["household_away", () => deleteHouseholdAway(database, uid)],
    // BUT-1838: chat-group membership. MUST exist alongside `messages`, which
    // deliberately skips any conversation carrying a `groupId` — this leg owns
    // both halves of a group membership so the two copies cannot disagree.
    ["chat_groups", () => deleteChatGroupMemberships(database, uid)],
    ["messages", () => deleteMessages(database, uid)],
    ["shared_content", () => removeFromSharedContent(database, uid)],
    ["comments_ratings", () => deleteCommentsAndRatings(database, uid)],
    // BUT-1917: the top-level `blocks` collection, both directions. No step
    // reached it before and no probe leg named it, so the gap was silent
    // rather than reported. Both now ship together, per the rule stated on
    // `probeResidualData`'s own list: a deleter without a probe is how an
    // erasure becomes silently incomplete.
    ["blocks", () => deleteBlocks(database, uid)],
    // An open case's report is KEPT with the reporter removed (Malin,
    // 2026-09-18), which is a retention the person is owed an Art. 12(4)
    // notice about — so it lands in `retained` beside the reported-side hold.
    [
      "reports",
      async () => {
        const outcome = await deleteUserReports(database, uid);
        if (outcome.keptOpen > 0) {
          result.retained.push({
            resourceType: REPORTS,
            legalBasis: REPORTER_RETENTION_BASIS,
            holdUntil: outcome.retainUntil,
            provisional: false,
          });
        }
        return outcome.ok;
      },
    ],
    // BUT-2353: the appeals this user filed, as reporter and as owner. A
    // legal hold does not keep them.
    [
      "moderation_appeals",
      async () => {
        await deleteAppealsByAppellant(database, uid);
        return true;
      },
    ],
    // BUT-2032: the moderation rows the report trigger writes into the admin
    // ops log. Beside `reports` because it is the same event seen from the
    // other side, and in the CASCADE rather than in `onUserDeleted` because the
    // residual probe runs before `auth.deleteUser` and the trigger after it.
    [
      "moderation_system_events",
      () => deleteModerationSystemEvents(database, uid, held),
    ],
    // BUT-2046: the strike record keyed on this uid, and the report rows
    // beneath it. The REPORTER half is a cross-user sweep and runs after tier 1.
    //
    // Under a hold the whole step is skipped and reported DONE, not failed —
    // the record is the evidence being kept, and `sweepErasureHolds` runs this
    // exact function once the hold lifts.
    // Under a hold the step is not registered at all, rather than registered
    // as a no-op success: pushing "user_moderation" into `deletedCollections`
    // would claim the record was deleted on the same audit row where
    // `retained` says it was kept.
    ...(held
      ? []
      : ([
          ["user_moderation", () => deleteModerationRecord(database, uid)],
          // BUT-2788: anonymize reports where this user was reported, unless a
          // legal hold stands (matches `probeOwnerKeyedDocs` 1:1).
          [
            "reports_content_owner",
            () => anonymizeReportedContentOwner(database, uid),
          ],
        ] as Array<[string, () => Promise<boolean>]>)),
    ["public_profile", () => deletePublicProfile(database, uid)],
    ["feedback", () => deleteFeedback(database, uid)],
    ["recipe_cook_events", () => deleteRecipeCookEvents(database, uid)],
    ["scheduled_notifications", () => deleteScheduledNotifications(database, uid)],
    ["fcm_tokens", () => deleteFcmTokens(database, uid)],
    [
      "notification_preferences",
      () => deleteNotificationPreferences(database, uid),
    ],
    ["notifications", () => deleteNotifications(database, uid)],
    ["notification_analytics", () => deleteNotificationAnalytics(database, uid)],
    // BUT-1956: `analytics/notifications/effectiveness`. NOT covered by the
    // line above — that one sweeps TOP-LEVEL `notification_*` collections,
    // and this is a subcollection under a fixed `analytics/` document.
    [
      "notification_effectiveness",
      () => deleteNotificationEffectiveness(database, uid),
    ],
    // BUT-1768: `realtime_menus` had no tier entry at all.
    ["realtime_menus", () => deleteRealtimeMenus(database, uid)],
    ["realtime_resources", () => deleteRealtimeResources(database, uid)],
    ["storage_files", () => deleteUserStorageFiles(storage, uid)],
  ];
  await Promise.all(tier1.map(([name, fn]) => runStep(name, result, fn)));

  // BUT-1917: the erased uid inside OTHER people's block mirrors. AFTER tier 1
  // rather than inside it, and that ordering is the whole point: `deleteBlocks`
  // runs in tier 1, an Admin-SDK delete fires `syncBlockMirror` exactly like a
  // client delete, and a rebuild that read `blocks` before those deletes
  // committed can land afterwards and put the uid straight back. Running beside
  // it made which write landed last a coin flip; running after makes this the
  // last word for everything tier 1 removed.
  //
  // It does not close the race — a trigger can still land after THIS step, and
  // nothing here can stop that. What closes it is the weekly reconciliation
  // (`runReconcileBlockMirrors`), which is why that pass is wired into the
  // maintenance chain rather than left as an unexported function.
  await runStep("block_mirrors", result, () =>
    deleteBlockMirrors(database, uid),
  );

  // BUT-2169: again after tier 1. A block written just before the erasure can
  // commit its hold after the first pass ran; this is the later word on it.
  await runStep("shared_content_block_held_after_tier1", result, () =>
    scrubBlockHeldShares(database, uid),
  );

  // BUT-2046: the erased uid as a REPORTER, on rows under OTHER people's
  // moderation records. After tier 1 for the same reason as the block mirrors
  // above — `onReportCreated` can write such a row while the cascade runs, so
  // this being last makes it the final word on everything tier 1 removed. It
  // does not close that race; nothing here can, and the rows carry a 180-day
  // TTL for exactly that reason.
  await runStep("report_history_as_reporter", result, () =>
    deleteReportHistoryByReporter(database, uid),
  );

  // BUT-2072: after tier 1, because `comments_ratings` there deletes this
  // user's ratings of their own recipes, which this query also matches.
  await runStep("rating_recipe_owner", result, () =>
    scrubRatingRecipeOwner(database, uid),
  );

  // BUT-2112: the same uid in other people's comments, and the user's own
  // comment likes. After tier 1 so every erasure sweep of another person's
  // rows runs in one place.
  await runStep("comment_recipe_owner", result, () =>
    scrubCommentRecipeOwner(database, uid),
  );
  await runStep("comment_shared_with", result, () =>
    scrubCommentSharedWith(database, uid),
  );
  await runStep("comment_likes", result, () =>
    deleteCommentLikes(database, uid),
  );
  // BUT-2115: the user's emoji reactions on other people's comments.
  await runStep("comment_reactions", result, () =>
    scrubCommentReactions(database, uid),
  );
  // BUT-2398: the same keys on chat messages.
  await runStep("message_reactions", result, () =>
    scrubMessageReactions(database, uid),
  );

  // BUT-2272: the uid as a member of other people's shared recipes.
  await runStep("recipe_member_permissions", result, () =>
    scrubRecipeMemberPermissions(database, uid),
  );
  // BUT-2651: and of the copies those recipes' members read.
  await runStep("member_recipe_copies", result, () =>
    scrubMemberRecipeCopies(database, uid),
  );

  // Hushållet del 3a: the user's own household recipe grants, and the uid as
  // a reader of everyone else's. Ships with its two probe legs.
  await runStep("household_recipe_grants", result, async () => {
    await eraseUidFromRecipeGrants(database, uid, new Date());
    return true;
  });

  // Hushållet del 3b: the user stops sharing their recipes (households'
  // `recipeSharerIds`, their share and index), and stops being a reader of
  // anyone else's share. Ships with its probe legs.
  await runStep("household_recipe_shares", result, async () => {
    await eraseUidFromRecipeShares(database, uid);
    return true;
  });

  // Hushållet del 4: the uid on the household list's rows, in its pantry and
  // on its meal boxes, in households the user is in and ones they left; the
  // rows stay. After
  // tier 1, whose `family_data` deletes a sole member's household with its
  // rows. Ships with its probe legs.
  await runStep("household_list_pantry", result, () =>
    eraseUidFromHouseholdRows(database, uid),
  );

  // BUT-2527: the uid in other people's own weekly menus: who eats, who is
  // away, who takes a lunchbox. Ships with its probe legs.
  await runStep("others_weekly_menu_plans", result, () =>
    eraseUidFromOthersWeeklyMenus(database, uid),
  );

  // BUT-2539: the uid in the usual weeks of households, left ones included,
  // and of other accounts. Ships with its probe legs.
  await runStep("usual_weeks", result, () =>
    eraseUidFromUsualWeeks(database, uid),
  );

  // BUT-2564: founder and preview sender on chats, left ones included. After
  // tier 1, whose `messages` step deletes the 1:1 chats. Ships with its probe
  // legs.
  await runStep("conversation_identity", result, () =>
    eraseConversationIdentity(database, uid),
  );

  // BUT-2661: the user in their friends' lists. After every step that reads a
  // friendship, before tier 2 deletes the user's own list. If a seat above
  // could not be rewritten the friendships stay, since without them the child
  // check would take a child out of a chat they may be in. Whatever is left
  // here `onUserDeleted` tries again, from the user's own list.
  let friendIds: string[] | null = null;
  await runStep("friendships", result, async () => {
    friendIds = await collectFriendIds(database, uid);
    if (result.failedCollections.includes("chat_group_seats")) return false;
    return (await eraseFriendships(database, uid, friendIds)).complete;
  });
  const keep = result.failedCollections.includes("friendships")
    ? ["friends"]
    : [];

  // BUT-2788: after `friendships`, because `collectFriendIds` reads
  // `social_requests` to locate one-sided friend rows. If `friendships` failed,
  // leave requests standing so `onUserDeleted` can retry friend discovery.
  await runStep("social_requests", result, async () => {
    if (result.failedCollections.includes("friendships")) return false;
    return deleteSocialRequests(database, uid);
  });

  // Tier 2 (parallel after T1): subcollections under users/{uid}.
  const tier2: Array<[string, () => Promise<boolean>]> = [
    ["preferences", () => deleteUserPreferences(database, uid)],
    ["consent_records", () => deleteConsentRecords(database, uid)],
    ["user_subcollections", () => deleteUserSubcollections(database, uid, keep)],
  ];
  // BUT-950: a pending request holds the user's own free-text reason.
  if (options.keepRequest !== true) {
    tier2.push([
      "account_deletion_request",
      () => deleteAccountDeletionRequest(database, uid),
    ]);
  }
  await Promise.all(tier2.map(([name, fn]) => runStep(name, result, fn)));

  // Tier 3: the user root doc itself. Sequential to T2 — subcollections
  // first, root last, so a partial T2 failure doesn't leave the root doc
  // orphaned with subcoll data.
  await runStep("profile", result, () => deleteUserProfile(database, uid));

  // Probe — check residual data BEFORE auth delete so the audit log
  // reflects the cascade outcome (auth-delete failure is recorded separately).
  await probeResidualData(database, uid, result, friendIds);

  // Final step: auth deletion. This fires `onUserDeleted` which owns
  // cross-user cleanup (social_requests, friendships left standing above,
  // public_profile, presence rows, notification queues, legacy sharedWith
  // arrays, content guard subcollections, sharedBy tombstone, report
  // anonymization). The trigger runs out-of-band and may complete after
  // this callable returns — that's intentional, the callable doesn't
  // block on cross-user cleanup.
  let authDeleted = true;
  try {
    await auth.deleteUser(uid);
  } catch (err) {
    authDeleted = false;
    result.failedCollections.push("auth_deletion");
    result.errors.push(
      `auth_deletion: ${err instanceof Error ? err.message : String(err)}`,
    );
    logger.error("[requestAccountDeletion] auth.deleteUser failed", { err });
  }

  // Audit log — written under deletion_audit_logs (distinct from generic
  // audit_logs) preserving the schema readable by GDPR-export tooling.
  let auditLogId: string | null = null;
  try {
    auditLogId = await writeDeletionAuditLog(database, uid, email, reason, result);
  } catch (err) {
    logger.error("[requestAccountDeletion] audit-log write failed", { err });
    result.errors.push(
      `audit_log: ${err instanceof Error ? err.message : String(err)}`,
    );
  }

  const success = authDeleted && result.failedCollections.length === 0;
  logger.info("[requestAccountDeletion] completed", {
    uid_prefix: uid.slice(0, 6),
    success,
    deletedCount: result.deletedCollections.length,
    failedCount: result.failedCollections.length,
  });

  return {
    success,
    deletedCollections: result.deletedCollections,
    failedCollections: result.failedCollections,
    errors: result.errors,
    auditLogId,
    retained: result.retained.map((r) => ({
      resourceType: r.resourceType,
      legalBasis: r.legalBasis,
      holdUntil: r.holdUntil.toDate().toISOString(),
      provisional: r.provisional,
    })),
  };
}

/**
 * Delete the user's Storage prefix. Best-effort: a Storage failure is
 * recorded but doesn't abort the cascade. The bucket may have many files
 * (recipe photos, cook-snap images) — `deleteFiles` does the recursive
 * walk for us.
 */
export async function deleteUserStorageFiles(
  storage: Storage,
  uid: string,
): Promise<boolean> {
  // Sequential, users/ first: an in-flight quarantine copy needs its source,
  // so a copy that lands meanwhile is caught by the quarantine pass after it.
  let prefixes: string[];
  try {
    prefixes = userStoragePrefixes(uid);
  } catch (err) {
    logger.error("[requestAccountDeletion] storage delete failed", {
      errCode: (err as { code?: unknown } | null)?.code ?? null,
    });
    return false;
  }
  let ok = true;
  for (const prefix of prefixes) {
    try {
      await storage.bucket().deleteFiles({ prefix });
    } catch (err) {
      ok = false;
      // A Storage error can repeat an object name, which carries the uid.
      logger.error("[requestAccountDeletion] storage delete failed", {
        errCode: (err as { code?: unknown } | null)?.code ?? null,
      });
    }
  }
  return ok;
}

/**
 * Write the deletion-audit row. Same schema as the prior client-side
 * `_createDeletionAuditLog` so any GDPR-export dashboards reading
 * `deletion_audit_logs` continue to work.
 */
export async function writeDeletionAuditLog(
  database: Firestore,
  uid: string,
  email: string,
  reason: string,
  result: DeletionResult,
): Promise<string> {
  // BUT-920: a guest has no address; its row says so rather than carry the
  // hash of an empty string every guest would share.
  const emailHash = email ? await sha256Hash(email) : null;
  const expireAt = Timestamp.fromDate(
    new Date(Date.now() + AUDIT_LOG_RETENTION_DAYS * 24 * 60 * 60 * 1000),
  );
  const docRef = await database.collection("deletion_audit_logs").add({
    userId: uid,
    emailHash,
    reason,
    deletedCollections: result.deletedCollections,
    failedCollections: result.failedCollections,
    deletionTimestamp: FieldValue.serverTimestamp(),
    expireAt,
    // Unchanged, and deliberately so: `gdprCompliant` is driven by
    // `failedCollections` ALONE. A lawful hold is recorded beside it, never
    // inside it — an Art. 17(3) exception is a compliant outcome, and folding
    // it into this flag would report a correct erasure as a broken one with
    // nothing able to clear the record.
    gdprCompliant: result.failedCollections.length === 0,
    notCovered: [...ERASURE_NOT_COVERED],
    retained: result.retained.map((r) => ({
      resourceType: r.resourceType,
      legalBasis: r.legalBasis,
      holdUntil: r.holdUntil,
      // The ops row should be able to tell a decided hold from an undecidable
      // one; `erasure_holds/{uid}` and the `cascade_retain` row both record it,
      // and a reader who has only this row should not have to go looking.
      //
      // This is the SECOND hand-written projection of `RetainedRecord`, and the
      // warning on the response allowlist is as true here: a field added to
      // that type reaches the client through one of these and the operator
      // through the other, and neither by itself.
      provisional: r.provisional,
    })),
  });
  return docRef.id;
}
