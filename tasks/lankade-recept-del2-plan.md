# Inbakade delrecept, del 2: datamodell och allergisäkerhet (BUT-2518/2519)

Hela planen: `tasks/lankade-recept-plan.md` (kopia av /mnt/project-files/lankade-recept/plan.md).
Malin godkände mockupen 5 dec 2026; koordinatorn gav klartecken för del 2 samma dag.
Router: `single` (Data/ML, Product, Vendor), körd 5 dec på del 2:s filer.

## Byggs

1. `EmbeddedPart` (ny modell, `lib/models/recipe/embedded_part.dart`): rubrik, `sourceRecipeId?`,
   `sourceTitle`, `scale` (0,5/1/2), `sourceIngredients`/`sourceInstructions` (radkopia),
   `sourceFingerprint?`, `status` (`ready`/`missing`). Okänd eller trasig status läses som
   `missing` (fail closed).
2. `RecipeCore`: `instructionSections` (List<String>?, rubrik per steg, fel längd = inga rubriker)
   och `embeddedParts` (List<EmbeddedPart>?). Konstruktor, copyWith, toJson/fromJson (lokal
   cache), toFirestore/fromMap. Getter `hasMissingParts`.
3. Säkerhetsregeln, en gemensam funktion (`MissingPartGuard`), används av:
   - skrivledet: `TaggingPipelineRunner.run` gör varje `free` till `unknown` och sätter `isPartial`;
   - läsledet: `AllergenVerdict._resolve` (trusted och manuell `free` blir `unknown`, manuell
     `contains` står kvar), `TagEditingService.getEffective*Status` (receptlistans filter),
     `RecipeSearchMatcher` (fri-taggar i sökning);
   - `MenuService._passesGlobals`: ett recept utan `tagResult` släpps inte igenom ett
     "utan X" för veckan om en del saknas. Undantaget skrivs in i båda avvikelsefilerna.
4. Fält följer med/stryks: främmande kopia i `recipe_factory.dart` (länk, radkopia och avtryck
   stryks, status och rubrik följer med); offentlig kopia `public-recipe-copy.ts`
   (`instructionSections`, delarnas rubrik + status, inget id) och appens läsare av den;
   receptformuläret; export (test bevisar att fälten kommer med).
5. Mängd: `RecipeIngredient._parseAmount` läser "½" via `QuantityParser`.

## Ändrat mot huvudplanen efter panel och läsning

- Skrivledet ligger i `TaggingService`, på runnerns resultat oavsett vilken väg den
  tog, och på importförhandsvisningen (`generatePhase1Preview`).
  `isPartial` sätts inte: den betyder tidsgräns i mätningen.
- Taggar: taggaren lägger inga "fri från"- eller kosttaggar i `tags` (bara status-kartorna),
  så det finns inget taggled att skydda.
- Receptformuläret (`RecipeFormState.createRecipe`) bygger receptet på nytt vid varje
  sparning; det bär nu med båda fälten, annars tappar en redigering en saknad del.
- Offentlig kopia: appens läsare (`public_recipe_mapper.dart`) läser också fälten, så en
  kopia från en profil behåller "saknas".
- Skjuts upp: enheten "sats" i tolken (rör korpusmätningen, hör till del 1/5) och fälten i
  förslag till delade recept (förslaget går via realtidsmodellen; ägarens delar behålls
  redan vid accept genom `copyWith`, så det är säkert). Tas i del 4.
- Panel: router `single`. Data/ML (ägare av taggningen) satt; godkänd med villkor.
  Inlagda: vakten på varje väg runnern returnerar, manuell "fri från" vinner inte,
  `getEffectiveTagData` och sökningens överstyrning, oläsbara delar blir "saknas",
  `_passesGlobals` med SUPERSEDES-rad, testerna per läsväg. Avböjda: att alla läsare går via
  `AllergenVerdict` (skulle också ändra listfiltrets hantering av gammal taggning, egen
  fråga); ett arkitekturtest mot nya råläsare och ett omtaggningstest (hör till del 4/5 när
  något skriver delar); att tagga en "klar" dels rader (raderna ligger i rättens egna listor
  och taggas redan); att sänka en kopierad "klar" del utan rader (status är bara ursprung,
  taggningen läser raderna). `tagcheck` kördes inte: inget recept har delar, och testerna
  visar att recept utan saknade delar ger samma resultat som förut. Product, Vendor och övriga matchade bara på avvikelsefilen,
  menyfilen (en skärpning åt säkra hållet) och en allowlist i molnfunktionen; inga egna
  frågor kvar, därför inte sammankallade. Ingen säkerhetsträff från routern.

## Måste göras innan del 3 och 4 skriver fälten

Vägar som bygger ett recept utan `embeddedParts` och då tappar "saknas" (granskarens
fynd, inte öppnade i del 2): `RecipeSerialization.fromSimpleImport`/`fromCompressed`,
`backup_service.dart`, `shared_recipe.dart`, `shared_menu.dart`, `realtime_recipe.dart`,
`RecipeFactory.createPersonalCopy` (utan anropare), utkastet i formuläret
(`_serializeFormData`/`loadFromDraft`). Läsare som visar status utan vakten:
`collection_insights_card.dart`, `realtime_menu_analytics.dart`, `tag_result_display.dart`
utan `allergenStatusOf`. Ej öppnade alls: `trash_restore`, `queued_recipe_copy`,
`queued_recipe_conflicts`, `utils/recipe_merge`, `photo_recipe_merge`. Kontrollera också
`hasOnly` i `firestore.rules` för varje samling som håller en receptkopia (papperskorgen,
`overwritten_versions`, `shared_content`, `recipe_suggestions`, menyrätter via `toMenuDish`);
bara `recipes` är kontrollerad. Del 3/4 bär fälten genom dem eller visar
att de inte når en sparad rätt.

## Byggs inte här

UI, import-förslag, jämförelse med originalet (del 3–8). Inga nya Firestore-läsningar,
inga regeländringar (inga `hasOnly` på receptdokumentet; `tagResult` får inga nya nycklar).

## Bevis

Tester: modellens rundresa (Firestore + lokal cache), okänd status = saknas, regeln i
runner/verdict/menyfilter (per dag och vecka, med och utan `tagResult`)/listfilter/sökning,
manuell `free` vinner inte, manuell `contains` står, kopia/offentlig kopia/förslag/export,
"½ sats". Granskning: firebase-backend-security, cloud-functions-specialist, code-reviewer,
integration-reviewer enligt grindarna.

## Verifiering

- `flutter analyze --fatal-infos` på ändrade filer.
- `flutter test` på: `test/unit/models/embedded_part_test.dart`,
  `test/unit/services/tagging/missing_part_guard_test.dart`, `allergen_verdict_test.dart`,
  `tag_editing_service_test.dart`, `tagging_service_test.dart`,
  `test/unit/services/search/recipe_search_matcher_test.dart`,
  `test/unit/services/menu_service_test.dart`, `test/unit/models/recipe/recipe_factory_test.dart`,
  `test/unit/repositories/firebase/public_recipe_mapper_test.dart`,
  `test/unit/viewmodels/recipe_form_state_test.dart`, `test/unit/models/recipe_ingredient_test.dart`,
  `test/unit/services/account/export/content_export_manager_test.dart`.
- Molnfunktionen: `sync-public-recipe.integration.test.ts` mot Firestore-emulatorn, lint, build.
- Filstorlek: `recipe_unified.dart`, `recipe_form_state.dart`, `tagging_service.dart` och
  `menu_service.dart` står redan i `ACCEPTED_LARGE_FILES.md`; raderna räknas om. Vakten är en
  egen liten fil så att runnern (499) inte växer.
- Läsning av delar: `EmbeddedPart.fromRaw` läser fälten för hand med avsikt, så att allt
  oläsbart blir "saknas" (SerializationUtils ger tomma standardvärden, inte "saknas").
- Radering: fälten ligger i receptets eget dokument och raderas med det; export tar hela
  dokumentet (test).

## Sammanfattning för Malin

- Appen får plats att spara inbakade delar och kommer ihåg om en del saknas.
- Så länge en del saknas säger allergikontrollen "ej kontrollerat" för rätten: i receptet,
  i listans filter, i sökningen och i veckomenyn (både per rätt och "utan X" för hela veckan).
- En manuell "fri från" kan inte visas förrän delen finns; "innehåller" gäller alltid.
- Inget syns ännu för dig; ingen rätt har en saknad del förrän del 5 byggs.
- Risk: liten. Fälten är nya och frivilliga, inga regler i databasen ändras, inga nya
  hämtningar. Går att backa genom att ta bort fälten.
- Bygget gjordes direkt efter koordinatorns klartecken på den godkända planen; den här
  delplanen skrevs under bygget och panelens villkor lades in.
