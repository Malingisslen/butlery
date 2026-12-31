# DPIA addendum — Household allergen sharing (BUT-1693)

**Data Protection Impact Assessment (GDPR Article 35) — addendum to
[`family-rating-dpia.md`](family-rating-dpia.md)**

> ✅ **APPROVED** by Malin Gisslén (controller) on **2026-08-12**, including the
> consent copy in Annex A and the policy clause in Annex B. Drafted by
> engineering as a starting point for the controller's review, not as legal
> advice. The build is cleared to start; the feature stays behind an off flag
> until the policy clause is live (§9).

**SUPERSEDED 2026-12-12 (samtycke-namn).** Retired verbatim: "the feature stays
behind an off flag until the policy clause is live (§9)". The code's default for
`enable_household_allergen_sharing` is `true` (`feature_flag_service.dart`); the
value Remote Config serves in production was not measured for this entry.

- **Feature:** an adult household member opts in to share their own declared
  allergens and dietary choices with their household, so weekly-menu generation
  filters on the real list instead of a guessed common-allergen floor.
- **Controller:** Butlery (Malin Gisslén, sole founder).
- **Date drafted:** 2026-08-12
- **Status:** ✅ **APPROVED — 2026-08-12. Build cleared.**
- **Why an addendum and not a new DPIA:** the parent DPIA already assesses
  household-scoped Art. 9 allergen data (for guardian-managed diner profiles)
  inside the same household boundary, with the same storage, the same rules
  mechanism and the same recipients. What is new is the **data subject** (an
  adult, or a 15–17-year-old account holder, sharing their *own* health data
  rather than a guardian sharing a child's) and the **consent actor** (the data
  subject themselves). Everything else is inherited.
- **Why a DPIA is required at all (Art. 35(3)):** special-category health data
  (allergens) processed systematically. Unchanged from the parent.

---

## 1. Description of the processing

### 1.1 What happens today, and why it is not good enough

An account holder's allergen list lives in a private per-user settings document
that only its owner may read (`firestore.rules`, `allow read: if isOwner(userId)`).
Butlery therefore **cannot** read another adult household member's allergies at
all — the field is always empty to everyone else, no matter what that person
declared.

Because a household's weekly menu must still be safe, the app substitutes a
**common-allergen floor** for every member it cannot read: gluten, mjölk, nötter,
jordnötter (BUT-1663, shipped 2026-07-26). That floor is honest but blunt:

- a member allergic to **egg or shellfish is not protected**, and
- a household where nobody has those four gets a **needlessly narrowed menu**.

This feature replaces the guess with the member's real list — for members who
choose to share it. Members who do not share keep exactly today's floor.

### 1.2 Data subjects

- **Account holders only.** Under-15s cannot hold accounts
  ([ADR-0001](../org/adr/ADR-0001-minimum-age-floor.md)), so the sharer is always
  15 or older. A 15–17-year-old sharer is above the Swedish age of digital
  consent (13, Dataskyddslagen 2 kap. 4 §) and consents for themselves; no
  guardian consent is involved on this path.
- **Recipients:** the other members of that household — see §1.6.

### 1.3 Personal data processed

| Data | Category | Source |
|---|---|---|
| The member's tracked **allergens** | **Special category — health (Art. 9)** | The member, from their own settings |
| The member's tracked **dietary choices** (vegetarisk / vegansk) | Ordinary (Art. 6) — may sit adjacent to a belief, see R6 | The member |
| `includeUnknownInMenu` (how cautious to be about unverified recipes) | Ordinary | The member |
| Consent record — granted flag, version, timestamp | Ordinary | System |
| The member's user id and their household's id | Ordinary | System |

**Deliberately not stored:** the member's name, avatar, or anything identifying
beyond the uid the household can already resolve. The household UI shows a
**combined list only** — never "Anna: mjölk". Data minimisation is the reason.

**SUPERSEDED 2026-12-12 (samtycke-namn), for shares under consent `v3`.** Retired
verbatim: "The household UI shows a **combined list only** — never "Anna: mjölk"."
For a share whose `consentVersion` is in `HouseholdAllergenShare.namedConsentVersions`
(`{'v3'}`), "Vilka äter?" and the shopping-list reminder show the member's name with
their allergens. The name is looked up when it is shown (the household roster for
"Vilka äter?", `ProfileDirectory.getUserProfiles` for the reminder) and is not
stored on the share. A `v1` or `v2` share is never shown with a name.

### 1.4 Purposes

1. Filter the household's weekly menu on the household's **real** allergens
   rather than a guessed floor — the safety purpose.
2. Stop shrinking a household's menu for allergies nobody in it has — the
   accuracy purpose.

No secondary purpose. The shared list is **never** used for analytics, never
leaves the household, and never contributes to any public or aggregate figure.

**SUPERSEDED 2026-11-24 (BUT-2494, ADR-0044).** Retired verbatim: "No secondary
purpose." A third purpose is added, for shares given under consent wording `v2`
only:

3. Remind a household member, on their own device, when an open row on the
   shopping list they are looking at is an item that often contains an allergen
   the household tracks — the shopping-list purpose. `HouseholdAllergenShare
   .coversShoppingList` admits a share only when its `consentVersion` is in
   `shoppingListConsentVersions` (`{'v2'}`); a `v1` share keeps serving purposes
   1 and 2 and nothing else. The rest of the paragraph above stands.

**SUPERSEDED 2026-12-12 (samtycke-namn).** Retired verbatim: "(`{'v2'}`)".
`shoppingListConsentVersions` is `{'v2', 'v3'}`. A fourth purpose is added, for
shares given under consent wording `v3` only:

4. Show the household whose allergies they are: "Vilka äter?" says per person
   which allergen a dish contains that they cannot eat, and the shopping-list
   reminder names the member. `MealEaterAllergenReader` reads another member's
   share for this only when `showsMemberName` is true (`consentVersion` in
   `namedConsentVersions`, `{'v3'}`); for a `v1` or `v2` sharer the sheet keeps
   saying "Vi vet inte vad {name} tål." and the reminder names nobody.

### 1.5 Lawful bases

- **Allergens (health):** Art. 9(2)(a) — **explicit consent**, given by the data
  subject about their own data, separate and unbundled from any other consent,
  not pre-ticked, versioned, timestamped, withdrawable in one tap.
- **Dietary choices, `includeUnknownInMenu`, consent record:** Art. 6(1)(a) —
  consent, captured in the same act. (They are bundled with the allergens by the
  controller's explicit decision — see §3 R6.)
- **No legitimate-interest fallback.** If consent is absent or withdrawn, the
  processing does not happen: the app falls back to the floor it uses today.

### 1.6 Data flows & recipients

- Stored in Firebase Firestore, region **europe-west1** (EU). No new processor,
  no new transfer.
- One document per member per household, in a dedicated collection. Read access
  is decided **at read time** by Firestore rules from the household's live
  membership list — the same mechanism that already governs diner profiles.
- **Recipients are the household's current members, including anyone who joins
  the household later.** This is the controller's explicit decision (§9, decision
  2) and the consent text states it in plain Swedish before the toggle is flipped.
- Not readable by friends, not readable by the wider app, and structurally
  excluded from the world-readable public profile document.
- No Cloud Function, no LLM, no third party sees the list.
- **Shopping-list reminders (purpose 3, 2026-11-24):** the viewer's app reads the
  household's `v2` shares with the same read the menu uses and keeps the union in
  memory for at most ten minutes. Nothing derived from it is written to the
  shopping list or its rows, so other people on a shared shopping list never see
  a reminder. Which reminders the viewer ticked away is kept on the device only
  (`SharedPreferences`, row id and allergen key, no timestamps) and is cleared at
  every sign-out, which account deletion ends with.
- **Names (2026-12-12, samtycke-namn).** The read rule (`firestore.rules`
  1967–1971) admits the share's owner and `isHouseholdMember(resource.data.householdId)`,
  with no age condition, so every member, 15–17-year-olds included, can read every
  share in the household together with its `userId`. The reminder now also reads `v3` shares and, only when at
  least one other member's `v3` share contributes, those members' display names in
  one batch read; names are kept with the rest in memory for at most ten minutes
  and never written to the list or its rows. "Vilka äter?" reads the household's
  shares once per opening of the sheet when another adult is on the roster.

---

## 2. Necessity & proportionality

- **Necessity:** to filter a household's menu on a member's allergies, the app
  has to be able to read them. There is no less-intrusive route: the alternative
  in production today is to guess four allergens for that person, which both
  over-collects (protecting against allergies they may not have) and
  under-protects (missing the ones they do have).
- **Minimisation:** only the fields the filter consumes. No name, no avatar, no
  free text, no history. The household sees a combined list, never per-person
  attribution.
- **SUPERSEDED 2026-12-12 (samtycke-namn), for shares under consent `v3`.** Retired
  verbatim: "The household sees a combined list, never per-person attribution."
  A `v3` share is shown with its member's name in "Vilka äter?" and on the
  shopping-list reminder (`namedConsentVersions`, `{'v3'}`); `v1` and `v2` shares
  are shown without it. The share still stores no name.
- **Proportionality:** the disclosure is to a household the member already lives
  and eats with, is opt-in per person, and is reversible in one tap with
  immediate effect.
- **Storage limitation:** the document exists only while the consent stands. It
  is deleted on withdrawal, on leaving or being removed from the household, and
  on account deletion. Nothing survives the consent except the accountability
  record (§3 R5).

---

## 3. Risks to data subjects & mitigations

### R1 — Consent that is not "explicit" enough for Art. 9
- **Mitigation:** the toggle is standalone (not bundled into any other setting),
  off by default, never pre-ticked, and turning it on opens an explain-then-
  confirm dialog naming what is shared, who sees it, and how to take it back.
  Version + timestamp are stored with the share. The bar is the one this app
  already set for guardian allergen consent
  ([ADR-0003](../org/adr/ADR-0003-household-diner-profiles.md)).
- **Residual:** Low, subject to the consent wording in **Annex A** being approved.
- **STATUS 2026-12-12 (samtycke-namn).** New grants are written under consent `v3`
  only (`currentConsentVersion`), whose text (Annex A) says the member's name is
  shown with their allergies. A `v1` or `v2` sharer keeps counting as before and
  sees a neutral, optional renewal row under the switch; confirming it revokes the
  old share and creates a `v3` one, and a create that fails after the revoke says
  so ("Det gick inte att godkänna den nya texten …") with the switch off.

### R2 — Someone outside the household reads the list
- **Mitigation:** access is re-derived from live household membership on every
  read, so removing a person cuts their access immediately with no cleanup step
  and no window. A member cannot add themselves to a household they are not in
  (the existing membership rule only lets an existing member move their own id).
  Writing a share is only permitted to the list's owner, and only pointed at a
  household that owner actually belongs to — so a share cannot be aimed at a
  stranger's household.
- **Residual:** Low. Proven by allow/deny rules tests before release.
- **STATUS 2026-12-12 (samtycke-namn).** A leak outside the household is now more
  serious for `v3` shares, because the app shows them with the member's name. The
  protection is unchanged: the same read rule and the same tests. Every share has
  always carried `userId`, and its document id is `<household>_<uid>`, so a
  household member with a hand-rolled client could always tell whose list it is;
  the no-name display for `v1`/`v2` is kept by the app, not by `firestore.rules`
  (accepted deviation, samtycke-namn).

### R3 — A member who joins later sees a list shared before they arrived
- **What happens:** by design, yes. Access follows the household, not a snapshot
  of who was in it on the day the member opted in.
- **Why:** the alternative — freezing the recipient set — means a newly arrived
  family member is silently unprotected, which is the exact failure this feature
  exists to remove, and the sharer would have to notice and re-share.
- **Mitigation:** the consent text says it **before** the toggle is flipped ("alla
  i hushållet — även den som går med senare"). Joining a household is an act the
  household controls.
- **Residual:** Low–Medium, **accepted by the controller** (§9, decision 2).
- **STATUS 2026-12-12 (samtycke-namn).** For a `v3` share, a member who joins later
  also sees whose allergies they are. Assessed at R10.

### R4 — A stale or partially-written share filters on the wrong list
- **What happens:** the member edits their allergies and only one of the two
  documents is written — the household then filters on an out-of-date list. On
  this field that is a safety defect, not an inconsistency: a newly added
  allergen that fails to propagate leaves a real allergen unfiltered.
- **Mitigation:** the settings document and the share move in **one atomic
  write**. No eventual-consistency window, no server trigger in the write path.
- **Residual:** Low.
- **STATUS 2026-10-06 — built (BUT-2267).** `UserService.updateAllergenPreferences`
  reads the member's own shares (`OwnAllergenShareMirror`) and
  `FirebaseUserRepository.updateAllergenPreferences` writes the settings document and
  every one of those shares in one `WriteBatch`. A share that cannot be read fails the
  save. Evidence: `test/unit/services/family/own_allergen_share_mirror_test.dart`, the
  BUT-2267 group in `test/unit/repositories/firebase/firebase_user_repository_gaps_test.dart`
  and in `test/unit/services/user_service_test.dart`.

### R5 — Withdrawal erases the proof that consent was ever given
- **What happens:** "delete on withdrawal" would also delete the record that the
  processing had been lawful, which Art. 7(1) requires the controller to be able
  to demonstrate.
- **Mitigation:** withdrawal deletes the **shared list**; the grant and
  withdrawal events are recorded in the existing audit log with version and
  timestamp, retained separately, and appear in the member's own data export.
- **STATUS 2026-08-12 — this mitigation is NOT yet built, and the sentence above
  describes the intended end state, not today's code.** What a withdrawal
  actually leaves behind is a permission-check row (actor, resource,
  `operation: 'delete'`, timestamp, granted) with **no `consentVersion`**, and
  its operation spelling puts it in the 180-day general retention bucket rather
  than the 730-day `consent_*` one. Since the share document is the only carrier
  of `consentVersion` and `consentGrantedAt`, deleting it today removes the
  record that consent was ever given. Building the real
  `consent_granted` / `consent_revoked` pair is a **named gate on switching
  the feature on** (`enable_household_allergen_sharing` is off, nothing writes
  in production). Use those exact spellings: both are ALREADY carried by
  `CONSENT_OPERATIONS` (`functions/src/audit_logs/purge-expired.ts`), so the
  retention classification needs nothing new and no second token for "withdrawn"
  should be minted. Note what that does NOT mean: nothing in this repo writes
  either operation on a live path today — the existing consent repository writes
  `consent_updated`, and its delete path writes `consent_revoked` but has no
  production caller — so the writer itself is part of this gate, not something
  already running. When it is built, `consent_revoked` will name two different
  acts: an account-level consent document being deleted, and a household share
  being withdrawn. The writer must set a `resourceType` that tells them apart
  (`user_consent` is taken). That list is exhaustive by enumeration — an
  unlisted `consent_*` operation falls to the 180-day bucket and the trail is
  purged at six months, invisibly. **Corrected 2026-08-13:** the delete path
  emitted `consent_deleted`, which the purge classified correctly by prefix
  until BUT-1404 (2026-06-28) replaced the prefix match with the enumeration
  and left it out. Rows written 2026-04-27 to 2026-05-22 were still short of
  the 180-day cutoff, so listing the token as a legacy value saved them; the
  writer now emits `consent_revoked`.
- **Residual:** Low **once built**; until then the withdrawal half of the Art.
  7(1) trail does not exist.
- **STATUS 2026-09-15 — built.** `FirebaseHouseholdAllergenShareRepository` writes
  `consent_granted` on `create` and `createBatch`, and `consent_revoked` on `revoke`
  after the delete succeeds, both with `resourceType: 'household_allergen_share'`
  and the share's `consentVersion` (absent when the stored row carries none). No
  row is written on an edit, or for a share that did not exist. Pinned by the
  "consent audit trail" group in
  `test/unit/repositories/firebase/firebase_household_allergen_share_repository_test.dart`.

### R6 — Dietary choices are bundled with allergens, and can narrow the household's menu
- **What happens:** the controller decided (§9, decision 1) that one toggle
  shares allergens **and** dietary choices. The menu treats a tracked diet as a
  hard requirement, so if one member shares "vegansk", every non-vegan recipe
  leaves the household's menu. A dietary choice can also sit adjacent to a belief
  (Art. 9's "religious or philosophical beliefs"), though the app records it as a
  food preference and asks for nothing more.
- **Mitigation:** the consent text states the menu consequence explicitly, so the
  member chooses it knowingly; the whole thing is opt-in and one tap to undo. The
  narrowing is visible immediately in the app's own menu and is not silent.
- **Residual:** Medium, **accepted by the controller** (§9, decision 1). Revisit
  if households report menus emptying; splitting the toggle in two is a small,
  non-breaking change.

### R7 — The shared list lingers after the member is gone
- **Mitigation:** four erasure triggers, not one — withdrawal, leaving the
  household, being removed from the household, and account deletion (a named step
  in the deletion cascade **and** in the residual-data probe that detects a
  stalled deletion, plus the admin reset tool). This is deliberate: the parent
  DPIA's R5 is the same risk, and this repo has a documented history of new
  collections being missed by exactly one of these paths.
- **STATUS 2026-08-12:** none of the four is built. The mitigation above is written
  in the present tense and describes the DESIGN, not the code: the consent UI shipped
  with `enable_household_allergen_sharing` OFF and `grep household_allergen
  functions/src` is empty, so there is no cascade step, no probe leg, no reset entry
  and no export section. Nothing has leaked — with no `firestore.rules` block the
  collection is default-denied, so no document can exist — but this risk is NOT
  mitigated today and the four triggers are named gates on flipping the flag.
- **Residual:** Low **once built**; today unmitigated-but-unreachable. Subject to the
  erasure tests passing before release.
- **STATUS 2026-09-15 — PARTIAL.** Built: withdrawal (`revoke`), and account
  deletion (`deleteHouseholdAllergenShares` in the cascade's Tier 1, its
  `probeResidualData` leg, and the admin reset list). Not built: leaving the
  household and being removed from it — nothing in the app adds or removes a
  household member (the sixth gate below), so there is no event to attach them to.
  Those two remain gates on switching the flag on. `firestore.rules` now has a block
  for the collection, and the requester's own shares are in the Art. 15 export.
- **A sixth gate, found 2026-08-13 and not previously written down:** nothing in the
  app can put a SECOND account holder into a `households/{id}`. `ensureForUser` creates
  a solo household, `Household.addMember` has no caller, and the only server-side
  membership writer removes rather than adds. So the consent row stays invisible to
  everyone even after the flag is flipped, and the menu has no shared list to read. A
  household-join flow is a prerequisite for this feature to do anything at all — do not
  read a flipped flag as a shipped feature.
- **A seventh, same date:** `getOwn` fails LOUD on a share whose stored id and body
  disagree, and the settings row's catch then hides the row entirely — so a member whose
  own share document is corrupt could neither withdraw nor replace it. The repository's
  fail-loud read is deliberate and right; the UI's response to it is not. Render the row
  ON for that case before the flag is flipped.
- **STATUS 2026-10-06 — built (BUT-2267).** Leaving and removal: the Cloud Function
  `onHouseholdGroupWritten` fires on every write of the owner's household-marked group
  and, in one transaction, removes from the linked household every member the group no
  longer holds and deletes that member's share. Leaving the group, being removed from
  it, the owner un-marking it and the owner deleting it all take this path. Clients can
  no longer change a household's membership (`firestore.rules`). Sixth gate: the Cloud
  Function `joinGroupHousehold`, behind "Gå med i hushållet" on the group page, adds a
  member of a household-marked group to the owner's household as `view`. Seventh gate:
  the settings row is shown ON for a corrupt own share, so it can be withdrawn.
  Evidence: `functions/src/__tests__/group-household.integration.test.ts` (emulator),
  the BUT-2267 cases in `functions/src/__tests__/family-rating-rules.test.ts`,
  `test/widget/social/groups/group_household_join_tile_test.dart` and
  `test/widget/views/settings/household_allergen_sharing_tile_test.dart`.
- **STATUS 2026-10-09 — a third membership writer (BUT-2321).** The Cloud Function
  `handOverGroup` lets a group's owner hand the group to a member and leave it. A linked
  household follows the group (Malin's call, 2026-10-09): in the same transaction the new
  owner becomes the household's `createdBy`, its link owner and an `admin`, and the old
  owner is removed from it and their share deleted. The function refuses when the new
  owner is not already a member of the linked household, so it never seats anyone in a
  household. The diner profiles in that household stay with the household, so the old
  owner loses access to them. Evidence:
  `functions/src/__tests__/hand-over-group.integration.test.ts` (emulator).

### R8 — The list leaks into a data export it does not belong in
- **Position:** a member's own export contains their **own** shared list and
  their own consent record. Whether it should also contain the **other**
  members' shared lists — which that member's app can already read — is an open
  controller decision, recorded as such rather than settled by analogy with the
  export precedents for names and shopping lists. **Engineering recommendation:
  no** — other people's allergies are not the requester's personal data, and
  Art. 15 does not reach them.
- **Residual:** open until §9, decision 5.
- **SUPERSEDED 2026-09-15.** Retired verbatim: "- **Residual:** open until §9, decision 5."
  Decision 5 in §9 carries its own date (decided 2026-08-12), and
  `FamilyExportManager.exportHouseholdAllergenShares` ships that scope: the Art. 15
  section returns the requester's own shares only.

### R9 — A row without a reminder is read as safe (2026-11-24, BUT-2494)
- **Risk:** the reminder is a lookup of the item's name in the ingredient data.
  An unknown name, a brand name or a compound dish gets no box, and a member
  could take a row without a box as free of the allergen.
- **Mitigation:** whenever any box shows, the list carries "Påminnelser kan
  saknas. Läs alltid innehållet." at the top (Malin 2026-11-24); a box says
  "kolla innehållet" or "välj laktosfri/glutenfri" and never claims a row is
  safe; unknown names and dish guesses produce no box rather than a guessed one,
  and the menu's common-allergen floor is deliberately not applied to the list.
- **Residual:** accepted by the controller (§9, decision 6). Proposed follow-up:
  an allergen disclaimer in the terms of service.
- **Follow-up done 2026-12-06 (BUT-2551):** `assets/legal/terms_of_service_sv.md`
  §7, version 1.5, carries the allergen disclaimer in the wording Malin approved
  on 2026-12-06; `terms_of_service_en.md` carries its translation.

### R10 — Name and allergy are seen by later members and by teenagers (2026-12-12, samtycke-namn)
- **What happens:** under a `v3` share, everyone in the household sees whose
  allergies they are, including anyone who joins later and members aged 15–17.
- **Mitigation:** the `v3` text says so in its first and third paragraphs, before
  the switch is turned on; sharing is off by default with no prompt or
  notification to share; stopping is one tap with no dialog; joining a household
  is something the household controls.
- **Residual:** Low–Medium, accepted by the controller (§9, decision 7).

### R11 — Teenagers consenting for themselves, and guardians (2026-12-12, samtycke-namn)
- **Assessment (engineering, not legal advice):** accounts exist from 15
  (`MIN_AGE_YEARS = 15`, `functions/src/account/verify-signup-age.ts`). Lag
  (2018:218) 2 kap. 4 § sets 13 for a child's consent to an information-society
  service; chapter 3 adds no condition of its own on consent under Art. 9(2)(a).
  IMY ("Personuppgifter om barn") says children over 16 can as a rule consent for
  themselves and that 13–16 is judged case by case, weighing how sensitive the
  data is, the purpose, how long it is kept and the child's age, with information
  the child can understand. EDPB Guidelines 05/2020 on consent (v1.1): points
  42–44 (granularity), 46–48 (detriment on withdrawal), 124–127 (children). Not
  verified for this entry: the Commission's 2025 guidelines on the protection of
  minors under DSA art. 28, and whether Butlery is an online platform under the
  DSA.
- **Weighing:** for — the data is the teenager's own, the purpose protects them at
  the table, the recipients are the household they live with, it is off by
  default, stopping is one tap, and the text is short. Against — allergy data is
  health data, and a household can include adults who are not family (households
  are formed from friend groups, and a minor can be added to a group by a
  friend). No guardian consent is asked: the law does not require it above 13,
  and the app has no link between a teenager's account and a parent's. Guardian
  consent for diner profiles (`DinerProfile` `v2`) covers children without an
  account and is unchanged.
- **Conditions:** V1 the `v3` text is short and readable for a 15-year-old; V2 off
  by default, nothing pre-filled, no new prompt or notification, the renewal row
  neutral and optional with `v1`/`v2` still counting; V3 stopping is one tap and
  Samtycken points to it; V4 names only for `v3`, tested; V5 names on the list
  only inside the household, nothing written to the list, tested; V6 this
  addendum, Annex A `v3` and Annex B `v3` approved before the code ships; V7 the
  policy ships in the same app version as the code; V8 the "app, not server"
  deviation is recorded; V9 consent version, time and `consent_granted` /
  `consent_revoked` with the version in the audit log (R5); V10 a lawyer
  confirms before launch (a) a 15-year-old's capacity to give this Art. 9
  consent, (b) that one consent covering menu, list and name meets the
  granularity requirement (Art. 7(4), recital 43), and (c) that the text is
  enough information under Art. 13.
- **Residual:** Low–Medium, accepted by the controller (§9, decision 7), pending
  V10.

### R12 — The shopping list as a surface for names (2026-12-12, samtycke-namn)
- **Risk:** a name and an allergy on a screen others can see over a shoulder or in
  a shared screenshot; names kept in memory for up to ten minutes after someone
  has left the household; an app from before `v3` does not count `v3` shares on
  the list, and a `v3` sharer who opens such an app is offered a renewal that
  would replace `v3` with `v2`.
- **Mitigation:** only household members see the names: the reminder is worked
  out on the viewer's phone from the viewer's active household and written
  nowhere; children's and guests' diner profiles, the viewer's own choices and
  `v1`/`v2` shares are never named. Both older-app effects show less, never more.
- **Residual:** Low.
- **2026-12-14 (Malin chose "Direkt"):** opening the list drops the cached
  answer before the first read, so a withdrawn share or a departed member stops
  being named from an earlier answer on the next open.

### R13 — The household's week as a surface for names (2026-12-20, H-56/H-57)
- **Risk:** a dish in the household's shared week carries the alternative chosen
  for an allergy ("Havremjölk åt Elsa"), seen by every member, teenagers and later
  joiners included; the chosen alternative and the allergen key behind it
  (`variants[].reasonKey`) are stored on the shared week and stay there a short
  while after the person leaves, withdraws or is erased, until the server drops
  them (see the mitigation);
  a line naming nobody could reveal an unshared allergy by elimination in a small
  household.
- **Mitigation:** only a child's or guest's diner profile in the household roster
  (already readable by every member and already named in "Vilka äter?") or a
  member's share under any valid consent version can cause a choice; the common
  allergen floor, the week's wish and the fallback union never do, so every line is
  explained by data the household was already allowed to see. The week stores no
  person: no uid, profile id or name (`firestore.rules` requires `personId` absent
  or null and `reasonKey` from the fixed allergen and diet key list). The name is
  worked out on the viewer's phone: a diner profile and a `v3` share by name, a
  `v1`/`v2` share as "en i hushållet", the viewer as "dig". A departed member, a
  withdrawn share or a deleted profile names nobody at once. Since 2026-12-24 the
  server (`onHouseholdAllergenShareWritten`) removes the choices from the household's
  weeks when a share is deleted or loses a key nobody else in the household holds; a
  choice that also serves another person's key stays under that key. A deleted share
  is given ten seconds to come back, since a renewed consent is a delete and a
  create. A phone holding sources up to five minutes old, or a dish edited on two
  phones at once, can write a removed choice back: the next calendar edit with a complete
  read of the sources removes it, and a failed read removes nothing. The key is never logged. Choices never travel to the leaver's copy, a group or the
  week image.
- **Residual:** Low. The leftover `reasonKey` names an allergen, not a person.
- **Swaps (2026-12-26, BUT-2488):** a dish in the household's week can also carry a
  swapped food ("Havregrädde i stället för grädde"), made by a member or by the
  week's suggestion. Everyone in the household sees it, teenagers included. The
  suggestion makes one only for what a diner profile or a valid share avoids, as for
  a choice above, and picks the food by the same needs; a dish that then does not
  suit an unshared need is left out. The row holds the food and whether the app made it, no allergen
  key and no person, and the screen names nobody. It stays when a share is withdrawn,
  since without it the dish would be cooked and judged with the original food, and it
  follows into the copy for someone whose household week ends. A swap in a small
  household can hint at an allergy that a member shared or a wish of the one who
  swapped. **Residual:** Low.
- **Swaps on one person's portion (2026-12-26, BUT-2488 del 5):** when an adult member
  has set the household to "Byte för den personen" (`households/{hid}.mealFit`), a dish
  that is cooked in parts can carry a swap for the portion of whoever does not eat the
  same. Unlike a swap for the whole dish, its row names the allergen or diet it is for
  (`reasonKey`, required by `firestore.rules`; `personId` still refused), since the
  phone needs it to work out whose portion it is. **Who sees it:** every member,
  teenagers included, as a food "åt Elsa" for a diner profile or a `v3` share, else "åt
  en i hushållet". How many portions, whose and the name are worked out on the phone
  and are never stored, logged, put on a shopping row or sent. **What causes one:** only
  a diner profile or a valid share; a need the person saving has and has not shared can
  stop a swap, never cause one. On a person's own week their own list and the
  household's profiles and shares can cause one, and that row is read by the owner
  alone. **How long:** the server removes it from the household's weeks when a share
  is deleted or loses the key, as for a choice above, with the same ten seconds and the
  same two ways it can be written back. A diner profile that is deleted or loses the key
  has the same effect, there and on the members' own weeks (see below). An adult who
  leaves, erases their account or stops sharing has it too (BUT-2748, below). The
  copy for someone whose household week ends leaves these rows out. **Residual:** Low;
  the leftover key names an allergen or diet, not a person.
- **A deleted diner and a withdrawn consent (2026-12-27, BUT-2740):** a child's allergy
  could stay as `reasonKey` after the profile was deleted or the guardian withdrew the
  consent, and in a household of two or three it can be inferred whose it was. In a
  person's own week nothing removed it from a choice. Now
  `onDinerProfileDeleted` and `onDinerProfileUpdated` take it out of the household's weeks
  and of each member's own, unless a share, another diner, the week owner's own list or
  another household of theirs still holds the key, or a coming party's guests need it that
  day (in an own week only for a swap on one portion). In an own week the food stays and only the reason goes; in the household's week a
  choice nobody needs goes, since the rules refuse one without a reason. A source that
  cannot be read never counts as empty: nothing is removed and the run is tried again for
  an hour. No key, id or path is logged.
  **What remains:** (1) rows stored before this change for a diner already gone, not
  counted and not cleaned; (2) a phone that writes back, with "Behåll min" on an own week
  (BUT-2738), a queued save or household data some minutes old, which the household's week
  loses at a later save and an own week keeps, except on a portion. **Residual:** Low for the household's
  week. For own weeks both are read by the week's owner alone and name no person.
- **An adult who leaves, stops sharing or erases their account (2026-12-27, BUT-2748):**
  the need stayed as `reasonKey` in the others' own weeks, and everyone's needs in the
  leaver's. The share trigger now takes it out of the others' own weeks, and
  `onHouseholdWritten` judges every reason in the leaver's by the leaver's own list and
  current households. The sharer's own weeks are left alone. A dormant household that is
  purged was already covered by `onDinerProfileDeleted`; a test holds it.
  Swaps on the portion of someone who stops sharing go at once, also when they still live
  there, as the published policy says.
  **What a party's guests needed** goes with their needs the Monday after.
  **What remains:** the run on own weeks gives up after an hour; the operator is then mailed
  and runs the clean-up by hand, counting first (BUT-2753), once the alert policy has been
  created in the project, which is still to be done before launch; a consent renewed more slowly than
  ten seconds can cost a swap on a portion; a phone that writes an older week back; rows already stored. **Residual:**
  Low, once the alert exists.

### R14 — An empty list is read as "no allergies" (2026-12-22, BUT-2606)
- **What happens:** a member who never chose any allergies, or unticked the last
  one, shares an empty list. The household then stopped counting common allergens
  for them, on no word from the member.
- **Mitigation:** the share carries `noAllergies`, `true` only after the member
  answers yes to a question of its own (Annex A). Without it the menu keeps the
  common-allergen floor for them and "Vilka äter?" says it does not know. Adding an
  allergen clears the answer.
- **New data:** one yes/no about the member's own health, under the same consent
  (`v3`), purposes, recipients, storage and deletion as the list, and in the
  Art. 15 export.
- **Residual:** Low.

### R15 — One member's answer decides what the others are shown as free of (2026-12-24, BUT-2483)
- **What happens:** any adult member can say which ingredient an unknown line is.
  The answer counts in every recipe the household reads, so a wrong one can show a
  recipe as free of an allergen that another member avoids.
- **Mitigation:** an answer only settles what the app did not know: it never takes
  away an allergen the app found, a line that may hold several foods cannot be
  answered, a dish is never settled by one ingredient, and an ingredient that varies
  by brand stays unchecked for what it may hold. It stops counting when the
  ingredient's data changes. It counts only for a reader whose own household gives the
  same answers, and is left out of every copy, the shared recipe index and shared
  texts. A member of another household of the owner's, let in to a recipe by a
  household week, can read in the recipe itself what a line was said to be.
- **New data:** ingredient line to ingredient, on the household. No author, no time
  per answer, nothing about anyone's allergies. It outlives a leaving member and goes
  with the household; it is in the Art. 15 export.
- **Open before a screen uses it:** the full name and what the chosen ingredient
  contains are shown before saving, and the answer is shown and can be changed on the
  recipe (plan, condition 13).
- **Residual:** not yet put to the controller.

### R16 — What a party's food must be points at a guest (2026-12-26, BUT-2546)
- **What happens:** a dinner can say that its food must be, for example, free of nuts. When
  only one person beside the household eats, the household can tell whom it is about. The
  guest has no account and has agreed to nothing.
- **Mitigation:** the week stores fixed allergen and diet keys only (`PartyNeeds.keys`,
  enforced by `weekPartiesOk`). There is no field for a name, a number or free text.
  Pregnancy, halal and kosher are left out, since they describe a person. The need is never
  copied: not to a template, a copied week, a week handed over to a member who leaves, a
  shared menu or picture, a log or a statistic, and it leaves no reason on a dish.
- **Storage:** used until the day is over and deleted within a week of it
  (`purgePassedPartyNeeds`). Backups keep their own schedule. It is in the Art. 15 export of
  the household's weeks and the person's own.
- **Who reads it:** every member of the household, teens and later members included.
- **Privacy policy:** version 1.96 describes it (section 5.1). Malin approved the Swedish text
  2026-12-27.
- **Open before launch:** the Art. 9 basis when the need concerns one identifiable guest,
  decided by Malin with a lawyer.
- **SUPERSEDED 2026-12-27.** Retired verbatim: "Open before a screen uses it: the Art. 9 basis
  when the need concerns one identifiable guest, decided by Malin with a lawyer, and the
  privacy-policy sentence, approved by Malin." The lawyer goes through the whole app before
  launch, and enabling the feature does not wait for it (Malin 2026-12-24).
- **Residual:** not yet put to the controller.

### R17 — A usual week shows where a child lives, and when (2026-12-26, BUT-2539)
- **What happens:** a household can save up to four usual weeks, each with a name, the days that
  get a dinner or a lunchbox and who is away, and say that two of them take turns. With a child
  away every other week, that is the child's living arrangement.
- **Basis:** Art. 6(1)(b), a menu function the person sets up. It is no health data, and no
  allergen check reads it: a child who is away still counts there.
- **Mitigation:** adult members write, and no author is stored. The rules bound the name to 24
  characters and the weeks to four. The week's name is not logged. Leaving and erasure take the
  person out, and a phone's older copy is refused afterwards. A dormant household's go with its
  other data.
- **Who reads it:** every member of the household, teens and later members included.
- **Open before a screen uses it:** the sheet says before the first save that everyone in the
  household sees the weeks, and Malin approves the privacy-policy sentence.
- **Residual:** the name is free text, so a household can write something personal in it. Who
  eats is also stored in each week (`usualEaters`), where the erasure check cannot search. Not
  yet put to the controller.

---

## 4. Relationship to the parent DPIA's premise

The parent DPIA and its surrounding decisions were agreed on 2026-06-28/29. In
that review, legal/DPO **recommended dropping per-child allergen storage** on
data-minimisation grounds, and the controller kept it, eyes open, partly on the
stated premise that *the household filter protects the table anyway*.

This feature changes what that filter is built from: instead of one opaque
combined set, the household now stores **one list per consenting member**. The
premise behind the earlier override is therefore in play, which is why it was put
back to the controller rather than inherited. She re-confirmed it on 2026-08-11
(§9, decision 3); [ADR-0005](../org/adr/ADR-0005-household-allergen-sharing.md)
records that, so no future reviewer re-litigates it.

What has **not** changed: the household is still the boundary, the combined list
is still what the interface shows, and no allergen data of any kind becomes
public.

**SUPERSEDED 2026-12-12 (samtycke-namn), for shares under consent `v3`.** Retired
verbatim: "the combined list is still what the interface shows". For a `v3` share
"Vilka äter?" and the shopping-list reminder show the member's name with their
allergens (`namedConsentVersions`, `{'v3'}`); `v1` and `v2` shares are shown
without a name. The household is still the boundary and nothing becomes public.

---

## 5. Consultation

- A full stakeholder panel ran before the plan was written (Legal Counsel,
  Privacy/DPO, Security Architect, Product Manager, Database Administrator, plus
  a codebase-history pass). All returned *approve with conditions*; the
  conditions are the mitigations in §3 and the acceptance criteria in the
  implementation plan.
- **Art. 36 prior consultation with IMY:** likely not required — the mitigations
  reduce residual risk to low, with the two accepted Medium items above being the
  controller's own informed choices. The controller's call, recorded in §9.

---

## 6. Outcome (reviewed and agreed 2026-08-12)

- [x] Lawful bases confirmed (§1.5).
- [x] Consent wording approved (**Annex A**).
- [x] Privacy-policy clause approved (**Annex B**), to be applied to the shipping
      policy when the feature flag goes on.
- [x] R3 (later joiners see an earlier share) accepted.
- [x] R6 (dietary bundled, menu can narrow) accepted.
- [x] R8 decided — the export carries the requester's **own** share and consent
      record only; other members' shared lists stay out.
- [x] Residual risk accepted; feature cleared to build.

---

## 7. Linked artifacts

- Parent DPIA: [`family-rating-dpia.md`](family-rating-dpia.md)
- Later addendum, recipes in the household week and shared recipes:
  [`dpia-household-recipe-sharing.md`](dpia-household-recipe-sharing.md)
- Decision record: [`../org/adr/ADR-0005-household-allergen-sharing.md`](../org/adr/ADR-0005-household-allergen-sharing.md)
- Age floor: [`../org/adr/ADR-0001-minimum-age-floor.md`](../org/adr/ADR-0001-minimum-age-floor.md)
- Consent precedent: [`../org/adr/ADR-0003-household-diner-profiles.md`](../org/adr/ADR-0003-household-diner-profiles.md)
- Today's guessing behaviour and why it is accepted:
  `../architecture/ACCEPTED_DEVIATIONS.md` (BUT-1663 entry)

## 8. Engineering attestation

**PARTIAL (2026-09-15).** This document precedes the code by the controller's
instruction. What is built, with its evidence:

- Rules: `functions/src/__tests__/household-allergen-shares-rules.test.ts` (emulator).
- Account deletion and residual probe: the household-allergen-share scenarios in
  `functions/src/__tests__/account-deletion-cascade-own-account-data.test.ts`.
- Art. 15 export: the BUT-1693 case in
  `test/unit/services/account/data_export_service_test.dart`.
- R5 consent trail: the "consent audit trail" group in
  `test/unit/repositories/firebase/firebase_household_allergen_share_repository_test.dart`.

Open before the feature flag is switched on: R7's leave and removal triggers, the
household-join flow (sixth gate), the corrupt-row settings case (seventh gate), and
Annex B in the shipping privacy policy.

**2026-10-06 (BUT-2267).** The four items above are built, and so is R4's atomic
write; the evidence is in the STATUS entries under R4 and R7. Annex B is in
`assets/legal/privacy_policy_sv.md` §5.2 (version 1.4.0), its English twin and
`assets/legal/privacy_policy_*.md`. The flag's default is now on.

## 9. Controller decisions & sign-off

Decisions 1–4 were taken by Malin Gisslén on **2026-08-11**, before this document
was drafted, and are reproduced here because the assessment depends on them.
**SUPERSEDED 2026-09-15.** Retired verbatim: "Decision 5 is open." Decision 5 below
is dated 2026-08-12, and `FamilyExportManager.exportHouseholdAllergenShares` ships it.

1. **What is shared:** allergens **and** dietary choices, in one toggle — not
   allergens alone. Consequence assessed at R6.
2. **Who may read it:** everyone in the household, **including anyone who joins
   later**; the consent text must say so. Consequence assessed at R3.
3. **The parent DPIA's minimisation premise:** re-confirmed on the new facts —
   per-member storage, combined-list display. §4.
4. **Sequencing:** the papers come before the code. Nothing is built until this
   document, Annex A and Annex B are approved.
5. **Export scope — decided 2026-08-12:** a member's export carries their **own**
   shared list and consent record only. Other members' shared lists stay out,
   even though the requester's client can read them live: they are health data
   about other people, and Art. 15 does not reach them. This deliberately does
   **not** follow the shared-list and conversation export precedents
   (BUT-1732/1772/1798), which govern display names and shopping rows — the
   asymmetry is the decision, per Malin's recommendation-accepted "ja".

6. **Shopping-list reminders — decided 2026-11-24 (BUT-2494, ADR-0044):**
   shared lists count in the shopping-list reminder only under the new consent
   wording `v2`; a `v1` share stays menu-only until its member approves the new
   text. Children's and guests' diner profiles follow the same rule under a new
   guardian consent (`DinerProfile` `v2`, see the parent DPIA). No floor on the
   list (R9). *Since 2026-12-27 (Malin, BUT-2724) only a child's diner profile
   can hold allergies or diets, so wherever this document names a guest's diner
   profile as a source, a child's is meant.*

7. **Names with the allergies — 2026-12-12 (samtycke-namn):** consent wording `v3`
   replaces today's sharing text, and the member's name is always part of it;
   `v1` and `v2` shares keep counting as they do today and are shown without a
   name until the member approves `v3`. Name and allergy are shown in "Vilka
   äter?" and in the shopping-list reminder, and the promise that reminders are
   shown only to the household is kept and tested. Account holders aged 15–17
   may give the `v3` consent themselves (Kort 2, option A). The reminder reads
   "Laktos för Anna, välj laktosfri" (Kort 1, option A). The `v3` text, the
   renewal row, the Samtycken pointer and the policy paragraph are approved as
   written (Kort 3, option A). The residual risks R10–R12 and the granularity
   risk (R11, V10 b) are accepted.

- **Decision 7 reviewed & agreed:** ☑ Malin Gisslén (controller)
- **Date:** 2026-12-15

8. **Choices in the household's week — 2026-12-20 (H-56/H-57):** Malin chose on
   2026-12-06 that a household week's allergy choice shows with a name, and on
   2026-12-19 approved the sketch naming a child's diner profile ("Havremjölk åt
   Elsa") and showing "åt en i hushållet" otherwise. Only diner profiles and shares
   cause a choice (R13). The policy paragraph for version 1.54 is put to Malin on a
   card before the rules change merges. Residual risk R13 is accepted.

- **Decision 8 reviewed & agreed:** ☑ Malin Gisslén (controller), policy text approved as written; an adult's unshared allergy causes no choice (card "Nej, bara delade allergier")
- **Date:** 2026-12-20

- **Reviewed & agreed:** ☑ Malin Gisslén (controller)
- **Date:** 2026-08-12
- **Decision:** ☑ **Approved**
- **Conditions / notes:** the privacy-policy clause (Annex B) is applied to the
  shipping policy before the feature flag is switched on, not at merge time; the
  engineering attestation in §8 is filled in with the test evidence at that same
  moment. No other conditions recorded.

---

## Annex A — Consent copy (draft)

Swedish is the app's language; the English column is the `app_en.arb` mirror.
Butler voice: states the facts, no exclamation marks, no congratulation.

The quotation marks here are the SHIPPED code points (Swedish ”…”, English “…”), not
ASCII, so this annex can be compared byte-wise against the ARB — which is how a wrong
opening quote (the German low-9 „) reached the generated file once and was caught. Do not
normalise them back to `"`.

### The settings toggle

| | Svenska | English |
|---|---|---|
| Title | Dela mina allergier med hushållet | Share my allergies with the household |
| Subtitle, off | Hushållet gissar just nu åt dig | The household is guessing on your behalf |
| Subtitle, on | Hushållets meny räknar med dina allergier | The household's menu accounts for your allergies |

### The confirm dialog (shown when turning it ON)

**Current wording: `v3` (2026-12-12, samtycke-namn).** The `v2` and `v1` bodies
further down are RETIRED: shares given under `v2` keep counting for the menu and
the shopping list, shares under `v1` for the menu only, both without the member's
name. The `v3` body below is `householdAllergenShareConfirmBody` in the ARB files,
paragraph for paragraph, with the same code points; title and buttons are
unchanged.

**Amended 2026-12-26 (BUT-2488 del 5):** the sentence about dietary choices now
also names swaps on the person's own portion, which the household can choose.
Approved by Malin the same day (card "Ändra en mening i texten man godkänner när
man delar sina allergier?", "Ja, lägg till egen portion"). The version stays `v3`:
nobody new sees the list, and there are no users before the test group. Before the
amendment the sentence ended "planeras hela hushållets meny vegansk." / "the whole
household’s menu is planned vegan."

**Test group correction, 2026-12-30 (BUT-2784).** The decision of 29 December
restores the previous final sentence in both languages. Portion swaps are off
for this group. Check both texts again before enabling them. The audience and
stored fields remain the same. The December 26 entry above records the earlier
decision.

**Body v3 (SV):**

> Alla i hushållet får se vilka allergier och kostval du har angett, och att de är
> dina. Ditt namn visas tillsammans med dem.
>
> Det används så här: veckomenyn planeras runt dem, ”Vilka äter?” visar när en rätt
> innehåller något du inte tål, och inköpslistan påminner om varor som ofta
> innehåller något du undviker. I dag gissar Butlery åt dig – den räknar med fyra
> vanliga allergier och missar resten.
>
> Alla som är med i hushållet ser det, även de som är under 18 och de som går med
> senare. Påminnelserna på inköpslistan visas bara för hushållets medlemmar, aldrig
> för andra som har tillgång till listan.
>
> Kostval räknas som ett krav: delar du ”vegansk” planeras hela hushållets meny
> vegansk.
>
> Du kan sluta dela när som helst med ett tryck under Mitt hushåll. Då tas listan
> bort direkt, och menyn går tillbaka till att vara försiktig åt dig.

**Body v3 (EN):**

> Everyone in the household can see the allergies and dietary choices you have
> entered, and that they are yours. Your name is shown with them.
>
> They are used like this: the weekly menu is planned around them, “Who’s eating?”
> shows when a dish contains something you can’t eat, and the shopping list reminds
> you about items that often contain something you avoid. Today Butlery guesses on
> your behalf – it assumes four common allergies and misses the rest.
>
> Everyone in the household sees this, including members under 18 and anyone who
> joins later. Shopping list reminders are only shown to household members, never
> to anyone else who has access to the list.
>
> Dietary choices count as a requirement: if you share “vegan”, the whole
> household’s menu is planned vegan.
>
> You can stop sharing at any time with one tap under My household. The list is
> removed immediately and the menu goes back to being cautious on your behalf.

**Renewal (a member whose share is `v1` or `v2`):** the settings row shows "Ny
text: hushållet ser vems allergierna är. Tills du godkänner delar du som förut,
utan namn." / "New text: the household sees whose allergies they are. Until you
approve it, you share as before, without your name.", with the action "Läs och
godkänn" / "Read and approve". It opens the same dialog; confirming withdraws the
old share and grants a new one under `v3`. If the new one cannot be saved after the
old one was withdrawn: "Det gick inte att godkänna den nya texten. Din lista delas
inte just nu – slå på delningen igen för att försöka på nytt." / "Could not approve
the new text. Your list is not shared right now – turn sharing on again to try
again." The row is neutral and optional: no notification, no reminder, and `v1`
and `v2` never stop counting on their own.

**Retired `v2` text (current 2026-11-24 to 2026-12-12; kept as the record of what
`v2` shares agreed to).** Its sentence "Ingen ser vilken allergi som är vems, inte
heller i påminnelserna" stays true for `v2` shares, which the app shows without a
name.

**Body v2 (SV):**

> Hushållet får se vilka allergier och kostval du har angett, så att veckomenyn
> kan planeras runt dem och inköpslistan kan påminna om varor som ofta innehåller
> dem. I dag gissar Butlery åt dig – den räknar med fyra vanliga allergier och
> missar resten.
>
> Alla som är med i hushållet ser listan, även den som går med senare.
>
> Listan visas som en gemensam lista för hela hushållet. Ingen ser vilken allergi
> som är vems, inte heller i påminnelserna, som bara visas för hushållets
> medlemmar och aldrig för andra på en delad inköpslista.
>
> Kostval räknas som ett krav när menyn planeras: delar du ”vegansk” planeras hela
> hushållets meny vegansk.
>
> Du kan sluta dela när som helst. Då tas listan bort direkt, och menyn går
> tillbaka till att vara försiktig åt dig.

**Body v2 (EN):**

> Your household can see the allergies and dietary choices you have entered, so
> the weekly menu can be planned around them and the shopping list can remind you
> about items that often contain them. Today Butlery guesses on your behalf – it
> assumes four common allergies and misses the rest.
>
> Everyone in the household sees the list, including anyone who joins later.
>
> It is shown as one combined list for the whole household. Nobody sees which
> allergy belongs to whom, not in the reminders either, which only household
> members see and never anyone else on a shared shopping list.
>
> Dietary choices count as a requirement when the menu is planned: if you share
> “vegan”, the whole household's menu is planned vegan.
>
> You can stop sharing at any time. The list is removed immediately and the menu
> goes back to being cautious on your behalf.

**Retired renewal row (2026-11-24 to 2026-12-12, a member whose share is `v1`):**
"Godkänn den nya texten så räknas dina val även på inköpslistan" / "Approve the
new text so your choices also count on the shopping list", with the action
"Läs och godkänn". It opened the same dialog; confirming withdrew the `v1` share
and granted a new one under `v2`.

**Retired `v1` text (kept as the record of what `v1` shares agreed to):**

**Title (SV):** Dela din allergilista
**Title (EN):** Share your allergy list

**Body (SV):**

> Hushållet får se vilka allergier och kostval du har angett, så att veckomenyn
> kan planeras runt dem. Idag gissar Butlery åt dig — den räknar med fyra vanliga
> allergier och missar resten.
>
> Alla som är med i hushållet ser listan, även den som går med senare.
>
> Listan visas som en gemensam lista för hela hushållet. Ingen ser vilken allergi
> som är vems.
>
> Kostval räknas som ett krav när menyn planeras: delar du ”vegansk” planeras hela
> hushållets meny vegansk.
>
> Du kan sluta dela när som helst. Då tas listan bort direkt, och menyn går
> tillbaka till att vara försiktig åt dig.

**Body (EN):**

> Your household can see the allergies and dietary choices you have entered, so
> the weekly menu can be planned around them. Today Butlery guesses on your
> behalf — it assumes four common allergies and misses the rest.
>
> Everyone in the household sees the list, including anyone who joins later.
>
> It is shown as one combined list for the whole household. Nobody sees which
> allergy belongs to whom.
>
> Dietary choices count as a requirement when the menu is planned: if you share
> “vegan”, the whole household's menu is planned vegan.
>
> You can stop sharing at any time. The list is removed immediately and the menu
> goes back to being cautious on your behalf.

**Buttons:** `Dela` / `Avbryt` (SV), `Share` / `Cancel` (EN).

### The question when no allergies are chosen (Malin 2026-12-22, BUT-2606)

Shown after the consent dialog when the member's list has no allergens, and from
the row "Jag har inga allergier" for a member whose shared list has become empty.

> **Har du inga allergier?**
>
> Du har inte valt några allergier. Ska hushållet räkna med att du inte har några?
>
> Svarar du nej räknar hushållet med vanliga allergier åt dig, som för den som inte
> delar.
>
> [Nej] [Ja, jag har inga]

English:

> **Do you have no allergies?**
>
> You have not chosen any allergies. Should the household count on you having none?
>
> If you answer no, the household counts common allergies for you, as for someone who
> does not share.
>
> [No] [Yes, I have none]

### Turning it OFF

No confirm dialog — withdrawing a consent must never be harder than giving it
(Art. 7(3)). A confirmation line states what happened:

- **SV:** Din allergilista delas inte längre. Menyn är försiktig åt dig igen.
- **EN:** Your allergy list is no longer shared. The menu is cautious on your
  behalf again.

### The menu invitation (shown only to a member who has not shared)

- **SV:** Dina egna allergier delas inte — menyn gissar. **Dela**
- **EN:** Your own allergies are not shared — the menu is guessing. **Share**

---

## Annex B — Privacy-policy clause (draft)

Goes in **§5.2 "Valfria funktioner (kräver samtycke)"** of
`assets/legal/privacy_policy_sv.md` and its English twin, with the matching pair
in `docs/legal/`. Applied to the shipping policy **when the feature is switched
on**, not before — a policy that describes a feature nobody can use is its own
kind of inaccuracy. Drafted now so the text exists before the code, per decision 4.

**Svenska:**

> **Delade allergier i hushållet (om du har samtyckt):**
>
> Om du väljer att dela din allergilista med ditt hushåll får hushållets
> medlemmar — även de som går med senare — se vilka allergier och kostval du har
> angett, så att veckomenyn kan planeras runt dem. Uppgifter om allergier är
> hälsouppgifter och behandlas därför med stöd av ditt **uttryckliga samtycke
> (art. 9.2 a)**. Delningen är avstängd som standard, sker per person och kan
> återkallas när som helst; listan tas då bort omedelbart. Uppgifterna lämnar
> aldrig hushållet, delas aldrig med tredje part och ingår inte i något offentligt
> eller sammanslaget mått.

**English:**

> **Shared allergies within your household (if you have consented):**
>
> If you choose to share your allergy list with your household, its members —
> including anyone who joins later — can see the allergies and dietary choices
> you have entered, so the weekly menu can be planned around them. Allergy
> information is health data and is therefore processed on the basis of your
> **explicit consent (Art. 9(2)(a))**. Sharing is off by default, is per person,
> and can be withdrawn at any time, upon which the list is deleted immediately.
> The data never leaves your household, is never shared with third parties, and
> is not part of any public or aggregated figure.

**Addition for consent `v3` (2026-12-12, samtycke-namn).** Goes after the paragraph
above in `assets/legal/privacy_policy_sv.md` and `_en.md` (version 1.50), with the
reminder paragraph's "säger aldrig vems allergin är" / "never says whose allergy it
is" replaced by the naming sentence below it, and the withdrawal row of the rights
table pointing to Mitt hushåll.

**Svenska:**

> Har du delat med den nyare samtyckestexten, eller godkänt den i efterhand, visas
> ditt namn tillsammans med dina allergier, även för medlemmar som är under 18 år.
> Hushållet ser då i ”Vilka äter?” när en rätt innehåller något du inte tål, och
> påminnelserna på inköpslistan kan nämna dig. Har du delat med en äldre text visas
> dina allergier utan ditt namn tills du godkänner den nyare. Den som har eget konto
> och är 15–17 år kan själv dela.
>
> (Påminnelser:) Den kan nämna en hushållsmedlem som har delat med den nyare
> samtyckestexten, till exempel ”Laktos för Anna, välj laktosfri”. Barns och gästers
> matprofiler och delningar med en äldre text nämns aldrig med namn.

**English:**

> If you shared with the newer consent text, or approved it later, your name is
> shown with your allergies, also to members under 18. The household then sees in
> “Who’s eating?” when a dish contains something you can’t eat, and the shopping
> list reminders can name you. If you shared with an earlier text, your allergies
> are shown without your name until you approve the newer one. Account holders aged
> 15–17 can share for themselves.
>
> (Reminders:) It can name a household member who shared with the newer consent
> text, for example “Lactose for Anna, choose lactose-free”. Children's and guests'
> diner profiles and shares made with an earlier text are never named.
