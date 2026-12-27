/**
 * BUT-2539: account deletion for the usual weeks that name the user as someone
 * who is away: households they are in or have left, and other people's
 * accounts. `usualWeeks.people` lists everyone the weeks name, since Firestore
 * cannot search the lists inside them.
 *
 * Runs after tier 1, which takes the user out of the households they are in.
 */

import {
  Firestore,
  Query,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { logger } from "firebase-functions/logger";
import { eraseFromUsualWeeks } from "../../family/usual-weeks-scrub";
import { Collections } from "../../shared/collections";
import { logLegFailure } from "./core";

/** Other people choose how many documents name this user, so a leg declines above it. */
export const MAX_USUAL_WEEKS_DOCS = 2000;

const PEOPLE = "usualWeeks.people";

interface Leg {
  label: string;
  query: Query;
  /** Which of the query's documents hold the app's `usualWeeks`. */
  keep: (doc: QueryDocumentSnapshot) => boolean;
}

/** True for `users/{uid}/settings/preferences`. */
export function isPreferencesPath(path: string): boolean {
  const parts = path.split("/");
  return parts.length === 4 && parts[0] === "users" &&
    parts[2] === "settings" && parts[3] === "preferences";
}

function legsOf(db: Firestore, uid: string): Leg[] {
  return [
    {
      label: "usual_weeks households",
      query: db.collection(Collections.households)
        .where(PEOPLE, "array-contains", uid),
      keep: () => true,
    },
    {
      label: "usual_weeks accounts",
      query: db.collectionGroup("settings").where(PEOPLE, "array-contains", uid),
      keep: (doc) => isPreferencesPath(doc.ref.path),
    },
  ];
}

export async function eraseUidFromUsualWeeks(
  db: Firestore,
  uid: string,
): Promise<boolean> {
  let ok = true;
  for (const leg of legsOf(db, uid)) {
    try {
      const snap = await leg.query.limit(MAX_USUAL_WEEKS_DOCS + 1).get();
      if (snap.size > MAX_USUAL_WEEKS_DOCS) {
        ok = false;
        logger.error("[deletion-cascade] implausible count; not sweeping", {
          uid_prefix: uid.slice(0, 6),
          leg: leg.label,
          rows: snap.size,
        });
        continue;
      }
      for (const doc of snap.docs.filter(leg.keep)) {
        try {
          await eraseFromUsualWeeks(db, doc.ref, uid);
        } catch (err) {
          ok = false;
          logLegFailure(leg.label, uid, err);
        }
      }
    } catch (err) {
      ok = false;
      logLegFailure(`${leg.label} query`, uid, err);
    }
  }
  return ok;
}

/**
 * Residual probe over the same queries. A failed one counts as one, so a
 * missing index reads as residue rather than an all-clear.
 */
export async function probeUsualWeeks(db: Firestore, uid: string): Promise<number> {
  let residual = 0;
  for (const leg of legsOf(db, uid)) {
    try {
      const snap = await leg.query.limit(MAX_USUAL_WEEKS_DOCS + 1).get();
      const count = snap.docs.filter(leg.keep).length;
      if (count === 0) continue;
      residual += count;
      logger.warn("[deletion-cascade] residual usual weeks", {
        uid_prefix: uid.slice(0, 6),
        leg: leg.label,
        count,
      });
    } catch (err) {
      residual += 1;
      logLegFailure(`probe ${leg.label}`, uid, err);
    }
  }
  return residual;
}
