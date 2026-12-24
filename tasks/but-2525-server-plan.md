# BUT-2525 part 1: the server half of "friends' new recipes in Flöde"

Status: approved by Malin 2026-12-24 (plan, sketch and policy text). Full plan:
project file `but-2525/plan.md`, sections B part 1, C and F. The stakeholder panel
(`full-panel`, the tier the router returns for these paths) reviewed that plan on
2026-12-24; its findings are folded into the criteria below.

## Steps

- [x] `functions/src/recipes/published-activity.ts`: the row
  `activity_events/published_{uid}_{yyyymmdd}` (pure helpers).
- [x] `sync-public-recipe.ts`: `publishedAt` on the copy, the row and the saves
  entry in the same transaction as the copy.
- [x] `functions/src/recipes/public-recipe-saves.ts`: counts the people who saved
  a public recipe into `users/{uid}/public_recipe_stats/saves`; a step of
  `handleRecipeWritten`, thrown last.
- [x] `firestore.rules`: `published` rows are the server's; the stats are read by
  their owner only.
- [x] `firestore.indexes.json`: collection-group index for the count.
- [x] Erasure (`copiedFromRecipeId` goes with `copiedFromUserId`; stats
  subcollection), reset lists, Art. 15 export.
- [x] App data half only: `RecipeOrigin.copiedFromRecipeId`, sent by "Spara" from a
  profile copy.
- [x] Tests from section F that concern the server, the rules and the origin.
- [ ] Deploy: indexes, functions by name, rules; staging first.

## Acceptance criteria

- No row and no count for a minor, a guest, a shared recipe, a hidden profile (no
  new row) or an account under erasure.
- Row gone or shortened whenever the copy goes, whatever the reason.
- Repeated or concurrent deliveries give the same result.
- Late events after an erasure recreate nothing.
- A client can neither create nor change a `published` row, nor take its id.
- The owner sees a number, never who; no list of savers is stored.
- A failed count never stops a recipe from leaving the profile.
- No existing data is rewritten; copies from before the change get no row.

## Verification

Emulator suites for the sync, the count, the rules and the erasure; unit tests for the
origin; `flutter analyze`; staging run before production.

## What this means in plain language

- När någon publicerar ett recept på sin profil skriver servern en rad som vännernas
  Flöde kan visa. Raden försvinner när receptet slutar visas.
- Servern räknar hur många som har sparat ett publikt recept. Ägaren ser antalet,
  aldrig vilka.
- Inget syns i appen förrän appdelen är byggd.
- Inga befintliga recept eller konton ändras.

## Tillägg efter granskningen (24 dec)

En app som inte känner till raden visar den som "lagade". Därför skrivs nya rader först när
`system/config.publishedFeedEnabled` är `true` på servern (saknas = av). Den slås på när appversionen
med del 2 är den som används. Räkningen "Sparat av" och publiceringstiden väntar inte på den.
Vid driftsättning ska det nya indexet vara färdigbyggt (READY) innan funktionerna går ut, annars väntar varje nytt recept på profilen tills det är klart.
