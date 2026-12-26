# En ny telefon får hela receptlistan, inte bara de 100 senaste (BUT-2707, 2026-12-26)

## Felet, bekräftat

Ett rött test genom förråd, synk och cache: 150 recept på servern, tom enhet, 100 kommer fram.
Lyssnaren täcker de 100 senast ändrade, och ingen väg till listan hämtar resten.
`fetchAllUserRecipes` finns men används bara av allergiinställningarna och de egna taggarna.

Tre saker till hittades på vägen. Var och en hade gjort en rättning av bara lyssnaren
verkningslös:

- **Oförändrad omstart ger inget svar från servern.** Mätt mot Firestore-emulatorn med JS-SDK:n:
  utan metadata-händelser kommer bara bilden ur SDK:ns egen cache när inget ändrats. Loggar man
  ut och in utan att starta om appen är vår cache tömd men SDK:ns full, och då hade hämtningen
  aldrig startat. Lyssnaren begär därför metadata, som papperskorgens lyssnare redan gör. Det är
  ett val i klienten och kostar inga läsningar.
- **Enhetens dagliga städning tar bort egna recept som inte ändrats på ett år.** De ligger
  utanför fönstret och hade aldrig kommit tillbaka. Samma städning tar bort ett eget delat
  recept som saknar ägaren i medlemslistan.
- **Webben tömmer listan** och lägger in 50 hämtade recept, efter att cachen och lyssnaren
  redan fyllt den.

## A. Val som kan ändras

1. **Ett märke på enheten** säger vilka recept, med vilken tid, serverns fönster innehöll när
   enheten senast hade allt. Det ligger bredvid receptcachen och töms med den.
   Vid varje fönster servern bekräftat:
   - Fönstret inte fullt: det är hela biblioteket. Skriv märket.
   - Det äldsta receptet i fönstret är känt, alltså oförändrat i märket eller inte nyare än
     märkets äldsta: inget äldre har ändrats. Flytta märket, ingen fråga.
   - Annars: hämta det som är äldre än fönstret, ner till märkets äldsta, eller allt om märke
     saknas. Skriv märket när allt är sparat.
   Alternativ i ärendet: jämför med den nyaste tiden enheten sett. Förkastat, eftersom tiden
   sätts av den telefon som skrev. En telefon med klockan efter, eller som var offline och
   skickar sina ändringar senare, kan ändra hundratals recept med tider före den nyaste, och
   då missas de. Det gäller även allergimärkningen efter "Uppdatera alla recept".
   Båda kostar lika mycket vid en vanlig start.
2. **250 recept per fråga.** Listan ritas om en gång per fråga, inte per recept.
3. **Tak:** tre misslyckade hämtningar per synkstart. Kan enheten inte spara stannar det direkt,
   och märket provskrivs före hämtningen, så en full telefon inte läser om biblioteket.
4. **Ett recept som inte går att läsa hoppas över** med en varning. Annars hade det stoppat
   hämtningen vid varje start.

Skydd: byte av konto avbryter hämtningen före nästa sparning. Ett recept med en osänd ändring
behåller enhetens version. Ett recept som ändras eller raderas under hämtningen skrivs inte över
av den äldre kopian. Utloggning, kontoradering och "Logga ut och släng" stoppar hämtningen innan
enheten töms (`core_module.dart`, `offline_service.dart`), annars hade den lagt tillbaka recept på den tömda enheten och märkt den som komplett.

## Läsningar

Receptdokument per start. Papperskorgens läsningar från BUT-2705 är desamma före och efter.

| Recept | Ny telefon i dag | Ny telefon efter | Vanlig start i dag | Vanlig start efter |
|---|---|---|---|---|
| 100 | 100 | 100 + 1 = 101 | 100 | 100 |
| 300 | 100 | 100 + 200 = 300 | 100 | 100 |
| 1000 | 100 | 100 + 900 = 1000 | 100 | 100 |

- En tom fråga räknas som en läsning: därav 101. Det händer också när resten går jämnt upp i 250. <!-- claim-lint:ok Firestore's billing minimum for a query, and the page size in recipe_live_window.dart -->
- Har fler än 100 recept ändrats sedan sist: de ändrade, plus högst 100 oförändrade. <!-- claim-lint:ok bound from the live window's size, not a repo count -->
- En telefon som redan har appen saknar märke och hämtar resten en gång efter uppdateringen.
- Den dagliga städningen tar inte längre egna recept, så den orsakar ingen ny läsning. Ett recept
  vars text skadats på enheten tas bort och hela biblioteket läses om en gång, eftersom märket
  annars skulle påstå att receptet finns.

### När märkningen räknas om

Omräkningen (`RetaggingScheduler`) kör fem sekunder efter start på alla egna, ej delade recept i <!-- claim-lint:ok constant in retagging_scheduler.dart -->
minnet vars märkning har en annan version än appens. Varje omräknat recept får ny
`core.updatedAt` (`RecipeCore.copyWith`), även med "Uppdatera alla recept". Ett omräknat recept
kostar på telefonen som räknar en skrivning och tre läsningar: transaktionen, lyssnarens svar och
kontrolläsningen när kön skickat.

Efter att taggversionen höjts, per höjning:

| Recept | Telefon med hela listan, före och efter | Ny telefon i dag | Ny telefon efter | En annan telefons nästa start i dag | Samma start efter |
|---|---|---|---|---|---|
| 100 | 100 skrivningar, 300 läsningar | 100 skrivningar | 100 skrivningar | 100 läsningar | 101 läsningar |
| 300 | 300 skrivningar, 900 läsningar | 100 skrivningar | 300 skrivningar | 100 läsningar | 300 läsningar |
| 1000 | 1000 skrivningar, 3000 läsningar | 100 skrivningar | 1000 skrivningar | 100 läsningar | 1000 läsningar |

"Ny telefon" gäller om ingen annan telefon hunnit räkna om först; då är märkningen redan ny och
ingenting skrivs. De nya läsningarna är priset för att den andra telefonen inte ska visa gammal
allergimärkning.

**Dyrare än i dag, tydligt:** två telefoner med olika appversioner räknar om varandras recept.
`needsRetagging` frågar om versionen är en annan, inte om den är äldre. I dag når den andra
telefonens omräkning bara de cirka 100 senaste. Efter den här ändringen når den alla, så för 1000
recept kan varje växling mellan telefonerna kosta 1000 skrivningar och 4000 läsningar i stället för
omkring 100 och 400, tills båda har samma version. Den äldre appen skriver dessutom tillbaka sin
äldre allergimärkning, på hela biblioteket i stället för på de senaste. Det bör rättas, så att en
app aldrig räknar om det en nyare version märkt, innan eller samtidigt som det här går ut. Det är
inte byggt här.

## B. Ordning

- [x] Rött test: `test/unit/services/unified/modules/recipe_library_completion_test.dart`.
- [x] `lib/models/recipe_window.dart` (ny): fönstret, märket och regeln.
- [x] `lib/repositories/firebase/modules/recipe_live_window.dart`: rapporterar fönstret, hämtar äldre.
- [x] `lib/repositories/interfaces/recipe_repository.dart`, `firebase_recipe_repository.dart`,
      `firebase_sync_manager.dart`: `onWindow` förs vidare.
- [x] `lib/core/cache/json_cache_helper.dart`: en anteckning bredvid lådan, tömd med den.
- [x] `lib/services/unified/modules/recipe_library_completion.dart` (ny): hämta, spara, märk.
- [x] `recipe_cache_module.dart`, `cache_operations.dart`, `unified_recipe_service.dart`: kopplingen.
- [x] `cache_optimization.dart`: städningen låter egna recept ligga kvar.
- [x] `recipe_auth_state_handler.dart`: webben lägger till i stället för att tömma.

Rörs inte: `firestore.rules`, serverfunktioner, papperskorgen. Ingen serverdata skrivs.

## C. Så vet vi att det är klart

- Testet ovan grönt.
- Läsningarna i tabellen räknade av ett test genom det riktiga förrådet, och en vanlig start
  ställer ingen fråga utöver lyssnaren.
- Fler ändringar än ett fönster hämtas, även när tiderna ligger före den nyaste.
- Avbruten hämtning görs om. Kontobyte, osänd ändring, ändring och radering under hämtningen,
  offline, full enhet och ett trasigt recept har var sitt test.
- `flutter analyze` på ändrade filer, berörda tester.

## Kända luckor

- Servern märker om recept när en ingrediens ändras, utan att röra receptets tid. En enhet får
  inte veta det om receptet ligger utanför fönstret. Så är det i dag också.
- Ändringar med en tid äldre än hela fönstret märks inte, varken en enstaka eller många på en
  gång (till exempel från en telefon vars klocka går efter eller som skickar sent). Så är det i
  dag också.
- Ett recept som raderades medan enheten var avstängd, och vars rad i papperskorgen är borta,
  ligger kvar i enhetens lista (BUT-2705).

## För Malin

Loggar man in på en ny telefon och har fler än 100 recept syntes bara de 100 senaste. Resten
fanns på servern men kom aldrig till telefonen. Nu hämtas alla, en gång. Samma sak händer när man
loggat ut och in igen.

Kostnaden: första gången läses varje recept en gång, till exempel 300 läsningar i stället för 100
för den som har 300 recept. Därefter kostar en vanlig appstart lika mycket som i dag. Den som
redan har appen och fler än 100 recept hämtar resten en gång efter uppdateringen.

Telefonen slutar också städa bort egna recept som inte ändrats på ett år.

En sak behöver rättas samtidigt: om man har två telefoner med olika versioner av appen räknar de om
varandras allergimärkning. Det händer redan i dag för de senaste recepten, men skulle nu gälla hela
listan. Det kostar mer och kan ge gammal märkning tills båda är uppdaterade.
