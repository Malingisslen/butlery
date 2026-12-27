# `users/{uid}` subcollections — Art. 30 Record & Export Treatment

GDPR Article 30 record of processing for the personal `users/{uid}` subcollections the
account-deletion cascade erases, and their data-subject-access (Art. 15) export treatment.
Companion to `notification-analytics-retention.md`, `family-data-retention.md`,
`audit-logs-retention.md`, `signup-allowlist-retention.md` (the pre-sign-up guest list), `deep-links-retention.md` (short links), `report-evidence-retention.md` (the text copy of reported content) and `article-15-4-balancing-register.md` (what the export discloses about other people). Sources: BUT-1957 (2026-09-02), BUT-1992 (2026-09-03), BUT-1917/BUT-2018 (2026-09-09), BUT-1997 (2026-10-19).

Art. 30 records PROCESSING, not export status, so every collection below has a row here
whether or not it is exported.

## Collections with a live writer

| Collection | Contents | Purpose | Written by | Art. 15 |
|---|---|---|---|---|
| `ingredients` | The user's own ingredient entries | Their personal ingredient library | `firebase_user_ingredient_repository.dart` | **Exported** |
| `onboarding` | Progress flags through first-run setup | Resume onboarding where the user left off | `onboarding_progress_service.dart` | **Exported** |
| `acquisition` | source, medium, campaign, first-seen stamp; `countedAt` once the daily tally has counted it | Growth measurement (BUT-612) | `firebase_acquisition_repository.dart`; `countedAt` only by `functions/src/analytics/acquisition-counter.ts` | **Exported, unprojected** |
| `rate_limits` | Burst stamps (a timestamp and the key of the guarded write, bounded by the rules to expire within 4 days, ADR-0020), import usage counters, the AI cost ledger `llm_cost` (cost today and this month, BUT-2243), a one-time migration flag | Anti-abuse throttling; the per-user AI cost ceiling | `firebase_activity_event_repository.dart` and others; `llm_cost` only by `functions/src/middleware/llm_cost_ledger.ts` | **Exempt** |
| `counters` | Unread-badge totals over shared content | Render unread badges | — | **Exempt** |
| `report_throttle` | Cooldown between abuse reports | Anti-abuse throttling | `firebase_report_repository.dart` | **Exempt** |
| `recipe_source_texts` | One document per recipe imported from a link, id = the recipe's id: the page text the import read (`text`, bounded by `kMaxSourceTextChars` in the app and the same number in `firestore.rules`, email addresses, phone numbers, personnummer and street addresses replaced before it is kept) and a server `updatedAt` | Let the owner compare a recipe with the page it was read from ("Original"); only the owner can read it (källtext, ADR-0048) | `lib/repositories/firebase/modules/recipe_source_text_operations.dart`, after the recipe is saved; deleted by `onRecipeDeleted` and `onTrashItemDeleted` with the recipe's photos | **Exported**, paged, under the `user_recipe_source_texts` cap with a truncation note |
| `block_mirror` | The uids of everyone who has blocked this user, in one `current` document | Let `firestore.rules` refuse a blocked person's poll vote without a per-participant read of `blocks` | `sync-block-mirror.ts` (Admin SDK only; every client write is denied) | **Exempt** |
| `invited_recipes` | One document per recipe someone else invited the user to: a copy of its content without the owner's ratings, notes and personal tags, the owner's uid and display name, and what the user added themselves (`mine`: favourite, own tags, cook count) | Let an invited person read a recipe and follow the owner's changes (BUT-2660) | `functions/src/social/accept-recipe-invitation.ts` and `functions/src/recipes/sync-invited-recipes.ts`; only `mine` by its holder. Also erased with the owner's account | **Exported** as `invited_recipes`: title, owner, whether it is paused and `mine`, not the content |
| `public_recipe_stats` | One document, `saves`: per recipe the user shows on their profile, how many accounts hold a copy saved from it. No uid and no name of a saver | Tell the owner that a recipe they show is used (BUT-2525) | `functions/src/recipes/public-recipe-saves.ts` (Admin SDK only); read by its owner. The entry goes when the recipe stops being shown | **Exported**; the saver's own `copiedFromRecipeId` is in their recipes, as stored |
| `recipe_links` | One document per recipe the user has made an open link for, id = the recipe's id: the link's code, whether it is on, any reason the server stops it, the id of the report a moderator stopped it by, when it was made and when the owner last turned it on or asked for it | Show the owner their link and let them turn it off (BUT-681) | `functions/src/recipes/recipe-link-store.ts` (Admin SDK only); read by its owner. The half the page looks up: `recipe-links-retention.md` | **Exported** |

## Collections with no live writer

`category_memberships`, `connection_tests`, `unified_recipes`, the `users/{uid}/conversations`
SUBCOLLECTION, `users/{uid}/fcm_tokens`, `users/{uid}/rateLimits` (the pre-rename spelling of
`rate_limits`, exempt by inheritance — ADR-0011, BUT-2040), `users/{uid}/user_shared_menus` and
`users/{uid}/user_shared_shopping_lists`.

Nothing in `lib/` or `functions/src` writes these paths today. They stay in the cascade's
`subs` list because an account predating their removal can still hold rows, and by the
superset rule those rows would otherwise be reported as residual forever with no step able to
clear them.

Several are named after a live TOP-LEVEL collection holding different data —
`conversations` and `user_shared_menus` exactly, `fcm_tokens` one word off `user_fcm_tokens`.
Those top-level collections have their own export sections. Do not read the similar name as
the same data; that confusion is what BUT-1990 cost a round on.

## Removed collection

`conversation_memberships` — an inverse index of a user's conversations, written on every
participant-add. Removed 2026-09-17 (BUT-1850, Malin's call):
the client writer, the model and the `firestore.rules` block are gone, so no new row can be
created and no client could read one if it were.

Neither the cascade's `subs` list, its `EXPORT_EXEMPT` map nor the reset inventory names it
since BUT-2109 (2026-11-12), after butlery-prod measured 0 rows (measure-production run
43131610396).

Art. 15: no section, and no `data_minimisation` line names it — nothing is withheld, so there
is nothing to disclose.

## Lawful basis

Contract (Art. 6(1)(b)) for `ingredients` and `onboarding`: they are the service the user
signed up for. Legitimate interests (Art. 6(1)(f)) for `rate_limits`, `counters` and
`report_throttle` — service integrity.
Consent (Art. 6(1)(a)), the `analytics` purpose, for `acquisition` (BUT-1997): the app writes
the row only with that consent, and `onAcquisitionCreated` counts it only when
`users/{uid}/consent/current` has `purposes.analytics == true`. App versions from before
BUT-1997 write the row without checking consent; such a row is not counted.
Contract (Art. 6(1)(b)) for `recipe_source_texts`: the import the user asked for, kept for
their own comparison. The page can carry personal data of people other than the user beyond
what the scrub replaces; the Art. 14(5)(b) question for that text is open (ADR-0048).
Contract (Art. 6(1)(b)) for `recipe_links`: the link the user asked for.
Legitimate interests (Art. 6(1)(f)) for `block_mirror` too, on a different interest: the
safety of the person who placed the block, whose choice it enforces.
Legitimate interests (Art. 6(1)(f)) for `public_recipe_stats` and for `copiedFromRecipeId` on the
saver's recipe, the field it is counted from: `../legal/saved-copies-count-lia.md`.

## Retention

Erased on account deletion by `deleteUserSubcollections` in
`functions/src/account/cascade/user-subcollections.ts`.

A `recipe_source_texts` document is also deleted with its recipe: kept while the recipe is in
the trash, deleted when `onRecipeDeleted` or `onTrashItemDeleted` deletes the photos. A
trigger run that fails to delete it logs the failure and leaves the document until the
account is deleted.

`onAcquisitionCreated` counts `acquisition` into
`analytics/acquisition/daily/{date}`, a uid-free tally of integer counts under allowlisted keys.
Account deletion does not touch it and it has no TTL, so an
erased user's count stays; it is not in the Art. 15 export. The decision and its residuals are the
BUT-1997 entry in `docs/architecture/ACCEPTED_DEVIATIONS.md`.

`countUsage` keeps the same kind of tally in `analytics/allergyQuestions/daily/{date}`, with no row per
account behind it. The decision is the "answers to the allergy question" entry in the same file.

`block_mirror` takes TWO legs, because the uid appears in two places. Its own row is in
`deleteUserSubcollections`' list, which erases the leaving user's mirror — the list of who
blocked THEM. Their uid inside OTHER people's mirrors is a cross-user sweep,
`deleteBlockMirrors`, which is capped and DECLINES rather than truncating above
`MAX_MIRROR_SWEEP_ROWS`. Deleting only the first leg would leave the uid behind in every
mirror naming it.

⚠ `firestore.indexes.json` declares an `expireAt` TTL on collection group `ingredients`, and
a collection-group policy also covers `users/{uid}/ingredients`. No writer of the user's
library stamps `expireAt`, so nothing there is deleted; `firestore-ttl-policies.test.ts` fails
if one starts to (BUT-1996).

## Art. 15 export treatment

The three exported collections ship as the `account_subcollections` bundle section
(`PreferencesExportManager.exportAccountSubcollections`), each with an explicit row cap and
ownership-scoped through `FirebaseDataExportRepository._guardSelfExport`.

`acquisition` is exported UNPROJECTED, including the campaign name. That was Malin's explicit
call on 2026-09-03 against a product objection that it reads as surprising; the campaign name
must not be stripped later without reopening ADR-0011.

An exemption the subject cannot see is an undisclosed gap rather than a minimisation
decision (Art. 12(1), the BUT-1971 precedent), so each exempt collection names where its own
omission is disclosed.

`rate_limits`, `counters` and `report_throttle` are named in that section's own
`data_minimisation` text.

`block_mirror` is not, and that is a decision rather than an oversight. Its omission is
disclosed instead by the BLOCKS section's `data_minimisation` line, which tells the subject
that who has blocked them is left out and why (Art. 15(4)). **Malin's explicit call,
2026-09-09**, over the alternative of naming the mirror in the bundle: the bundle already
withholds that fact and says so, and enumerating our internal copies of it would tell the
subject we keep a list of who blocked whom — a disclosure nobody asked for, on the same fact
BUT-2018 exists to withhold.

`report_throttle` is exempt by **Malin's explicit call, 2026-09-17**, taken over exporting it.
It was not among the three questions ADR-0011 put to her on 2026-09-03 and was decided
separately; that ADR's 2026-09-17 section records what she was shown and what she was not.
Nor is it the same shape as `rate_limits`, despite sitting beside it: its doc id is the
REPORTED user's uid (`contentOwnerId`), where `rate_limits` ids are operation names. What
makes it exempt is that the reports themselves ARE exported (`reports` where
`reporterId == uid`, each already carrying `contentOwnerId`), so the throttle adds only a
derived recency stamp on top of rows the subject already receives.

## Top-level per-user documents

| Collection | Contents | Purpose | Written by | Art. 15 |
|---|---|---|---|---|
| `guest_quotas/{uid}` | For a guest (anonymous) account only: the import ids the app sent with each AI import, per import the open call count, the day it was charged and whether a call paid for the model, a total call count and an update stamp | Cap a guest at three AI imports (BUT-920) | `functions/src/llm/guest-import-quota.ts` (Admin SDK only; every client read and write is denied) | **Exempt**: app-generated ids and a count, no recipe content |
| `recipe_invite_members/{ownerId}_{recipeId}` | Who holds a copy of the owner's recipe, since when and through which group, and, per group invitation, how many it reached who are not listed by name | Keep the copies in step and show the owner whom they invited (BUT-2660) | The recipe invitation functions (Admin SDK only); read by the owner. An invited person's uid is removed when their account is erased | **Exported** to the owner as `recipe_invitations_sent` |

`recipe_invite_members` is erased by the step `recipe_invitations_owned`, and an invited person's uid
comes off it in `recipe_invite_seats`. `guest_quotas` is erased by the cascade's `guest_quota` step and by `cleanupInactiveGuests`, which runs the same
cascade for a guest account unused for 30 days.

## Household rows the cascade scrubs

These belong to a household, not to a user, and stay when one member's account is erased: the
cascade removes each uid that names the person and the name beside it, in households they are
in and households they left, and keeps the row. A sole member's household is deleted with
them. Full record: `family-data-retention.md`.

| Collection | Contents | Purpose | Written by | Art. 15 |
|---|---|---|---|---|
| `households/{hid}/lists/main` | The household list's head: a name and `updatedAt` | Holds the household's one shopping list (BUT-2561) | Any member (`firestore.rules`); no client delete | Not exported: it names nobody |
| `households/{hid}/lists/main/household_list_items` | One row per item: name, amount, unit, category, note, bought, the dishes it came from, and who added, bought and last changed it (uid and display name) | The household's shared shopping list | Any member who is signed in, not a guest and age-compliant, teens included | **Exported** in `family` for households the requester is a current member of, paged with a truncation flag, other members' names kept; not for a household they left (`article-15-4-balancing-register.md` rows 29, 30) |
| `households/{hid}/household_pantry` | One row per product: name, amount, unit, place, expiry date, note, staple flag, and the last writer (`updatedBy`) | What the household has at home (BUT-2491) | Any member as above, and `mergeOwnPantryIntoHousehold` | **Exported** as the list rows above |
| `households/{hid}/household_meal_boxes` | One box per cooked dish in the fridge or freezer: dish name, recipe id, place, date stored, count, planned takes, and the last writer (`updatedBy`) | What the household has cooked and kept (BUT-2486) | Any member as above, and `mergeOwnMealBoxesIntoHousehold` | **Exported** as the list rows above, at most 300 per household (`article-15-4-balancing-register.md` rows 31, 32) |
| `households/{hid}/dish_wishes` | One wish per dish for the next week: dish title, recipe id, recipe owner, who proposed it, which accounts and which children's diner profiles hearted it (`votedInBy`, `forProfileIds`), everyone who wrote it (`contributorUserIds`), when it was created | Dishes the household wishes for its next week (BUT-2561 del 6) | Any member as above; a child's heart by an adult only | **Exported** in `family` for households the requester is a current member of, without the document id, `recipeOwnerId` and `contributorUserIds` (`article-15-4-balancing-register.md` rows 33, 34). Unlike the rows above, erasure sets `proposedBy` to null, deletes a wish left without hearts and deletes every wish of the person's recipes; deleted 28 days after creation |
| `households/{hid}/household_away/{uid}` | One trip per member: their uid, the first and last day they are away, when it was written | That the member is away from home those days (BUT-2561 del 5b) | Only the member, teens included (signed in, not a guest, age-compliant, member); read by every member | **Exported** in `family` for households the requester is a current member of: their own trip (`from`, `to`) only; other members' trips are not exported. Unlike the rows above, leaving and erasure delete it; deleted by the weekly family sweep once `to` is before yesterday (Stockholm) |

## The invariant, and what holds it

EXPORT ⊇ DELETION: anything in the cascade's `subs` list must have been obtainable by its
subject first. Collections erased by their own tier steps are outside what this ranges over —
the sibling guard proves those have a DELETER, not an export. Held by `scenario_exportCoversEveryDeletedSubcollection` in
`functions/src/__tests__/account-deletion-cascade.test.ts`, which derives both halves from
source — the cascade's `subs` list and the export repository's
`.collection(users).doc(uid).collection(X)` chains — and reddens on any name that is neither
exported nor listed in `EXPORT_EXEMPT` with a written reason.

Its counterpart, `scenario_everyUserSubcollectionHasADeleter`, holds DELETION ⊇ WRITERS.

**Named residual:** that suite runs on a `functions/src` diff, while the change most likely to
break the invariant is Dart-only — a repository starting to write a new subcollection, or an
export section being deleted. Until the commit gate runs it on a `lib/` diff too, the guard is
asleep for exactly that case (BUT-2002).

A `recipe_links` document is also deleted when its recipe is deleted or gets members. One that the
server has stopped stays, closed, while the recipe exists or lies in the trash.
