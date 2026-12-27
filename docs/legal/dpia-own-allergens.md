# DPIA: The user's own allergies and diet (BUT-2569)

**Data Protection Impact Assessment (GDPR Article 35).** Sharing the list with the household is
assessed in [`dpia-household-allergen-sharing.md`](dpia-household-allergen-sharing.md).

> **Approved by Malin Gisslén (controller) 2026-12-21.** Drafted by engineering, not legal advice.

## 1. Description of the processing

| Data | Where | Who reads |
|---|---|---|
| Chosen allergens and diets, display choices, `consentVersion`, `consentGrantedAt` | `users/{uid}/settings/preferences.allergenPreferences`, and the phone's profile cache | The user only (`firestore.rules`: owner) |
| `consent_granted` / `consent_revoked` with the version, no list | `audit_logs`, `resourceType` `own_allergen_preferences` | Admin; the user through the data export |

The list adapts recipe marks, the weekly menu and the shopping list. An allergy is health data, and
some diets can reveal health or belief (Art. 9(1)).

## 2. Legal basis and necessity

- **Art. 6(1)(a) and explicit consent, Art. 9(2)(a).** Asked before the first choice, in onboarding,
  on the settings page, and when the user says yes to keeping an allergy named in the week's wish.
  That question says it is about the user's own allergies, not a child's or a guest's (Malin
  2026-12-27). "Inte nu" stores nothing and the app works without the list.
- The question names what is stored, why, who sees it, that a no costs nothing and where the yes
  is taken back.
- No allergen or diet, and no count of them, goes to analytics. The event that counted recipes
  hidden by allergies and the allergen count on the onboarding event were removed with this change.
  One tally is kept beside that: how many times per day the app asked whether it understood an
  allergy or diet in the week's wish, and how many answers were yes or no (Malin 2026-12-27). It is
  counted only with consent to analytics, read by the app and by the server, and holds no user id,
  allergen, diet, text or week.
- Storage: until the user removes the choices or deletes the account. The list and the consent
  record are in the same map, exported and erased together.
- An account holder is at least 15 ([ADR-0001](../org/adr/ADR-0001-minimum-age-floor.md)) and
  consents for themselves, as in the sharing DPIA.

## 3. Risks and mitigations

- **R1. An allergy is ignored because the user withdrew or the list could not be read.** The app
  says before removal that nothing is adapted any more. A list that could not be read is shown as
  unread and cannot be saved over.
- **R2. The household believes the user has no allergies.** Withdrawal deletes the household shares
  before the list, so the household's common-allergen floor applies again.
- **R3. A list saved before this change has no consent.** It reads as nothing chosen and adapts
  nothing until its owner chooses again and answers the question. Accepted because the app has no
  users before the test group (Malin 2026-12-21).
- **R4. The choice left on a week's dish.** A dish in the user's own week can carry which allergy or
  diet made the app pick an alternative. It stays after a withdrawal until the week is deleted; the
  policy says so. **Residual, accepted by the controller.**
- **R5. The consent is enforced in the app, not in `firestore.rules`.** Only the owner can write or
  read the document, so a hand-written client can only skip its owner's own question.
- **R6. The tally shows who was asked about an allergy.** The day document holds totals only. The
  callable has a neutral name and its log lines name neither the caller nor the answer. Its daily
  cap per account is held in the server's memory and never stored, since a stored one would show who
  answered on a day with one question. The admin view shows sums under 5 as "<5". **Residual:** the
  platform's request log holds the IP address and the time of the call, as for every call, but not
  the account or the answer. Someone with access to the whole project could, on a day with one
  question, put that row beside the day's totals. No user and no admin view can.

## 4. Decisions

- Malin 2026-12-21, "Ja, bygg allt i rekommendationen": consent, withdrawal, emptying reset, no
  allergy statistics and the policy rows are built before the test group.
- Malin 2026-12-21, "Ja, godkänn alla tre": the consent question, the policy rows and this
  assessment.
- Malin 2026-12-27, "Ja, räkna och publicera texten": the daily tally of the allergy question's
  answers and its policy sentence. It changes "no allergy statistics" above for this tally only.
