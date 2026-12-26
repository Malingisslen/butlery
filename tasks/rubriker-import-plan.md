# Rubriker som "Fyllning" behålls från foto och inklistrad text

Beslut: Malin 2026-12-25 23.05, kort "Ja, behåll rubrikerna". Samma väg och vyer som länkar redan har
(`RecipeIngredient.section`, `IngredientDisplayRow`). Ingen ny lösning.

## Orsak
- **AI:n:** appen bär `section` hela vägen till det sparade receptet. Regeln till AI:n
  (`INGREDIENT_GROUP_RULE`) visar bara rubriker med kolon ("Deg:", "Fyllning:"). I provet stod
  "Fyllning" utan kolon, och rubriken försvann. Att regeln är orsaken är ett antagande tills provet
  i testmiljön är gjort.
- **Texten som sparas efter AI-läsning** (`recipeToReviewText`) saknar rubriker, portioner och Ger.
  Den läses om när ett utkast återställs eller när en sida läggs till eller tas bort. Då försvinner
  de, också när sidan har flera recept.
- **Telefonens läsning och inklistrad text:** en rubrik utan kolon grupperar inget (D3 i BUT-2242).

## Vägval
- Utkastet och sidan minns de recept AI:n läste (`PhotoPage.ai`, `PhotoImportDraft.aiRecipes`) och
  visar dem igen, i stället för att läsa om deras text. Att skriva rubriker och portioner i texten
  förkastades i granskningen: "4 portioner" över nästa recept kan få delaren att ta en ensam rad
  ("Smör") för en ny titel och kasta raderna under.
- AI-regeln ändras för alla vägar som delar den (foto, handstil, text, tal). En egen regel per väg
  skulle låta dem glida isär.
- Svagaste punkten: AI:n kan ta en matvara utan mängd ("Smör") för en rubrik. Då försvinner en
  ingrediens, och en allergen med den. Regeln säger därför uttryckligen att en matvara är en
  ingrediens, och det provas i testmiljön.

## Del 1 (nu): AI:n och den sparade texten
1. `functions/src/llm/gemini-client.ts`: `INGREDIENT_GROUP_RULE` gäller rubriker med och utan kolon,
   och en matvara på egen rad är en ingrediens. `PROMPT_VERSION` 4.5.0 och en post i
   `functions/src/llm/PROMPT_CHANGELOG.md`.
2. `lib/services/parsing/food_heading_rows.dart` med `allergen_food_names.dart`: kommer en matvara
   ("Smör", "Räkor", "Rivet ost") tillbaka bara som rubrik blir den en rad igen, om ingen rad är
   samma matvara. Vid tvekan en rad för mycket. Ett test går igenom hela ingrediensregistret.
   Används av foto (`llm_enhancement_service.dart`) och länk/text (`llm_tier.dart`). Gäller AI:ns
   svar; textvägens "Räkor:" förblir rubrik (BUT-2626).
3. `photo_page.dart`, `photo_import_read_mixin.dart`, `photo_import_draft.dart`,
   `photo_import_draft_mixin.dart`, `photo_import_viewmodel.dart`, `photo_ai_recipes.dart`: recepten
   följer med sidan och utkastet. Läste telefonen någon av sidorna går allt genom texten som förut.
   Utkastet ligger bara på telefonen, som i dag.

Kvar: en rätt eller sås som kan vara både rubrik och köpt vara ("Köttbullar", "Tzatziki") läses som
rubrik när AI:n säger det, och en matvara utan allergen som registret men inte `namesFood` kan.

## Del 1b (2026-12-26, efter första provet i testmiljön): fotosvaret måste ange grupp
Provet med 4.5.0: portioner, Ger och alla rader rätt på tre påhittade foton, "Till servering" kvar,
men "Deg", "Fyllning" och "Smet" borta. Ingen kod på vägen tar bort en grupp, så AI:n lämnade fältet
tomt. Villkoret "testmiljön före produktion" är alltså inte uppfyllt för 4.5.0.
- `functions/src/llm/gemini-client.ts`: i fotosvaret är `section` obligatoriskt (null tillåtet) och
  frågas först, båda fotoinstruktionerna säger hur det fylls i, och ordet "null", "none" eller
  "ingen" i stället för ett tomt värde blir ingen rubrik. `PROMPT_VERSION` 4.6.0 och en post i
  ändringsloggen. Textens schema och svarstaket på 4000 tokens är oförändrade.
- Nytt prov med samma tre foton, ett foto utan rubriker och ett med en rubrik som inte står i
  instruktionen ("Kolasås"). Först därefter produktion.
- Panelens villkor ovan gäller oförändrat: samma modell, region, data och antal anrop.
- Inga öppna frågor som ändrar bygget. Antagande: modellen följer ett obligatoriskt fält bättre än
  ett valfritt; provet avgör.

## Del 2 (BUT-2699 är inne): telefonens läsning och inklistrad text
4. En produktionsfil: `lib/services/import/text_import_strategy.dart`. Raderna får ett eget fält,
   `shown`, för rubriken som visas. `section` och `part`, som styr dubbletter och ihopsatta rader, är
   orörda, så den platta listan som allergimärkningen läser är densamma som före ändringen.
   - `shown` följer kolonrubriken som i dag. En rubrik utan kolon som `_isPartHeading` känner igen
     sätter `shown` till texten som den är skriven, när raden varken blev ingrediens eller steg.
   - Metodord ("servera", "tillagning", "woka ihop"), "Till sist" och "Till fyra personer"
     grupperar aldrig. "Till ..." grupperar bara när raden under är mat.
   - En rubrik som står kvar som rad ("Kolasås", D2) är rubrik också när en rad med mängd står
     under. Formuläret kan inte avsluta en grupp, så raderna hamnade annars under rubriken ovanför. En köpt sås ("Sojasås") är en vanlig rad.
   - D3 (rubrik utan kolon grupperar bara för länkar) ersätts i båda avvikelsefilerna.
   - Bevis: konformitetstestet, `short_ingredient_rows_test.dart`, nya fall för varje punkt ovan,
     `rows_never_disappear_test.dart` orört grönt, och testrecepten före och efter (de 35
     sidor som gick att hämta): samma platta lista rad för rad.

## Acceptanskriterier
- Ingen ingrediens försvinner: samma platta lista före och efter, i konformitetstestet och på
  korpusen. 
- Ett ord som är mat ("Mjölk:", "Mjöl:", "Salt", "Parmesanost") är ingrediens som i dag.
- En sida med två recept: varje recept behåller sina egna portioner eller Ger, rubriker och rader,
  både direkt efter läsningen och när utkastet återställs.
- Inga nya AI-anrop, ingen ny data till Google, inga nya Firestore-läsningar.
- Testmiljön före produktion: foto med "Fyllning" utan kolon, foto med en matvara utan mängd på egen
  rad, foto med två recept med olika portioner.
- Driftsättning med ifylld `functions_only`, aldrig allt.

## Verifiering
`photo_import_ai_recipes_test.dart` (rubriker, portioner och Ger per recept direkt, ur utkast och när
sidor flyttas), `ingredient_conversion_test.dart`, `llm_tier_test.dart`,
`ingredient-section-schema.test.ts`, korpussviterna i del 2, `flutter analyze --fatal-infos`. Prov i
testmiljön, även en länk som går till AI:n, efter kontroll att inget dokument i `system/prompts` går
före. Driftsätt `structureRecipe,ocrRecipeImage`. Tillbaka: ny version med den gamla regeln.

## Granskning
Panelen (nio roller, en granskare) 2026-12-26: villkoren om delaren, matvaror som rubrik,
ändringsloggen och namngivna tester är inarbetade ovan. Juridik, dataskydd, kostnad och leverantör:
inga villkor, samma modell, region och antal anrop.

## Sammanfattning för Malin
Delrubriker som "Deg" och "Fyllning" följer med när du fotar eller klistrar in ett recept, precis som
för länkar. Portionerna följer med för varje recept, också om du lämnar sidan och kommer tillbaka.
Det kostar inget extra. Risken är att en matvara utan mängd tas för en rubrik; det provas i
testmiljön innan det går ut.
