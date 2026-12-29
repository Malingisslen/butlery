/**
 * BUT-2490: a group admin saves the group's fixed days ("fasta dagar"),
 * stored as `chat_groups/{groupId}.fixedDays`.
 *
 * A callable rather than a client write, like every other write to a chat
 * group: `firestore.rules` refuses the field from every client, and the cells
 * are checked here (`recurring-day-rules.ts`). The cells name no person: no
 * author, no uid, no timestamp.
 *
 * A request with `fixedDays` stores the map and deletes the v1 list in the
 * same update. A request with `rules` (an app from before `fixedDays`) is
 * checked and stored as before, in the v1 field only.
 *
 * The caller must be in the group's STORED `adminIds` (and `memberIds`). A
 * missing group, a non-member, a member and an admin of another group all get
 * the same `permission-denied`, so the call answers nothing about a group the
 * caller is not admin of.
 *
 * Region: inherits europe-west1 via `setGlobalOptions` in index.ts.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import { WEB_CALLABLE_ORIGINS } from "../shared/web-origins";
import { logger } from "firebase-functions/logger";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { enforceRateLimit } from "../middleware/rate_limiter";
import { isValidDocId } from "../shared/valid-doc-id";
import { checkFixedDays, checkRecurringDayRules } from "./recurring-day-rules";

export interface SetGroupRecurringDayRulesRequest {
  groupId: string;
  fixedDays?: unknown;
  rules?: unknown[];
}

export type SetGroupRecurringDayRulesResponse = Record<string, never>;

export interface SetGroupRecurringDayRulesDeps {
  /** Spends the caller's `setGroupRecurringDayRules` bucket; throws when empty. */
  rateLimit: (uid: string) => Promise<void>;
}

export const FIXED_DAYS_FIELD = "fixedDays";

export const RECURRING_DAY_RULES_FIELD = "recurringDayRules";

export const setGroupRecurringDayRules =
  onCall<SetGroupRecurringDayRulesRequest>(
    { cors: WEB_CALLABLE_ORIGINS, enforceAppCheck: true },
    async (request): Promise<SetGroupRecurringDayRulesResponse> =>
      setGroupRecurringDayRulesWithDeps(
        getFirestore(),
        request.auth?.uid,
        request.data,
        {
          // `enforceRateLimit`, not `withRateLimit`: the latter also spends the
          // global LLM budget, and this call costs no model spend (ADR-0013).
          rateLimit: (uid) => enforceRateLimit(uid, "setGroupRecurringDayRules"),
        },
      ),
  );

function stringIds(value: unknown): string[] {
  return Array.isArray(value) ? value.filter(isValidDocId) : [];
}

/** The fields to update, and how many cells or rows they hold. */
function checkedUpdate(
  request: Partial<Record<string, unknown>>,
): { update: Record<string, unknown>; count: number } {
  if (request.fixedDays !== undefined) {
    if (request.rules !== undefined) {
      throw new HttpsError("invalid-argument", "Invalid rules.", {
        reason: "both fixedDays and rules",
      });
    }
    const checked = checkFixedDays(request.fixedDays, { group: true });
    if (!checked.ok) {
      throw new HttpsError("invalid-argument", "Invalid rules.", {
        reason: checked.problem,
      });
    }
    return {
      update: {
        [FIXED_DAYS_FIELD]: checked.cells,
        [RECURRING_DAY_RULES_FIELD]: FieldValue.delete(),
      },
      count: Object.keys(checked.cells).length,
    };
  }
  const checked = checkRecurringDayRules(request.rules);
  if (!checked.ok) {
    throw new HttpsError("invalid-argument", "Invalid rules.", {
      reason: checked.problem,
    });
  }
  return {
    update: { [RECURRING_DAY_RULES_FIELD]: checked.rows },
    count: checked.rows.length,
  };
}

/** Dependency-injected core, exposed for tests with a fake Firestore. */
export async function setGroupRecurringDayRulesWithDeps(
  db: Firestore,
  callerUid: string | undefined,
  data: unknown,
  deps: SetGroupRecurringDayRulesDeps,
): Promise<SetGroupRecurringDayRulesResponse> {
  if (!callerUid) {
    throw new HttpsError("unauthenticated", "Sign-in required.");
  }
  await deps.rateLimit(callerUid);

  const request = (data ?? {}) as Partial<Record<string, unknown>>;
  const groupId = request.groupId;
  if (!isValidDocId(groupId)) {
    throw new HttpsError("invalid-argument", "groupId is required.");
  }
  const { update, count } = checkedUpdate(request);

  const groupRef = db.collection(Collections.chatGroups).doc(groupId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(groupRef);
    const group = snap.exists ? (snap.data() ?? {}) : {};
    if (
      !snap.exists ||
      !stringIds(group.memberIds).includes(callerUid) ||
      !stringIds(group.adminIds).includes(callerUid)
    ) {
      throw new HttpsError("permission-denied", "Not allowed.");
    }
    tx.update(groupRef, update);
  });

  // Counts only, never a cell's key, text or `need`.
  logger.info("[setGroupRecurringDayRules] saved", {
    groupId,
    ruleCount: count,
  });
  return {};
}
