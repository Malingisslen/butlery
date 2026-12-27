# BUT-681 del 3: öppna, spara och dela länken i appen

Källa: `/mnt/project-files/but-681/plan.md` och skissen, godkända av Malin 2026-12-26 ("Ja, bygg så").
Villkoren kommer ur `tasks/but-681-del1-plan.md` och `/mnt/project-files/but-681/del3-overlamning.md`.
Spaken `system/config.recipeLinksEnabled` förblir av till del 4. Av betyder att delningen är som i dag.

## A. Val

1. **Hur appen vet att länkar är på.** Appen kan inte läsa `system/config`: `firestore.rules` har inget block
   för `system`, så alla klienter nekas, och det ska så förbli, eftersom dokumentet även bär AI-spärren och
   gränserna. Appen gör som för receptinbjudningar: en grind, `RecipeLinksGate`, av en byggkonstant och
   flaggan `enable_recipe_links` i Remote Config (saknas = av). Den styr bara vad delningsrutan visar. Servern
   avgör: är dess spak av svarar `createRecipeLink` `recipe-links-off`, och rutan gör då som i dag.
   *Alternativ:* en serverfunktion som svarar om spaken är på. Då styr servern ensam, men varje öppnad ruta
   väntar på ett svar. Ordning på: servern först, sedan Remote Config. Av: servern räcker och gäller direkt.
2. **Om receptet kan ha en länk.** Appen avgör det den redan vet: receptet är mitt, personligt och utan
   medlemmar. Sedan läser rutan ett dokument, `users/{uid}/recipe_links/{recipeId}`, som ägaren får läsa: där
   står koden, om länken är på och om den är spärrad. Resten (grovt ord, nytt konto, ålder, dold profil) säger
   servern först när man trycker. Rutan visar då varför och erbjuder "Skicka som text".
3. **Fotot när en främling sparar: kopian sparas utan bild** (koordinatorns val 2026-12-27 medan Malin sov,
   inte hennes beslut; berättas för henne på morgonen). Fotot syns bakom länken men följer inte med, som när man
   sparar från en profil, så "Stäng av länken" stänger verkligen av fotot. Adressen `butlery.se/r/<kod>/bild` får
   aldrig sparas i kopian: den bär avsändarens kod.
   *Alternativ:* kopiera fotot till spararens mapp som `shared_…`, som för vänkopior. Går att lägga till senare.

4. **Avsändarens allergimärken följer aldrig med.** Kontrollerat i koden 2026-12-27:
   - Serverns svar innehåller inga märken, rättningar eller taggar (test i PR A).
   - Misslyckas märkningen när kopian sparas skrivs märket över med "failed", eftersom kopian har ett nytt id
     (`_keptOver` hittar inget tidigare). Överlämningens uppgift att avsändarens märke överlever stämmer alltså
     inte i det fallet. Det överlever bara när appen saknar märkningstjänst (`_taggingService == null`).
   - PR B: receptet byggs ur svarets namngivna fält med `tagResult` tomt, även om svaret skulle innehålla något
     annat. Då finns inget att ärva i något av fallen, och ett recept utan märke läses som ej kontrollerat, aldrig
     som fritt från. Test med en märkningstjänst som kastar, en som svarar null och ingen alls.
   - Saknade delar blir `EmbeddedPart(status: missing)`, så att kopian aldrig kan läsas som fri från något som
     låg i delen. Servern lägger till en sådan del även när receptets rader har kapats.
   - Vänkopiornas eget fall (`newPersonalFrom` behåller märket) rörs inte här.
5. **Vems recept det är.** Svaret säger aldrig vem ägaren är. Appen sätter `createdBy` till ett fast värde som
   inte är ett konto-id (`recipe_link`). Utan värde läser appen receptet som användarens eget och visar ingen
   Spara-knapp. Värdet får aldrig sparas som "Från": `copiedFromUserId` lämnas tomt.
6. **Ett eget recept bakom länken** öppnas som det egna receptet, inte som en kopia att spara. Appen frågar sina
   egna rader (`users/{uid}/recipe_links` där `code` är koden) före servern. Då behöver svaret inte säga om man är ägaren.
7. **Utan appen** leder "Spara i Butlery" till butlery.se, som planen och överlämningen säger. Sidan får ingen
   ny text. Skickades läsaren tillbaka till samma receptsida skulle trycket se ut att inte göra något.

## B. Ordning

### PR A: serverns svar till appen
- `getLinkedRecipe({code})` i `functions/src/social/get-linked-recipe.ts`. App Check, inloggning (även gäst: sidan är
  öppen för alla, så ålder och kontots ålder prövas inte), 20 per minut och 200 per dygn. `recipeLinksOn` och
  `readLinkedRecipe` avgör, ingen egen kontroll. Okänd, felskriven, stängd, spärrad eller raderad länk och avstängd spak ger
  samma fel: `not-found`, `recipe-link-gone`.
- `recipe-link-view.ts`: listan över tillåtna fält flyttas till `linkFields`. Både sidan (`buildLinkView`) och
  svaret (`buildLinkAnswer`) byggs ur den.
- 6 läsningar för en länk som fungerar (spaken och de fem), 1 när spaken är av, 2 för en okänd kod, plus takträknaren.

### PR B: öppna och spara
- `short_link.dart` känner igen de nya länkkoderna på appens och butlery.se:s adresser och ger koden. De korta
  koderna går till `deep_links` som i dag. Resten av `processDeepLink` ändras inte, och hanteringen får en egen fil.
- En inklistrad eller delad `/r/`-länk (`importLinkIn`, `routeForSharedText`, importrutan) öppnar receptet i stället
  för att läsas som en webbsida.
- Tjänst och mappning för svaret, visning i receptsidan med bara "Spara" (samma läge som en mottagen kopia:
  inget läggs i veckan, delas eller anpassas innan det är sparat). Laddar, saknas, offline och fel har egna lägen.
- `saveOthersRecipeCopy` utan "Från", och utan foto enligt A3.
- Kontrolleras: länken väntar över inloggning, nytt konto och gäst, och öppnas inte ovanpå introduktionen.
- Ingen spak i appen för att öppna: servern svarar "finns inte" medan den är av.

### PR C: delningsrutan
```
Dela receptet
┌──────────────────────────────┐
│ Dela med vänner              │
│ Skicka länk                  │
│ Kopiera länk                 │
│ Stäng av länken   (när på)   │
└──────────────────────────────┘
Alla som har länken kan se receptet.
```
- Meningen syns när rutan öppnas, för alla åldrar, före första trycket.
- "Skicka länk" skickar titel och länk. "Stäng av länken" kräver ingen fråga. Ångra anropar `createRecipeLink` med
  `reopenCode` och ger samma kod.
- Kan receptet inte ha en länk: bara "Dela med vänner" och "Skicka som text", utan meningen. Texten får då ingen länk.
- Allt bakom `RecipeLinksGate`. Av: dagens ruta, orörd, med en skärmbild som bevis.
- Gäster får frågan om konto, som i dag.

### PR D: omdirigeringen på appens sajt
- Den långa länkadressen under `/s/` på appens sajt skickas vidare till `https://butlery.se/`. Mönstret
  `^/s/[A-Za-z0-9]{22}$` rör inte korta koder, inbjudningar eller `.well-known`.
- `patch_live_files.py` får `--redirects-from-target app`, som bara byter `config.redirects` och lämnar filer och
  rewrites som de är. Samma omdirigering i `firebase.json`, så att de två inte glider isär. Test av skriptet utan nät.
- `deploy-app-link-files.yml`: torrkörning först, sedan skarpt. Efteråt provas `/s/<22>`, `/s/<8>`, `/`, `/invite` och
  `.well-known`. **Aldrig** `firebase deploy --only hosting:app`: den publicerar den osläppta webbappen.

Ordning ut: PR A och D i valfri följd, sedan en appversion med B och C. Spaken slås på i del 4 när den versionen är ute.

Granskningen av PR B lämnade småsaker i BUT-2752, att rätta före påslaget.

## C. Mekaniskt
Export i `index.ts`, taktgräns, testlistor, Remote Config-standardvärde, texter på svenska och engelska, löftesrader
R-94 och R-95, arbetskartan.

## Verifiering
- PR A: alla receptfält fylls med känd text och bara de tillåtna når sidan och svaret. Svaret har exakt de avtalade
  nycklarna. Varje orsak att inte visa receptet ger samma fel, också med spaken av. Utan inloggning nekas anropet, och taket håller.
  `recipe-page.test.ts`, `recipe-page.integration.test.ts`, `rate-limiter-daily-cap.test.ts`, `app-check-enforcement.test.ts`,
  `deploy-manifest.test.ts`.
- PR B: kodtolkning, mappning med okända fält, sparad kopia utan avsändarens märken (A4), att kopian aldrig bär fotots adress, eget recept, inklistrad länk, inbjudningar och åttateckenskoder som förut.
- PR C: skärmbilder med spaken av och på, meningen före första trycket, stäng och ångra, spärrad länk, 200 % text.
- PR D: skriptets test, torrkörning mot den riktiga sajten, `curl` efteråt.
- Oprövat till del 4: riktig iPhone och Android, chattarnas inbyggda webbläsare.

## För Malin
- Den som trycker "Spara i Butlery" på webbsidan får upp receptet i appen och kan spara det som sitt eget.
- Klistrar någon in länken i importrutan öppnas receptet direkt.
- Allergimärkena räknas om på nytt hos den som sparar. Dina egna märken, betyg och anteckningar följer aldrig med, och inte ditt namn.
- Fotot syns bakom länken men följer inte med i den sparade kopian. Det går att ändra.
- Delningsrutan får "Skicka länk", "Kopiera länk" och "Stäng av länken" med Ångra. "Alla som har länken kan se receptet." står där innan man trycker.
- Den som inte har appen och trycker på knappen kommer till butlery.se.
- Inget märks förrän vi slår på det i nästa del, och det går att slå av direkt.
