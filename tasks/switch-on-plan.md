# Plan: slå på skannern och Butlery-betyget (Malin 2027-01-02)

"Jag vill att vi slår på allt vi har och bygger klart."

## Del 1, skannern (egen PR)
- [x] `enable_document_scanner` på i kodens förval. Remote Config kan stänga av.
- [ ] Remote Config i produktion står på "false" (avläst 2027-01-02): ändra till "true" när ändringen är inne och kön är fri.
- [x] Sidor som skannern själv kastar (iPhone) ger samma besked som övriga sidor över gränsen.
- [x] Mätkörningen mot produktionen skriver ut alla av/på-värden i Remote Config.
- [x] Fotouppdelning med layout: mätt, förvalet i koden lämnas av. Remote Config stod på "true" i produktion. Telefonmätningen avgör (BUT-2864).
- [ ] Prov med riktig kamera i nästa appversion (BUT-2863).

## Del 2, Butlery-betyget (egen PR, efter avläsningen av Remote Config)
- [x] `enable_pooled_ratings` står på "true" i Remote Config (avläst 2027-01-02). Servern läser bara det värdet.
- [ ] Servern: ett saknat värde betyder på, "false" stänger av, ett läsfel ger nytt försök som i dag.
- [ ] Appen: förvalet på.
- [ ] Receptsidan: betyget får plats i dagens faktarad och betygsark (R-59, R-86), inte i en egen rad ovanför.
- [ ] Inga gamla betyg räknas in (`backfillCanonicalRatings` körs inte, Malin 2026-11-13).
- [ ] Uppdatera `docs/deploy/pooled-ratings-golive.md`.

## Open questions
No architecture-changing unknowns — assumptions: policytexten om det gemensamma betyget (5.3) är
publicerad, och de index och funktioner som krävs ligger i produktion sedan november 2026.

## För Malin
Skannern hjälper dig att fota recept rakt. Butlery-betyget visar vad andra tycker om samma rätt när
minst fem har röstat. Inga sparade uppgifter ändras eller raderas.
