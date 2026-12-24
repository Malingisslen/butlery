# Vänsökning på vilket namn som helst, och "Spara" som sparar (BUT-2614)

## A. Vägval
1. **Så hittas senare namn.** Profilen får ett nytt fält, `displayNameWordPrefixes`: början av varje
   ord i namnet utom det första ("Anna Maria Svensson" ger "ma", "mar" … "maria sv" …, "sv" … ).
   Dagens fråga på namnets början är kvar och tar det första ordet. De två frågorna hittar alltså
   nästan aldrig samma person, och den andra ber bara om de platser som är kvar av 20.
   Alternativ: lägga alla ord i fältet och slå ihop två överlappande frågor. Det kostar upp till
   39 läsningar per sökning i stället för 20, och ett gammalt enordsnamn skulle behöva fyllas i.
2. **Ingen ändring i `firestore.rules`.** Ägaren kan redan skriva valfria nya fält i sin profil, och ingen
   regel nekar fältet. Den som fyller fältet med påhittade ord visas ändå inte, för appen kontrollerar
   träffen mot det riktiga namnet. Det värsta är att påhittade ord tar platser bland träffarna på
   senare namn; träffar på namnets början påverkas aldrig. Alternativ: en gräns på 100 poster i
   reglerna. Det kräver hel panel (routern: `firestore.rules` är högrisk) och en regeldriftsättning.
3. **Redan sparade profiler (BESLUTAT: Malin 2026-12-24 "Ja, när appen öppnas").** Appen fyller i sin
   egen profil när den öppnas, om orden saknas eller hör till ett annat namn (en äldre app byter namn
   utan att byta orden).
4. **"Spara" på någon annans recept** sparar direkt i stället för att öppna redigeraren. "Skriv
   stegen" och andra vägar som betyder redigera öppnar redigeraren som i dag.

**Svagaste punkten:** att fler hittas är själva syftet, så den som bara ville bli hittad på sitt
förnamn hittas nu även på efternamnet. Det gäller bara den som har slagit på "synlig i sök", och
namnet är detsamma som redan visas. Det gäller också den som är 15–17 år och själv har slagit på sök.

## B. Byggordning

### Del A: vänsökningen
1. `lib/core/utils/later_name_words.dart` (ny): räknar ut fältet och avgör om ett namn matchar. Ett ord
   börjar efter allt som inte är bokstav eller siffra ("Anna-Karin" hittas på "karin"). Minst 2 <!-- claim-lint:ok sökordsgränsen är en regel i koden, ingen räkning av repot -->
   tecken, högst 20 per post, högst 5 senare ord, alltså högst 95 poster.
2. `profile_field.dart`: `displayName` skriver även det nya fältet, så ett namnbyte byter alla tre.
3. `firebase_user_repository.dart`: `saveProfile` skriver fältet (tom lista för ett ord, så ett kortare
   namn rensar det gamla). `searchProfilesResult` ställer den andra frågan när den första lämnat <!-- claim-lint:ok sökordsgränsen är en regel i koden, ingen räkning av repot -->
   platser kvar, sökordet har minst 2 tecken och inte är en e-postadress. Ordning: exakt namn, <!-- claim-lint:ok sökordsgränsen är en regel i koden, ingen räkning av repot -->
   namnets början, senare ord.
4. `firestore.indexes.json`: `isSearchable` + `displayNameWordPrefixes` (CONTAINS).
5. Egen liten del: `fillOwnNameWordPrefixes` i repot och ett anrop i `own_profile_loader.dart`.
   Telefonens cache avgör gratis om något behöver göras. Då läses profilen en gång från servern, och
   orden görs av namnet där: cachen kan ha ett tidigare namn som personen bytt bort på en annan
   telefon, och det får inte publiceras igen. Utan nät skrivs inget, nytt försök nästa gång.

### Del B: "Spara" (byggs av den ledande tråden)
6. `recipe_detail_view.dart`: "Spara", "Skapa en kopia" i menyn och "Spara min kopia" i laga-läget
   skiljs från redigera-vägen. De delar i dag `_MenuAction.fork`, även "Skriv stegen" på någon
   annans recept, så den vägen får ett eget val som behåller redigeraren.
7. Kopian görs i ViewModel eller tjänst, inte i vyn, som `_copyToOwnRecipes`:
   `RecipeFactory.newPersonalFrom` med nytt id och `copiedFromUserId`, egna taggar och betyg tomma,
   rättningar enligt `RecipeOwnerFields.correctionsFor`, offentlig kopia utan bilder
   (`withoutPublicPhotos`). Sedan öppnas det sparade receptet.
8. Kopia av eget recept (`createdBy` är användaren) och mottagen kopia (`receivedCopy`) är oförändrade.

## C. Villkor från routern (nivå "single"; invikta här, ingen panel kallad)
- **Säkerhet.** Bara ägaren skriver fältet, via `validateSelfOperation`. Fältet innehåller inget som inte
  redan står i namnet på samma dokument. Inga nya rättigheter. Kopian i del B bär inte ägarens betyg,
  egna taggar, källtext eller hushållets taggsvar, och ett "fritt från" räknas först efter bekräftelse.
- **Trygghet.** Samma spärr som i dag: `isSearchable == true` i frågan, så gäster och den som inte
  slagit på sök syns inte. En 15–17-åring som själv slagit på sök hittas nu även på sitt efternamn;
  dolda och en själv sorteras bort på båda frågorna. Blockering är orörd. En träff visas bara om
  det visade namnet verkligen matchar.
- **Prestanda.** Högst 20 profiler läses per sökning på båda frågorna tillsammans, som i dag. En sökning
  utan träff kostar en läsning till. Ifyllnaden är en läsning och högst
  en skrivning, bara när orden saknas eller är fel.
- **Databas.** Indexet driftsätts före appen. Saknas det går den andra frågan fel, det loggas, och
  sökningen svarar som i dag i stället för att fallera.
- **Arkitektur.** Firestore bara i repot, ren logik i en egen fil. `searchProfilesResult` och dess `failed`
  behåller sin betydelse.
- **Analys.** `logFriendSearchPerformed` är oförändrad: längd och antal, aldrig sökordet.
- **Export och radering.** Fältet ligger i `public_profiles/{uid}`, som exporten tar helt och som raderingen
  tar bort helt.

Granskat mot koden: servern skapar inga profiler och byter inga namn, så ingen serverfunktion behöver
skriva fältet. Gästens profil sparas genom samma `saveProfile`. `onProfileUpdated` gör inget när varken
namn eller bild ändrats.

## Verifiering
- `later_name_words_test.dart`: åäö, bindestreck, flera ord, dubbletter, taken, felaktiga träffar.
- `firebase_user_repository_gaps_test.dart`: "sven" hittar Anna Svensson, "maria sv" hittar Anna Maria
  Svensson; ej sökbar, dold och en själv hittas inte; påhittade ord visas inte; gammal profil hittas
  på början; högst 20 lästa; namnbyte byter orden; indexet finns i filen.
- `profile_field_test.dart`, `profile_save_keeps_newer_fields_test.dart`, `firebase_user_repository_test.dart`,
  `friends_search_manager`-testerna och `user_service*`-testerna; `flutter analyze --fatal-infos`.
- Ifyllnaden: saknas eller fel namn = skrivs; rätt ord eller ett enda namn = varken läsning på servern
  eller skrivning; gammalt namn i cachen = serverns namn skrivs, aldrig det gamla; utan nät = inget
  skrivs; ett fel stoppar inte inloggningen.
- Del B: tester för att kopian sparas och öppnas, utan betyg och taggar; dubbeltryck ger en kopia; misslyckat
  sparande säger det och stannar kvar; "Skriv stegen" öppnar redigeraren; eget recept som förut.
  Kontroll i den körande appen.
- `node tools/check_loften.mjs`. Rader i `docs/loften/` läggs till först för det Malin har beslutat.

## Driftsättning och ångra
Index först, sedan appen. Inga regler, inga funktioner. Ångra genom att återställa ändringen; fältet blir
kvar oanvänt i profilerna och försvinner med dem.

## What this means in plain language
- När du söker efter en vän räcker det med vilket som helst av namnen: "sven" hittar Anna Svensson.
- Samma personer som i dag kan hittas, bara på fler av sina namn. Gäster och de som inte slagit på att
  synas hittas fortfarande inte. En 15–17-åring som själv slagit på det hittas nu även på efternamnet.
- Konton som redan finns får det nya när personen öppnar appen med nät, som du valde.
- "Spara" på någon annans recept lägger det direkt bland dina egna och öppnar det. I dag hamnar
  du i redigeraren och måste spara en gång till.
- Den andres betyg och egna taggar följer inte med.
- Risken är liten. Går den nya sökningen sönder fungerar sökningen som i dag, och allt går att ta
  tillbaka utan att något sparat försvinner.

Tillagt 24 dec: ifyllningen rör bara profiler som går att söka på (gäster och andra dolda hoppas över; en som slår på sökning fylls i vid nästa appstart).
