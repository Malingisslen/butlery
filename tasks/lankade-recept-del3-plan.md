# Inbakade delrecept, del 3: visa delar (BUT-2518/2519)

Huvudplan: `tasks/lankade-recept-plan.md` (del 3). Del 2: `tasks/lankade-recept-del2-plan.md`.
Malin godkände mockupen 5 dec 2026; koordinatorn gav klartecken för del 3 samma dag.
Router (körd 5 dec på del 3:s filer): `single`, panel Accessibility Specialist och
Creative Director / Brand Lead; inga högriskträffar. Deras villkor är inlagda som krav nedan.

## A. Måste göras innan del 3 skriver fälten (från del 2-planen)

Test först för varje väg, sedan fixen.
1. Bär båda fälten: återställning av säkerhetskopia (`backup_service.dart`), utkastet i
   formuläret (`_serializeFormData`/`loadFromDraft`, utan att "osparade ändringar" ändras),
   `shared_recipe.dart` och `shared_menu.dart` (läsning av ögonblicksbild),
   `fromSimpleImport`/`fromCompressed`, båda `createPersonalCopy`, realtidsläsaren.
2. Sammanslagning (`utils/recipe_merge.dart`, `photo_recipe_merge.dart`): alla delars
   `embeddedParts` följer med; `instructionSections` slås ihop i takt med stegen.
3. Läckor till andra: `queued_recipe_copy.dart` (kopia till annan användare) och
   `toMenuDish` (menyrätter som andra läser) får `withoutSourceLink()`; status `saknas`
   följer med.
4. Läsare utan vakten: `collection_insights_card.dart`, `realtime_menu_analytics.dart`,
   anropare av `tag_result_display.dart` utan `allergenStatusOf`.
5. `firestore.rules`: bekräfta att ingen `hasOnly` på receptkopior (även `realtime_menus`)
   avvisar fälten. Ingen regeländring väntas.

## B. Visa delar

1. Receptvyn: stegen grupperas under rubriker från `alignedInstructionSections`, med samma
   rubrikstil som ingredienserna. Numrering och avbockning är oförändrade.
2. En ingrediensrubrik som hör till en inbakad del visar "från <originalet>". Trycker man
   öppnas originalet, men bara om det finns i den redan laddade receptlistan
   (`getRecipeById`, ingen ny läsning); annars är raden vanlig text.
3. Matlagningsläget: varje stegkort visar stegets rubrik ovanför texten (mockupen har ingen
   skärm för det; valt för att ett kort visar ett steg).
4. Redigeringen: stegrubriker som ingrediensrubrikerna, samma gränser. Samma redigeringskomponent används. Sammanslagning av steg med
   ångra fungerar som förut. Rubrikerna räknas fram vid sparning ur radernas ordning.
   `embeddedParts` följer med orört.

Krav från panelen: rubriker märks som rubriker för skärmläsare; "från X" är en knapp med
minst 48 dp tryckyta och en etikett som säger vad som öppnas; färger och text bara från
`lib/theme/`; inga nya `Icons.*`.

## Byggs inte här

Menyn på en del, "Lägg till del från recept" (del 4), bandet för en saknad del och förslag
vid import (del 5), "originalet har ändrats" (del 6). Utskrift och delning: rubriker där
bara om ingrediensrubrikerna redan syns där.

## Bevis

Tester: varje väg i A (rundresa), sidovagnen följer stegens antal efter varje ändring,
rubriker sparas rätt efter flytt och sammanslagning, en saknad del överlever sparning,
receptvyn och matlagningsläget visar rubriker, "från X" öppnar bara ett laddat recept.
`flutter analyze` på ändrade filer. Webbläsarkoll i ljust och mörkt mot mockupens skärm 5.
Granskning enligt commit-grindarna, en i taget.

## Sammanfattning för Malin

- Stegen i ett recept kan få underrubriker, precis som ingredienserna redan kan.
- En inbakad del visar "från Pot au feu" under sin rubrik, och ett tryck öppnar originalet.
- Matlagningsläget visar vilken del varje steg hör till.
- Innan detta täpps några ställen till där appen kunde tappa en saknad del, så att
  allergikontrollen aldrig kan säga "fri från" av misstag.
- Inga nya hämtningar från databasen. Risk: liten, fälten är frivilliga.
