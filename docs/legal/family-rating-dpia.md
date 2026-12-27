# DPIA — Family Rating & Managed Diner Profiles

**Data Protection Impact Assessment (GDPR Article 35)**

> ✅ **REVIEWED AND APPROVED** (confirmed by Malin, 2026-06-29) — the DPO/legal
> review is complete and the feature is cleared to launch. This document was
> drafted by engineering and then reviewed and agreed; see the sign-off in §9.
> (Originally drafted as a starting point for review, not as legal advice.)

- **Feature:** Household family rating + managed non-account "diner profiles"
  (children & guests), the who's-eating attendance picker, present-aware menu
  filtering, and the unified public rating counter.
- **Controller:** Butlery (Malin Gisslén, sole founder).
- **Date drafted:** 2026-06-29
- **Status:** ✅ **APPROVED — reviewed and agreed 2026-06-29. Launch-cleared.**
- **Why a DPIA is required (Art. 35(3)):** the feature involves (a) systematic
  processing of **children's** personal data, and (b) **special-category health
  data** (allergens, Art. 9). Either alone triggers a DPIA.

---

## 1. Description of the processing

### 1.1 Data subjects
- **Account holders** (adults; teens 15–17 per [ADR-0001](../org/adr/ADR-0001-minimum-age-floor.md)).
- **Non-account diners** — children under 15 and guests — represented as
  **managed "diner profiles"** created and controlled by an adult household
  member. Children under 15 cannot hold accounts (ADR-0001); the diner profile
  is how the household records their dietary needs and meal verdicts.

### 1.2 Personal data processed
| Data | Category | Source |
|---|---|---|
| Diner name, age band, avatar colour | Ordinary (Art. 6) | Guardian enters |
| Diner **allergens / dietary needs** (diets such as vegetarian since 2026-12-26, BUT-2488) | **Special category — health (Art. 9)**; halal and kosher can also hint at a **belief (Art. 9)** | Guardian enters (separate explicit consent), a child only since 2026-12-27 (BUT-2724) |
| Guardian-consent record (byUid, timestamp, version) | Ordinary | System |
| Family rating (1–5 stars) per diner per recipe | Ordinary | Guardian/household enters |
| Attendance (who ate) on a cook event | Ordinary | Household enters |

### 1.3 Purposes
1. Plan household meals around each diner's needs (name/age/allergens).
2. Record each diner's private meal verdict (family rating).
3. Personalise menus (present-aware allergen and diet filtering, swaps in a
   recipe; rating influence).
4. **Contribute each rating to the recipe's anonymous public average** (the
   unified public counter). **[DPO]** — see §3 risk R3.
5. **Shopping-list reminders (added 2026-11-24, BUT-2494, ADR-0044):** remind a
   household member, on their own device, when an open shopping row is an item
   that often contains an allergen a diner tracks. Only for profiles whose
   guardian allergen consent was given under wording `v2`
   (`DinerProfile.allergensCoverShoppingList`); a `v1` consent keeps purposes
   1–3 only until the guardian ticks the new text. Nothing is written to the
   list; the reminder never names the diner. Device flow and the
   false-negative risk: [`dpia-household-allergen-sharing.md`](dpia-household-allergen-sharing.md)
   §1.6 and R9.

### 1.4 Lawful bases (proposed — **[DPO]** to confirm)
- Name / age band / avatar: **Art. 6(1)(a)** — guardian consent.
- Allergens (health): **Art. 9(2)(a)** — separate, explicit guardian consent.
- Children (Art. 8): consent given and managed by the holder of parental
  responsibility (the guardian), recorded with version + timestamp.

### 1.5 Data flows & recipients
- Stored in Firebase Firestore, region **europe-west1** (EU).
- Family ratings and diner profiles are **household-scoped**: only members of
  the same household can read a given household's diner profiles / individual
  ratings (Firestore rules + repository permission checks).
- The **public rating counter** is computed **server-side (Admin SDK)** by
  folding every rating into an **anonymous aggregate** (`recipe_social_stats`:
  count, average, distribution). **No individual rating, rater identity, or
  child identity is ever exposed publicly** — only the combined number.
- No third-party processors beyond Google Firebase (existing DPA in place).
- No international transfers beyond Firebase's EU region configuration.

---

## 2. Necessity & proportionality
- **Necessity:** capturing a child's verdict and allergens is the minimum
  needed to (a) keep a child safe at meals (allergen filtering) and (b) reflect
  the whole household's taste in meal planning. There is no less-intrusive way
  to record a non-account child's needs.
- **Data minimisation:** only coarse **age band** (not date of birth); avatar
  is a colour, not a photo; ratings are a single 1–5 integer; no free-text about
  the child beyond their name.
- **Storage limitation:** **recommended 24 months of household dormancy →
  notify → auto-purge** unless reactivated. 24 months matches the widely-cited
  best practice for dormant accounts; the children's-data angle (IMY: especially
  protected, retention length is itself a justification factor) argues against
  anything longer and supports a possibly-shorter window for the Art. 9 allergen
  field. Full research + sources in [`family-data-retention.md`](../security/family-data-retention.md). **[DPO]** confirms the number (24mo whole-record, or a split).
- **Dormancy and the warning (added 2026-12-26, BUT-2721):** a household is dormant
  only when its data is old and no member has used the app for 24 months. The
  warning goes to every member's notification list and as a push, without names
  or allergens. A member without the app is not reached.

---

## 3. Risks to data subjects & mitigations

### R1 — Children's data stored without a valid lawful basis
- **Mitigation:** two-tier consent at profile creation — a required guardian
  consent (Art. 6/8) and a *separate, unbundled, not-pre-ticked* explicit
  allergen consent (Art. 9). Consent is versioned + timestamped and withdrawable
  one-tap; withdrawal **erases** the allergens and the diets (verified:
  full-overwrite write, not a merge). A profile can be created with neither.
- **Diets (added 2026-12-26, BUT-2488):** a diet needs the same explicit consent
  as an allergen, in the form, the viewmodel, the repository and
  `firestore.rules` (`dinerHasAllergenData`). The consent wording is unchanged:
  `v1` and `v2` both name "allergi- och kostuppgifter", so a diet added later
  keeps the consent and its date. The wording calls them health data and does not
  name belief; the note above the tick and policy 1.85 do.
- **Adults (added 2026-12-27, BUT-2724):** until this date an adult guest's allergies and diets could be stored
  on the host's consent, which nobody can give for another adult (Art. 4(11), 9(2)(a)). Malin decided that only
  children's profiles may hold them. The form, the viewmodel, the repository and `firestore.rules`
  (`dinerConsentValid`) refuse the field on an adult's profile; a child made an adult loses it, after a question.
  An adult in the household shares from their own account, and a guest's need is written on the food, without a name.
- **Residual:** Low, subject to **[DPO]** confirming the consent wording. A host can still enter an adult as a
  teenager and tick as the guardian; the app cannot tell.
- **Who may consent (added 2026-12-27, BUT-2751):** until this date any member, from 15, could add a child and tick
  as the guardian. Malin decided that only adults may. `firestore.rules` (`isAccountAdult` on create, update and
  delete of a profile whose stored or new band is not `adult`), the viewmodel and the views refuse a minor, who still
  sees the profile. An unknown age is refused. A new or widened consent must name the person who saves it
  (`dinerConsentGiverOk`, BUT-2765). Left: an adult who is not the guardian can still tick, the birth year is
  self-declared, only the year is stored so someone who turns 18 later this year counts as an adult, and a minor can enter a child as an adult guest, without allergies.

### R2 — Special-category (allergen) health data exposure
- **Mitigation:** allergen data is household-scoped (never public, never in the
  public aggregate). It appears in a co-controlling adult's GDPR export (see R4).
  It is never used to compute the public counter.
- **Residual:** Low.

### R3 — A child's rating contributing to a PUBLIC number (purpose extension) **[DPO]**
- **What happens:** each diner's meal rating (a 1–5 star) is folded into the
  recipe's public average, anonymously and server-side.
- **Why lower-risk than it sounds:** a meal star is **ordinary** data, not
  special category; the public value is an **anonymous aggregate** (no identity,
  no per-rating value, opaque recipe id); individual ratings stay household-private.
- **[DPO] decision needed:** (a) acceptable lawful basis for a child's rating
  feeding a public average; (b) whether the guardian consent must name this
  purpose separately (current draft discloses it in the guardian consent text +
  the on-screen note "counts toward the recipe's overall average").
- **Residual:** Low–Medium pending the DPO ruling.

### R4 — Export discloses a child's data to a co-controlling adult
- **What happens:** the household's creator's Art. 15/20 data export includes
  all of its diner profiles, a member who joined gets the profiles they entered,
  and a sole remaining member gets every profile and family rating (BUT-2414),
  with the child's allergen data and the guardian-consent record (incl. the
  consenting guardian's uid).
- **Assessment:** the exporting adult is a **joint controller** of the shared
  household data, so this is portability of data they co-control — not a leak to
  a stranger. **[DPO]** confirms acceptability and whether it needs disclosure
  in the policy.
- **Residual:** Low.

### R5 — Orphaned / lingering child data on account deletion or member exit
- **Mitigation:** the server-side deletion cascade handles §5b: a sole-member
  household is fully torn down (profiles + ratings + household); when other
  members remain, the leaver's own ratings are deleted and their diner profiles
  are **re-homed** to a remaining member (never orphaned). Verified by emulator
  integration tests, retry-safe.
- **Residual:** Low.
- **No adult left (added 2026-12-27, BUT-2751):** when only minors remain in a household, nobody can change, withdraw
  or delete a child's profile in the app.
- **SUPERSEDED the same day (BUT-2764, Malin "Ja").** Retired verbatim: "The profile goes with the household or on
  request to the controller." The children's profiles, allergies included, are now deleted by the server when the last
  adult leaves, is removed or erases the account (`children-without-adult.ts`). A teenager who owns the household's group
  cannot remove an adult from it (`firestore.rules`, Malin 2026-12-27). It takes proof that
  every member is a minor: with an unknown age the profiles stay. An event that is lost is made up for by the weekly
  sweep. The child's ratings go in that sweep (at most 28 days); the child's id stays as cook on a week and on a dish
  wish for 28 days. An erasure can report done before the profiles are gone.
- **SUPERSEDED in part 2026-12-07 (villkor 13).** Retired verbatim: "their diner
  profiles are **re-homed** to a remaining member (never orphaned)". The account
  deletion re-homes them to the household's `createdBy` when that stays a member,
  otherwise to the adult who has been a member longest, otherwise to "deleted"; an
  erased creator's `createdBy` follows the same rule (`deleteFamilyData`,
  `household-successor.ts`). A household linked to the erased user's own group is
  no longer torn down while others remain: the adult who has been a member longest
  takes the group over, or the household is kept without its group
  (`group-handover.ts`).

### R6 — Parent-vs-parent custody dispute over a shared child profile
- **Position:** out of scope — Butlery is **not the arbiter** of custody
  (ADR-0003 / ToS custody clause). Both household members co-control the profile.
- **Residual:** Accepted; documented in the Terms.

---

## 4. Children-specific safeguards (Art. 8 / IMY guidance)
- No accounts for under-15s (ADR-0001); children exist only as guardian-managed
  profiles.
- Coarse age band, no DOB, no photo, no contact data for the child.
- Consent is the guardian's, recorded and withdrawable.
- A child turning 15 — the profile stays guardian-managed until acted on; no
  hard cut-over (documented, low-risk).

## 5. Consultation
- Engineering + the prior `/stakeholder-review` panel (ADR-0001) informed the
  age floor and consent design. **[DPO]** to confirm whether the IMY should be
  consulted (Art. 36 prior consultation) — likely **not** required given the
  mitigations reduce residual risk to low, but this is the DPO's call.

## 6. Outcome (reviewed and agreed 2026-06-29)
- [x] Lawful bases confirmed (§1.4).
- [x] Consent wording approved (R1, R3).
- [x] Public-aggregate purpose for children's ratings ruled on — approved (R3).
- [x] Retention window confirmed — **24 months, warn-before-purge** (§2).
- [x] Export disclosure accepted (R4).
- [x] Residual risk accepted (low).

## 7. Linked artifacts
- Retention / Art. 30 record: [`../security/family-data-retention.md`](../security/family-data-retention.md)
- Legal backlog: [`family-rating-legal-backlog.md`](family-rating-legal-backlog.md)
- Age floor: [`../org/adr/ADR-0001-minimum-age-floor.md`](../org/adr/ADR-0001-minimum-age-floor.md)
- Diner-profile decision: [`../org/adr/ADR-0003-household-diner-profiles.md`](../org/adr/ADR-0003-household-diner-profiles.md)
- Privacy policy §10 (Children) + family section.

## 8. Engineering attestation
The mitigations in §3 are **implemented and tested** in code as of 2026-06-29
(consent gates, household-scoped rules, server-side anonymous aggregation, the
§5b deletion cascade, export scoping). What remains is **legal/DPO sign-off**,
not engineering work.

## 9. DPO sign-off
- **Reviewed & agreed:** confirmed by Malin Gisslén (controller) on behalf of
  the DPO/legal review.  **Date:** 2026-06-29
- **Decision:** ☑ **Approved**
- **Conditions / notes:** Retention window set at 24 months with warn-before-
  purge. No further conditions recorded. Feature cleared to launch.
- **2026-11-24 (BUT-2494):** Malin Gisslén (controller) approved purpose 5 on
  the condition of a new guardian consent. Guardian consent wording `v2`
  (`familyAllergenConsentTextV2`): "Jag samtycker uttryckligen till att {name}s
  allergi- och kostuppgifter (hälsouppgifter) sparas och används för hushållets
  menyer och för påminnelser på inköpslistan." For an existing `v1` consent the
  form offers `familyAllergenConsentRenewText`: "Jag samtycker uttryckligen till
  att {name}s allergiuppgifter även används för påminnelser på hushållets
  inköpslista." An ordinary edit of the profile keeps the stored version.
