# Ta bort den gamla listdelningen under "Delat med mig" (2026-12-25)

Beslut: Malin 2026-12-25, beslutskortet "Ta bort den gamla listdelningen under 'Delat med
mig'?" → "Ta bort den". Kortets text: "Fliken för inköpslistor där och dess oanvända kod
försvinner, och listor delas som i dag med inbjudan."

## A. Val som kan ändras

1. **Hela läskedjan tas bort, inte bara fliken.** Knappen som skrev en engångsdelning finns
   inte längre i appen (`ShoppingShareViewModel` har ingen vy). När fliken går har kedjan
   bakom den ingen användare kvar: `SharedShoppingViewModel`, `SocialShoppingCoordinator`,
   `FirebaseSharedShoppingRepository` med tre delförråd och modellen `SharedShoppingList`.
   Alternativ: behålla dem oanvända. Kostnad: en oanvänd väg som fortfarande kan skriva
   listdelningar (`BaseSocialCoordinator.shareWithFriends`).
2. **Gruppsidans räknare "Delade listor" står kvar** (MS-15, "Tre rutor, som i dag"). Den
   läser `shared_content` direkt och får inga nya listor. Att ta bort den är ett eget beslut.
3. **Ingen data raderas.** Regler, serverfunktioner, kontoradering och dataexport är orörda,
   så listor som redan delats raderas och exporteras som förut.

Svagaste punkten: en lista som redan delats på det gamla sättet kan inte längre döljas eller
slutas dela i appen. Testgruppen har inte börjat, så ingen användare bör ha en sådan.

## B. Ordning

- [x] Vyerna: kortet bort, `SharedContentFilter` får två värden, tomlägen och åtgärder för
      listor bort.
- [x] Koordinatorn, sökningen och `SocialSharingViewModel`: listgrenarna bort.
- [x] Skrivaren: `ShoppingShareViewModel`, `ShoppingSocialShareModule`, `sharing` och
      facadens sociala metoder bort; konstruktorparametrar som blir oanvända bort.
- [x] Läskedjan enligt A1 bort, med registreringarna i `social_module.dart`, efter att varje
      anropare sökts fram.
- [x] Tester: egna testfiler bort; blandade tester tappar bara listdelen.
- [x] Vakter: `shares-sent-keys.test.ts` (bara den skrivaren), sökvägen i
      `cloud-functions-unit.yml` (båda listorna), B-57 (två flikar), listorna i
      `test/architecture`, `scripts/test_real_time_baseline.txt`.
- [x] Texter: ARB-nycklar som ingen läser bort i sv och en, l10n byggs om.
- [x] Dokument: daterad SUPERSEDES i avvikelselistorna, `ACCEPTED_LARGE_FILES.md`,
      `FEATURE_INVENTORY.md`, vykatalogen, kartan, raden i `docs/loften/mersocialt.md`.

Rörs inte: `firestore.rules`, `functions/src` utom testfilen ovan, kontoraderingen,
exporten (`SHARE_SENT_KEYS` med), regel-, gräns- och gästtesterna för samlingarna,
samarbetslistor och inbjudningar.

## C. Så vet vi att det är klart

- `flutter analyze --fatal-infos` rent.
- Tester: `test/views/social/shared_with_me_view_test.dart` (två flikar, ingen Listor),
  `test/unit/viewmodels/shared_content/`, `test/unit/viewmodels/universal_share_dialog_viewmodel_test.dart`
  (en lista delas fortfarande med inbjudan), `test/unit/services/unified/`,
  `test/unit/repositories/firebase/`, exporttesterna, `test/architecture/`.
- `shares-sent-keys.test.ts` och `node tools/check_loften.mjs`.
- `git grep` på de borttagna namnen ger bara historik och skyddade tester.
- Provbilderna `delat_med_mig_{light,dark}` ändras och görs om av arbetsflödet, inte lokalt.

## Vad det betyder i klartext

- Under "Delat med mig" finns två flikar: Recept och Menyer. Fliken Listor försvinner.
- Inköpslistor delas som i dag: du bjuder in någon till listan och ni använder samma lista.
- Sökningen under "Delat med mig" letar bara bland recept och menyer.
- Inget som är sparat raderas. Raderar någon sitt konto försvinner gamla delningar som förut,
  och de följer med när man hämtar sina uppgifter.
- En lista som delats på det gamla sättet går inte längre att se där. Ingen testar appen än,
  så det bör inte märkas.
- Gruppsidans ruta för delade listor är kvar tills du säger annat.
- Risken är liten, och ändringen går att ta tillbaka.
