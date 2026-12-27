/**
 * One-time clean-up (BUT-2724): allergies and diets stored on an adult's
 * diner profile rest on the host's consent, which nobody can give for another
 * adult. Malin decided 2026-12-27 that they are deleted, the consent record
 * with them. `firestore.rules` refuses new ones.
 *
 * `onDinerProfileUpdated` then takes the reasons out of the weeks. Dry run
 * unless `apply`; returns numbers only.
 */

import { FieldValue, Firestore } from "firebase-admin/firestore";
import { Collections } from "../shared/collections";

const holdsConsentData = (data: FirebaseFirestore.DocumentData | undefined): boolean =>
  data?.ageBand === "adult" &&
  ("allergenPreferences" in data || "guardianConsent" in data);

export interface StripReport {
  adults: number;
  withAllergenField: number;
  found: number;
  stripped: number;
}

export async function stripAdultDinerHealthData(
  db: Firestore,
  { apply }: { apply: boolean },
): Promise<StripReport> {
  const adults = await db.collection(Collections.dinerProfiles)
    .where("ageBand", "==", "adult").get();
  const found = adults.docs.filter((doc) => holdsConsentData(doc.data()));
  const report: StripReport = {
    adults: adults.size,
    withAllergenField: found.filter((d) => "allergenPreferences" in d.data()).length,
    found: found.length,
    stripped: 0,
  };
  if (!apply) return report;
  for (const doc of found) {
    // Read again: the household may just have made the profile a child's.
    const stripped = await db.runTransaction(async (tx) => {
      const now = await tx.get(doc.ref);
      if (!holdsConsentData(now.data())) return false;
      tx.update(doc.ref, {
        allergenPreferences: FieldValue.delete(),
        guardianConsent: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (stripped) report.stripped++;
  }
  return report;
}
