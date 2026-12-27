# BUT-2724: only children may have allergies in a diner profile

Malin 2026-12-27, cards in the thread "Rätta samtycket för vuxna utan konto":
- "Hur ska allergier fungera för en vuxen utan eget konto?" -> "Bara barn kan ha allergier i matprofil" (Vuxna i hushållet delar från eget konto. Gästers behov skrivs på maten, utan namn. Redan sparade allergier hos vuxna matgäster raderas.)
- "Godkänn ny policytext om bara barn får ha allergier i matprofil?" -> "Ja, publicera texten"

## Why
A host cannot give explicit consent for another adult's health data (GDPR art. 4.11, 9.2 a). Today
`dinerConsentValid` (firestore.rules) and `_assertConsentCompliant` only ask that a consent exists.
Goal: no path, app or raw client, can store allergies or diets on an adult's profile.

## Steps
1. **Rules**: `dinerConsentValid` refuses allergen or diet data when `ageBand == 'adult'`. Only `toddler`,
   `child`, `teen` may carry it (allowlist, so an unknown band is refused too). No extra document read.
2. **Repository**: `_assertConsentCompliant` throws for an adult with allergen data (create, update, createBatch).
3. **ViewModel**: `saveFamilyMember` throws for an adult with allergies or diets, mirroring its other gates.
4. **Form**: an adult gets no allergy section. In its place a short text: "En vuxen delar sina allergier från sitt
   eget konto. Kommer en gäst? Skriv behovet i veckans önskemål, till exempel ”utan nötter”." (reuses the wording of
   `menuEatersGuestAllergyNote`.) Dislikes stay.
   Switching a child who has allergies or diets to "Vuxen" asks first: the menu stops taking them into account and
   they are deleted on save. No = the age band stays. Yes = allergies, diets and the consent tick are cleared.
   Never silent: a family that believes the menu still avoids nuts is the dangerous outcome.
   An adult already stored with allergies opens with the same text; saving clears them.
5. **Text**: privacy policy sv + en 1.89 (sections 5.2, shopping reminder, the withdrawal row in section 12),
   `docs/legal/tos_sv.md` if it says otherwise, `family-data-retention.md`, `family-rating-dpia.md`,
   `dpia-household-allergen-sharing.md` where it names diner profiles, dated amendment in ADR-0003.
   Doc comment on `DinerProfile`.
6. **Ledger**: H-112 and H-114 superseded for guests with the decision as source; new row for the block and the question.
7. **Stored data in production**: a dry-run-first script + dispatch workflow (pattern: `repair-feature-retention`)
   counts adult profiles with `allergenPreferences`, then deletes that field and sets the allergen-consent flag false.
   Malin's card covers the deletion. `onDinerProfileUpdated` then clears the reasons from the weeks (BUT-2740).
   The app does not hide stored values on read: the data export must show what is stored until it is gone.
8. **Order**: rules to staging, then production (`firestore:rules` alone) -> script dry run -> script write -> verify count 0.
   Policy goes out with hosting. No user exists yet, so no transition for older app versions.

## Not included
- A 15-17 year old can tick guardian consent (BUT-2751).
- Consent link for adults (not chosen).
- Free text in the week's wish (own phone/own account only).

## Verification
- Rules tests: adult + allergy denied, adult + diet denied, both WITH consent; toddler/child/teen with consent allowed;
  unknown band denied; child -> adult keeping allergies denied; child -> adult without them allowed; old adult with
  allergies can be saved once the field is gone. Existing D5-D6b move to a child.
- Repository (create, update, createBatch), ViewModel, form (no section for adult, question on switch, both answers).
- Script unit test: only adults touched, dry run writes nothing, second run finds zero.
- Screenshot light + dark; `node tools/check_loften.mjs`; analyze.

## Sammanfattning för Malin
Bara barn kan ha allergier i sin matprofil. För en vuxen står det i stället vad man gör: egna konton delar själva, och för en gäst skriver man vad maten ska vara fri från. Gör man om ett barn till vuxen frågar appen först, eftersom menyn då slutar ta hänsyn till allergierna.

## Review 2026-12-27 (full panel + plan audit, one agent): conditions folded in
1. For an adult the FIELD must be absent, not just empty: `{}` reads back as default allergies. Rules:
   `!('allergenPreferences' in data)`; repository: null. Test `{}`.
2. An adult keeps no `guardianConsent`: the script deletes it whole, the form never pre-ticks from an adult's stored
   consent, and `_buildConsent` ignores an adult's prior one (else adult -> child reuses a consent nobody gave).
3. The script runs only with `onDinerProfileUpdated` live in production (deployed 2026-12-27, run 736) and re-reads
   `ageBand` in a transaction before each write.
4. Policy lines 44 and 45 (choices and swaps) also name guests' profiles: consequential edits, reported to Malin.
5. The question says that dishes chosen for the person in planned weeks can change too. No line for an adult already
   stored with allergies: the script empties them before any app version with this form ships.
6. Dated SUPERSEDES in `accepted-deviations.md` and `ACCEPTED_DEVIATIONS.md` for guests' diets.
Also: "Samtycke givet" is hidden for an adult. Raw-client claim narrowed: the block covers `allergenPreferences`,
the rules have no `hasOnly`. The host's own allergen settings can still be used for someone else's allergy: own ticket.
Residual risk for the DPIA: an adult entered as "tonåring".
