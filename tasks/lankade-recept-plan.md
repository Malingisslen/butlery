# Plan: inbakade delrecept (BUT-2519, BUT-2518)

Skriven 5 dec 2026 efter intervjun. Besluten står i `underlag.md` (punkt 1–5). Mockup: `mockup/index.html` (publicerad som artefakt). Ingenting byggs förrän Malin godkänt mockupen.

## Kort för Malin

- När ett recept bygger på ett annat, till exempel Dillkött på Pot au feu, läggs Pot au feu in i Dillkött som en egen del med egna ingredienser och steg. Då kommer delen med i inköpslistan, i allergikontrollen, i portionerna och i matlagningsläget utan att du behöver göra något mer.
- Delen kommer ihåg vilket recept den kom ifrån. Ändrar du originalet frågar appen om delen ska uppdateras. Det du själv har tagit bort ur delen förblir borta.
- Vid import försvinner alltid "se sidan 87". Finns receptet redan föreslår appen att baka in det. Finns det inte kan du fota sidan eller skriva in delen direkt, eller välja "köper färdig". Väljer du "senare" säger allergikontrollen "ej kontrollerat" för rätten tills delen finns, och rätten kommer inte med när veckomenyn ska vara "utan" något.
- Inga nya hämtningar från databasen. Allt jämförs mot receptlistan som appen redan laddar när den startar.
- Arbetet delas upp i åtta delar. Säkerhetsdelen kommer först av byggdelarna och görs på Opus.

## Vad koden gör i dag (läst på main 29fd711)

- Ingredienser har underrubriker (`RecipeIngredient.section`). Steg är en platt lista med text (`RecipeCore.instructions`) och saknar rubriker.
- Allergi- och kostbedömningen körs i appen när man sparar (`PersonalRecipeModule._applyTagging`). Den läser rättens ingredienser och steg. Allt som bakas in i rättens egna listor räknas alltså med automatiskt.
- Inköpslistan (`menu_shopping_aggregator.dart`) tar alla rader ur `structuredIngredients` och räknar om dem per portion. Underrubriker spelar ingen roll där.
- Import (foto, text, webb) öppnar redigeringen som mall innan något sparas (`ImportResultHandler.navigateToRecipeEditor`). Där passar förslagen in.
- Sidhänvisningar tas bara bort ur titlar (`recipe_title_picker.dart`), inte ur ingredienser eller steg.
- Det finns ingen recepttyp för tillbehör eller grundrecept. Bara `mealType` (Frukost, Lunch, Middag, Dessert, Mellanmål, Fika) finns, och okänd text räknas som Middag (`meal_slot_mapper.dart`).

"Utan ny datamodell" i underlaget håller inte helt. Det behövs två nya fält, se del 2.

## Del 1. Sidhänvisningar bort vid import (Sonnet)

- En gemensam rensare körs efter tolkningen i alla tre importvägar, på både ingredienser och steg. Den tar bort "(recept på sidan 87)", "se sidan 86", "sid 62-63", ", sidan 90" och hela rader som "Receptet på X finns på sidan 32".
- Rensaren lämnar ifrån sig de hänvisningar den hittade (namn, rad, sort) till del 5.
- Mätning: kör korpusmätningen före och efter. Facit har redan regeln att sidhänvisningar ska bort, så hel-ingrediens-andelen får inte sjunka. Ändringen samordnas med Spår: Data och rör inte kärnnamnsmätningen.

## Del 2. Datamodell och säkerhet (Opus, opus-builder i en Sonnet-tråd)

Nya fält på `RecipeCore`, båda frivilliga:
- `instructionSections`: en rubrik per steg (eller tomt), parallellt med `instructions`. Det fungerar som `structuredIngredients`: stämmer inte längden faller appen tillbaka till inga rubriker.
- `embeddedParts`: en post per inbakad del med rubrik, `sourceRecipeId`, originalets namn, mängd (0,5, 1 eller 2), en kopia av originalets rader när delen bakades in (för att kunna jämföra i del 6), ett innehållsavtryck av originalet och status (`klar` eller `saknas`).

Säkerhetsregeln: en rätt med en del som har status `saknas` får aldrig ge ett positivt säkerhetsbesked, varken "fri från" ett allergen eller "är vegetarisk" (kostnycklarna är positiva påståenden där `free` betyder att kosten håller, `dietary_config.dart`).
- Regeln läggs i `TaggingPipelineRunner.run`, som alla omtaggningar går igenom. Där blir varje `free` till `unknown` och `isPartial` sätts. Inga nya nycklar läggs till i `tagResult`, så Firestore-reglerna behöver inte ändras (`firestore.rules`).
- Det finns flera ställen som kopierar `tagResult` direkt (receptfabriken, realtidskopian, importförhandsvisningen). Därför läggs samma regel också i läsledet, i `AllergenVerdict._resolve`, så att `free` visas som `unknown` när en del saknas, vem som än skrev resultatet.
- I dag vinner en manuell ändring över den automatiska bedömningen (`AllergenVerdict._resolve`). När en del saknas vinner i stället delens status, så att en manuell "fri från" inte kan visas förrän delen är inlagd. En manuell "innehåller" gäller som vanligt.
- Tester: en del som saknas ger "ej kontrollerat" i receptvyn, i listfiltret, i veckomenyns "utan X" per dag (`_matchesConstraint`) och för hela veckan (`_passesGlobals`). Med ett `tagResult` faller `unknown` redan bort i båda (`_allTrustedFree`, `menu_service.dart`). Men ett recept kan sakna `tagResult` (sammanslagning i `recipe_merge.dart`, arkivimport), och då släpper `_passesGlobals` igenom det enligt en accepterad avvikelse (smarta rutan, Malin 2026-12-04). Därför läser `_passesGlobals` också delens status direkt på receptet och släpper inte igenom en rätt med en del som saknas. Det undantaget skrivs in i båda avvikelsefilerna (`.claude/rules/accepted-deviations.md` och `docs/architecture/ACCEPTED_DEVIATIONS.md`) i samma ändring.

Fälten ska följa med eller strykas på rätt ställen:
- Kopia av någon annans recept (`recipe_factory.dart`): delarna följer med, men `sourceRecipeId`, radkopian och avtrycket stryks. Status `saknas` följer med.
- Offentlig kopia (`functions/src/recipes/public-recipe-copy.ts`, `COPY_INPUT_FIELDS` och `PUBLIC_COPY_KEYS`): `instructionSections` och delarnas rubrik och status följer med, men inte id:t. Det här är en ändring i molnfunktionen.
- Förslag till delade recept (`recipe_suggestion_service.dart` `contentFields`): båda fälten läggs till.
- Dataexport: hela receptdokumentet exporteras redan, så de nya fälten kommer med av sig själva. Ett test bekräftar det.
- Kontoradering: delarna ligger i rättens eget dokument och raderas med det. Raderas originalet behåller rätten sitt innehåll. Länken visas inte längre och städas bort nästa gång rätten sparas.
- `dataChecksum` täcker titel, ingredienser och steg. Delens innehåll ligger i ingredienserna och stegen, så det räcker.

Mängd: "sats" läggs in som enhet. `RecipeIngredient._parseAmount` lär sig "½" via `QuantityParser`, och ett test visar det först. Omräknade rader skriver både `raw` och `amount`, så att `structuredIngredients` inte faller tillbaka.

## Del 3. Visa delar (Sonnet)

- Receptvyn och matlagningsläget visar rubriker även för stegen, med samma rubriker som för ingredienserna.
- En del visar "från Pot au feu" under rubriken. Ett tryck öppnar originalet om det finns.
- Redigeringen får stegrubriker på samma sätt som ingrediensrubrikerna, med samma gränser: 20 rubriker och 60 tecken. Ett längre receptnamn kortas till rubriken. <!-- claim-lint:ok beslutad gräns ur huvudplanen, inte en räkning -->

## Del 4. Baka in för hand (Sonnet)

- I redigeringen finns "Lägg till del från recept" under ingredienserna. Sökningen gäller bara dina egna recept, som appen redan har laddat.
- Arket har mängd (½ sats, 1 sats, 2 satser) och visar raderna som följer med. Rader kan väljas bort.
- Delen får en meny med Ändra mängd, Uppdatera från originalet, Ta bort delen och Gör till vanlig rubrik (glöm originalet).
- Gränsfall som spärras: ett recept kan inte bakas in i sig självt, och en del kan inte bakas in i en annan del. Har originalet egna underrubriker läggs dess rader under delens rubrik, så att det blir en nivå.

## Del 5. Förslag vid import och delar som saknas (Sonnet, efter del 2)

- Hänvisningarna från del 1 matchas mot titlarna i dina recept. Listan laddas när appen startar (först från telefonens cache, sedan från Firebase), och importen startar ingen ny hämtning. Har listan inte laddats klart väntar förslaget, så att appen aldrig säger "finns inte" om ett recept du har.
- En rad med mängd ("1 sats vaniljkräm") eller ett steg som "Följ receptet till X" blir ett förslag om inbakning. "Servera med X" och tillbehörsrader blir förslag till Relaterade recept.
- "Men uteslut selleri, vitlök och timjan" läses deterministiskt och väljer bort de raderna i arket.
- Bakas delen in ersätts hänvisningsraden ("1 sats pot au feu") av delen, så att inget räknas dubbelt i inköpslistan. <!-- claim-lint:ok citat ur en kokbok, inget antal -->
- Finns receptet inte frågar appen direkt i redigeringen, med valen Fota sidan (kameran öppnas i samma steg och använder dagens fotoimport), Skriv in själv, Jag köper den färdig (raden blir en vanlig ingrediens) och Senare.
- Senare ger en del med status `saknas`. Raden står kvar, och receptet får ett band, inte en notis, så att ingen ny molnfunktion behövs. Varje hänvisning som inte är löst ger status `saknas`, även ett nekat förslag. Att välja "köper färdig" löser den.
- När delen är inlagd frågar appen om den också ska sparas som eget recept.

## Del 6. Originalet har ändrats (Sonnet)

- När rätten öppnas jämförs delens avtryck med originalets innehåll, i telefonen. Avtrycket räknas på ingredienser, steg och portioner, så att betyg, favorit och tillagningar inte ger falska frågor.
- Finns originalet inte i den laddade listan visas ingen fråga.
- Uppdateringen är en trevägsjämförelse: originalet då, originalet nu och delen nu. Originalets ändringar läggs in, och det användaren själv tagit bort förblir borta.

## Del 7. Recepttyp för tillbehör och grundrecept (Sonnet)

- Malin valde 5 dec två nya måltidstyper: Tillbehör (potatismos, sallad, bröd) och Grundrecept (vaniljkräm, sås, deg, buljong). De läggs till i `MealTypes` och i spegeln i `functions/scripts/migrate-meal-type.js`.
- Tillbehör kan längre fram föreslås bredvid en huvudrätt. Det ingår inte här.
- `meal_slot_mapper.dart` måste ändras: i dag räknas okänt som Middag, och Övrigt tar allt. De nya typerna föreslås aldrig som egen måltid, inte heller under Övrigt.
- Ett recept som sparas från del 5 får typen Grundrecept i förväg.

## Del 8. Dagens brister i Relaterade recept (Sonnet, liten)

- Id:n till raderade recept filtreras bort när de visas och städas bort nästa gång receptet sparas. Det kostar inga extra läsningar.
- De två skrivningarna när ett recept kopplas görs i en batch, så att det aldrig blir en halv koppling.

## Kostnad

- Inga nya Firestore-läsningar. Matchning, jämförelser och påminnelser använder receptlistan som appen redan laddar vid start.
- Inga nya skrivningar utöver det användaren sparar. Inga nya molnfunktioner. Ingen AI.
- Ett recepts dokument växer med delens radkopia, några kilobyte. Det är långt under gränsen.

## Granskning och verifiering

- `tools/stakeholder_router.py` gav nivån "single" (körd 5 dec) med panelen Accessibility, Creative Director, Data/Integrations, Data/ML (tolkning och taggning), FinOps, Monetization, Product, Security Architect, Software Architect och Vendor. Den sammankallas på den slutliga planen före bygget, och villkoren läggs in som krav.
- Del 2 granskas av firebase-backend-security och cloud-functions-specialist, och del 3–6 av code-reviewer och integration-reviewer, enligt commit-grindarna.
- Varje del kräver gröna tester för sina egna fall. Del 3–6 kontrolleras dessutom i webbläsaren, i ljust och mörkt läge, mot mockupen.
- Del 1 kräver korpusmätningen. Del 2 kräver testerna för säkerhetsregeln ovan.
- Arbetsflödeskartan (`docs/onboarding/workflow-map.html`) uppdateras för import och receptvy.
