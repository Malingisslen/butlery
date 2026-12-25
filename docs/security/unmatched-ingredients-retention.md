# Unknown foods and corrections without a name — Art. 30 Record

GDPR Article 30 record for `analytics/ingredients/unmatched/{name}` (core-flow step 10F) and
`analytics/ingredients/food_corrections/{hash}` (BUT-2483). Companion to
`account-subcollections-retention.md`.

| | |
|---|---|
| **Purpose** | Show an admin which foods the app does not know and what people correct about foods, so the ingredient list and nutrition choices can be put right. |
| **Lawful basis** | Legitimate interest, Art. 6(1)(f). Assessment: [`../legal/food-corrections-lia.md`](../legal/food-corrections-lia.md). |
| **Data** | `unmatched`: the normalised name as document id, `name`, `count`, `firstSeenDay`, `lastSeenDay`, written by `trackUnmatchedIngredients`. `food_corrections`: `name`, `kind`, `target`, `direction` (allergen and diet only), `count`, `firstSeenDay`, `lastSeenDay`, written by `submitFoodCorrection`. The parent `analytics/ingredients` holds counters only. Names that look like personal data (`looksPersonal`) are never stored. No field names an account or a recipe. |
| **Collected from** | Adults with an account that have left "Skicka rättelser utan namn" on (`users/{uid}/settings/preferences.shareFoodCorrections`, missing is on), and only while `system/config.foodCorrectionsEnabled` is `true` (missing is off). `food-correction-gate.ts` decides both collections. |
| **Access** | Admin read only (`match /analytics/{document=**}` in `firestore.rules`); only the server writes. The admin list shows a correction from three submissions. |
| **Deleted** | By `pruneUnmatchedIngredients` and `pruneFoodCorrections`, run from the weekly `cleanupOldSystemEvents` job: what has not come in for 365 days, whatever its count. An admin who has dealt with a correction removes it earlier (`resolveFoodCorrection`). |
| **Abuse counter** | `system_rate_limits` holds how many corrections an account sent and when the latest came, never their content; 90 days, and erased with the account. |
| **Account deletion and Art. 15** | No cascade step and no export section: nothing in the two lists is keyed to an account. A person's contribution to a `count` cannot be taken back. |
