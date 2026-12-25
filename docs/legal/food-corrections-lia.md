# LIA: unknown foods and corrections without a name

**Legitimate interest assessment (GDPR Art. 6(1)(f)) and DPIA screening (Art. 35)**

- **Processing:** the server counts the names of foods the app does not recognise in people's recipes,
  and the app sends what someone corrects about a single food. BUT-2483, N-61, N-62, N-64.
- **Controller:** Butlery (Malin Gisslén, sole founder).
- **Drafted:** 2026-12-25, by engineering. A starting point for review, not legal advice.
- **Status: approved by Malin 2026-12-25** (decision card "Ja, godkänn och slå på"). She approved the
  policy text in both languages the same day (decision card "Ja, publicera texten").

## 1. The data

| Data | Where | Who can read it |
|---|---|---|
| A food's name, a count, the first and last day | `analytics/ingredients/unmatched` | An admin |
| A food's name, the correction, a count, the first and last day | `analytics/ingredients/food_corrections` | An admin |
| How many corrections an account sent and when the latest came | `system_rate_limits` | The server; an admin |

No name, user id, recipe or raw recipe line is stored with a correction. The lists are close to
anonymous but are treated here as personal data, because of the residual risks in section 4.

## 2. Purpose: is the interest legitimate?

Teaching the app more foods, and correcting wrong allergen labels and nutrition values, for everyone who
uses it. The interest is Butlery's and every user's: a wrong allergen label is a safety question.

## 3. Necessity: is this the least that does it?

- Only the food's name is sent, never the line it stood on, the recipe or the person's allergies.
- A correction of an allergen or diet is sent only when one single line in the recipe explains what the
  app had said. When it is unclear which food was meant, nothing is sent.
- Halal and kosher are never sent, since a correction of them can hint at a religion.
- Names that look like personal data are not stored, nor names with anything but letters, digits and a
  few marks.
- The device keeps hashes of what it has sent, so that the same tap does not count twice. They go at an
  explicit sign-out.
- With no connection the correction is dropped. No queue of them is kept.

## 4. Balancing: do the person's interests weigh more?

| Question | Assessment |
|---|---|
| Special categories (Art. 9) | A correction "contains gluten" says what a food holds, not what the person avoids. Nothing stored joins it to a person. While it is on its way the server knows the account. The function does not log the content; going over the limit logs a hashed user id, and Google Cloud logs the call as it does every call |
| Residual risk: time | The abuse counter holds the time of an account's latest correction and a new name holds the day it first came. An admin with both, on a day with a single sender, can work out who sent it. The names are foods, the counter goes after about 90 days |
| Residual risk: free text | A name typed by a person can hold a person's name ("mormor Karins sylt"). The filters stop e-mail addresses, phone numbers and the like, not every name |
| Expectation | The policy describes it in plain words, and the setting stands with allergens and diets |
| Children and guests | Not collected from guests or from anyone under 18; the server decides, not the app |
| Effect on the person | No decision, no profile, no message |
| How long | About a year after a food or correction last came in |

**Proposed outcome:** the interest is not overridden, given the missing identity, the switch and the
exclusions. Remaining risk: the two residual risks above.

## 5. Objection (Art. 21)

"Skicka rättelser utan namn" in Mer → Allergener & kost → Visning, on from the start. It stops both the
corrections and the counting of unknown names, and the server reads it. What has already come in cannot be
taken out, since nothing says whose it was; the policy says so (Art. 11).

## 6. DPIA screening (Art. 35)

No profiling or decision, no monitoring of a public place, no children, and special categories only at the
distance described above. **Proposed conclusion:** a full DPIA is not required.

## 7. Sign-off

- **Reviewed and agreed:** Malin, 2026-12-25.

## 8. Linked

- Policy: `assets/legal/privacy_policy_sv.md` and `_en.md`, sections 3.2, 4 and 8, version 1.83.
- Art. 30 record: [`../security/unmatched-ingredients-retention.md`](../security/unmatched-ingredients-retention.md)
- Code: `functions/src/analytics/food-corrections.ts`, `functions/src/analytics/food-correction-gate.ts`,
  `lib/services/tagging/food_correction_sender.dart`
