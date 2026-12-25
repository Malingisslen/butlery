# LIA: the count of saved copies ("Sparat av 3")

**Legitimate interest assessment (GDPR Art. 6(1)(f)) and DPIA screening (Art. 35)**

- **Processing:** when someone presses "Spara" on a recipe shown on another person's profile, that
  person can see how many have saved it. BUT-2525.
- **Controller:** Butlery (Malin Gisslén, sole founder).
- **Drafted:** 2026-12-25, by engineering. A starting point for review, not legal advice.
- **Status: approved by Malin 2026-12-25** ("Ja", in the project thread, to the question whether she
  approves this assessment). She approved the plan and the Swedish policy text on 2026-12-24 and the
  English policy text and three clarifications in both languages on 2026-12-25.

## 1. The data

| Data | Where | Who can read it |
|---|---|---|
| `copiedFromRecipeId`: which public recipe the copy was saved from | The saver's own recipe, beside `copiedFromUserId` | The saver; a household member the recipe is opened to through the household; an admin |
| The number per recipe | `users/{owner}/public_recipe_stats/saves` | The owner of the recipe |

Both are ordinary personal data. The number is not anonymous: at 1 or 2 the owner may work out who it is.
`copiedFromUserId` is a separate processing with its own basis (contract, "Från Anna").

## 2. Purpose: is the interest legitimate?

Someone who shows a recipe to others should be able to know that it is used. The interest is the
owner's, and Butlery's in people wanting to show recipes. It is present and specific.

## 3. Necessity: is this the least that does it?

- The server counts from the copies and stores a number. No list of savers is stored with the owner.
- The copy needs the recipe's id, or the same person's other recipes could not be told apart.
- Only "Spara" from the public recipe counts. A copy received through "Dela en kopia" or an invitation
  does not, since there "1" would say exactly who.
- There is no notice when someone saves.
- The number is not used for ranking, moderation or safety.

## 4. Balancing: do the saver's interests weigh more?

| Question | Assessment |
|---|---|
| What the owner learns | That someone saved the recipe. No name and no time is shown; an owner who looks often can see that the number has gone up |
| The case "1" | In a small circle the owner may guess right. What is revealed is that a person saved a recipe the owner chose to show. The policy says this to the saver in plain words. A floor (showing nothing below, say, 3) would remove the guess and most of the feature in a small circle; the plan Malin approved on 2026-12-24 shows the number from 1 and names the guess as its weakest point |
| Savers under 18 | Teenagers with an account can save and are counted as anyone else. Nothing tells the owner that a saver is under 18. A teenager cannot be the one who sees a number, since under-18s cannot show recipes. Recital 38 asks for extra care: hence no name, no notice and no contact between the two through this feature. Children without an account are not in it |
| Expectation | Counts of saves are common, and the policy describes this one |
| What a recipe can say | A saved recipe can hint at a diet or belief. The owner sees it only as a number on a recipe of their own |
| Effect on the saver | No decision, no profile, no message |
| How long | The number goes when the recipe stops being shown or the owner's account is erased. The id goes with the copy, with the saver's account, and when the owner's account is erased |

**Proposed outcome:** the interest is not overridden, given the policy text, the missing names and the
right to object. Remaining risk: a correct guess at a low number.

## 5. Objection (Art. 21)

The saver emails integritet@butlery.se. There is no switch in the app and no tool; it is done by hand
by an admin:

1. In `users/{saver}/recipes`, remove the field `copiedFromRecipeId` from every recipe that has it.
   Leave `copiedFromUserId`. The recipe trigger counts again by itself.
2. In `users/{saver}/trash`, remove `payload.copiedFromRecipeId`, or a restored recipe is counted again.

**Limit:** this covers the copies that exist then. The app stores the id again the next time the person
saves from a profile, and the policy tells the saver that they are then counted again. If someone objects
to being counted at all, steps 1 and 2 have to be repeated, or a stored choice that stops the id from
being written has to be built.

## 6. DPIA screening (Art. 35)

No profiling or decision, no special categories processed as such, no monitoring of a public place, and
one low-impact number per recipe. Teenagers can be among the savers, which is one criterion of the nine
in WP248; engineering found no second one. **Conclusion:** a full DPIA is not required.

## 7. Sign-off

- **Reviewed and agreed:** Malin, 2026-12-25.

## 8. Linked

- Policy: `assets/legal/privacy_policy_sv.md` and `_en.md`, sections 4, 5.1 and 8, version 1.82.
- Art. 30 record: [`../security/account-subcollections-retention.md`](../security/account-subcollections-retention.md)
- Code: `functions/src/recipes/public-recipe-saves.ts`
- Decision: "The feed row for a published recipe, and "Sparat av"" in `docs/architecture/ACCEPTED_DEVIATIONS.md`
