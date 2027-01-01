# BUT-2693: skafferiet dras för den mängd man lagade

Källa: koordinatorns uppdrag 2026-12-25, en lucka efter R-87 (Malin 2026-12-24).
Rollroutern: `single` (tillgänglighet, varumärke), inga känsliga delar. Inga nya läsningar.

Orsak: `CookedFinishFlow.run` får bara receptsidans `currentPortions`, som alltid är 1 för ett
recept utan portioner, och `CookingModeExit.finished` bär ingen mängd. Från Hem skickas null.
Återskapat rött i `test/views/flows/cooked_amount_to_pantry_test.dart`.

- [x] `CookedAmount` (portioner eller satser). Klart i lagningsläget lämnar tillbaka den i
      stället för `CookingModeExit.finished`; receptsidan och Hem skickar den vidare.
- [x] "Lagat idag" på receptsidan skickar portioner och satser.
- [x] `CookedPantryPlan.of` räknar med satsen när receptet saknar portioner.
- [x] Lagningsläget får portionerna som valts för hand på receptsidan (granskningsfynd: det
      öppnade på hushållets antal och visade fel mängder redan före ändringen).
- [x] Arket säger "för 40 bullar" eller "för 2 satser" i stället för "för 1 portion".
- [x] Matlådefrågan ställs inte för ett recept utan portioner: ingen vet hur många det räcker till.
- [x] Test: receptsidan, lagningsläget, Hem, planen, arket. Rad R-87 och arbetsflödeskartan.

Utanför: "Hur gick veckan" räknar varje rätt efter receptets egna portioner, som bestämt.

## Till Malin
När du lagat dras skafferiet för så mycket du faktiskt lagade, också om du ändrade mängden i
lagningsläget eller började från Hem.
