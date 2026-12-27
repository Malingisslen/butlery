# Mat som står före listan i ett recept på en rad (BUT-2742)

## Orsak (mätt på main, b308ec0a)
- `Jordnötter. 2 dl mjölk 3 dl vetemjöl …` ger redan en rad med jordnötter sedan #2106.
- Kvar är resten av inledningen. `RunOnListedRows.add` tar bara stycket närmast listan, och
  `_overRow` bara maten det stycket slutar med. Det här läses som fritt från nötter eller skaldjur:
  - `Jordnötter. God kaka. 2 dl mjölk …` och `Räkor. Mandel. 2 dl mjölk …`
  - `En underbart god kaka med mandel som hela familjen älskar  2 citroner  3 dl vatten …`
    (dubbla blanksteg, emoji eller punkt mellan)
-

## Ändring
1. `run_on_listed_rows.dart` sparar det som står före listan på receptets första rad, och nya
   `foods_over_list.dart` säger vilken mat där som ingen rad har. Ren mat ("Hackade jordnötter") blir en rad
   som den är skriven, i en mening blir bara matens namn en rad.
2. `run_on_recipe_text.dart`: `split` lämnar ut det, bara när texten saknar ingrediensrubrik.
3. `text_import_strategy.dart`: lägger de raderna överst, sist av allt, efter att alla andra rader
   är klara. Ingen rad som finns i dag kan alltså försvinna eller byta ordning.

## Gränser
- Bara mat på samma rad som listan. En titel på egen rad rörs inte (Malins fråga).
- Inte när texten har en ingrediensrubrik: då är det som står före en titel.
- Inte för texter under inlägg och videor, och inte "Innehåller jordnötter" eller "Allergener: …"
  (Malins beslut 2026-12-22, FO-22).
- Inte "utan mjölk" och "glutenfri", som annars skulle bli INNEHÅLLER.

## Router
`python tools/stakeholder_router.py --json lib/services/import/text_import_strategy.dart
lib/services/import/post_text/run_on_recipe_text.dart`: tier single (Data / Integrations, FinOps,
Monetization), inga high-stakes-träffar. Villkor: ingen AI, inga nya läsningar eller skrivningar.

## Klart när
- Test med utslag (INNEHÅLLER, aldrig FRITT) för fallen ovan i alla skiljetecken.
- Undantaget `_isTalkOnly` i `run_on_lost_food_test.dart` är borta.
- Slumptexter: varje rad från före ändringen finns kvar i samma ordning.
- `test/import_gate` och textimportens tester går igenom med oförändrade golv.

## För Malin
Klistrar man in ett recept där allt står på en rad kunde mat som nämns först, till exempel
"Jordnötter. God kaka. 2 dl mjölk …", hamna bara i namnet. Då sa appen att receptet var fritt från
jordnötter. Nu blir den maten en egen rad bland ingredienserna. Ibland blir det en rad för mycket,
till exempel "kycklinggryta", och den kan man ta bort.

## Tillägg: rätternas egna namn (lead, 2026-12-27)
- Samma vara i två böjningar blir en rad (`DishNameAllergens.stemOf`).
- Rättens eget namn blir ingen rad när raderna redan har det den är gjord av och varje allergen i namnet.
- "X istället för Y" ger ingen rad för Y när Y saknar allergen.
