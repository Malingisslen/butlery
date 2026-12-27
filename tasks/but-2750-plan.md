# Tappade allergier i veckans önskemål (BUT-2750)

## Mätt på main (f2ebf11d) innan något ändrats
- De två meningarna i ärendet är inte helt tysta: båda stannar med en fråga. Men frågan nämner bara
  "soyfritt" utan att veta att det är soja, och för "räkor o musslor o kräftor är bannlysta här hemma
  (allergi)" bara ordet "allergi", inte maten. Svarar man "Det är ingen allergi" görs menyn med räkor.
- Helt tyst, alltså varken hålls ute eller frågas om:
  - bindestreck: "ägg-fritt", "soja-fritt", "mjölk-fri vecka", "mjölk- och ägg-fritt". Tolken delar
    ordet vid strecket och ser bara "fritt".
  - första maten i "ägg- och nötallergi", "ägg och nötallergi", "fisk- och nötfritt"
  - andra maten i "utan räkor/musslor"
  - "soya fritt", "socker fritt", "svaveldioxid fritt", "soyfree", "soy free", "nut free", "no soy"
- Frågas om, men bara en del av maten nämns: "ägg och fisk är bannlysta" (bara fisk), "nötter allergi",
  "ägg o fisk tål vi inte", "bannlyst: mjölk, ägg".

## Ändring
1. `wish_text.dart` / `menu_constraint_parser.dart`: "ägg-fritt" och "ägg-allergi" sätts ihop före
   läsningen, som receptsöket redan gör. Ensamt "o" och "å" läses som "och".
2. `code_lexicon_provider.dart`: soy, soya (soja), svavel, svaveldioxid (sulfiter).
   `allergy_words.dart`: "-free" och "coeliaki".
3. Ny ren fil `foods_in_doubt.dart`, som körs sist och bara lägger till frågor: varje allergimat i samma
   uppräkning som ett nej, ett "-allergi"-ord eller ett ensamt "allergi" får en egen fråga om den varken
   hålls ute eller redan nämns, och "X fritt" / "X free" frågas om när X är okänt. Likaså "laxförbud",
   "tomatkänslig" och vilken mat som helst som "och" binder till en förbjuden: "kiwi och äpple är förbjudet".
   Efter granskning även: maten före ett "-fri"-ord i en uppräkning ("fisk, ägg och nötfritt"), och maten
   efter ett nej ("fisk är förbjudet, ägg också", "samma med ägg"). En ensam rätt bredvid ett "-fri"-ord
   ("räkor och glutenfritt", "fisk, nötfritt", "nötfritt, räkor") frågas också om, men hålls aldrig ute
   utan svar (samordnaren 2026-12-27, ur "osäkert blir en fråga"). Utan fråga: mat med eget tillbehör, egen
   dag eller "gärna" ("pasta med ägg och nötfritt", "nötfritt, räkor på fredag", "nötfritt, gärna räkor").
   Receptsöket läser "räkor och glutenfritt" som förut (BUT-2628). Ordslagen ligger i `wish_foods.dart`. Engelska matnamn och "and/or" räknas i alla listregler, bara som
   frågor. `foods_in_doubt_matrix_test.dart` prövar varje mat × bindeord × form på svenska och engelska.
4. `wish_slips.dart`: "free" rättas inte längre till "fre" ("fisk free" blev fisk på fredag).
5. `free_words.dart`: "egg free and soy" i receptsöket är fortfarande soja utan ägg, nu när "soy" är en
   känd allergimat. I sökrutorna ändras i övrigt bara det som rör soy, soya, svavel, svaveldioxid och
   "coeliaki": de läses nu som soja, sulfiter och gluten i stället för att ge en fråga om okänt ord.
6. `week_edit_reader.dart` / `week_edit_apart.dart` ("Vad vill du ändra?"): samma läsning av bindestreck, och
   "byt tisdag till selleri/nötfri" frågar om sellerin i stället för att leta en rätt med selleri.
   "Räkor, vi tål inte nötter" är fortfarande räkor utan nötter.
7. Ny ren fil `agreed_wish.dart`: ett ja till ett allergen ändrar aldrig det man skrivit. Det läggs på en
   egen sista rad, "Tillägg: utan nötter, ägg". `MenuConstraintParser.parse` tar av raden innan något
   läses och lägger till allergenerna efteråt (`ParsedMenuRequest.copyWith` får `globalAllergenAvoid` och
   `globalDietaryRequire`), så dagar, rätter, gäster och tid läses likadant som före svaret. Raden följer med
   texten till menyn, det sparade önskemålet och byten i veckan. En rad med annat än allergener och koster
   läses som en del av önskemålet. En felstavad kost efter "utan" eller "inte" läggs på samma rad ("utan
   vegna, nötfritt" tappade nötterna förut); annars rättas ordet där det står, som förut (`allergy_doubt_dialog.dart`, `wish_slips.dart`). Ett ja läses som om man skrivit rätt
   från början: kosten krävs av varje rätt, även dagens egen, så recept utan märkning släpps inte igenom, och
   det felstavade ordet räknas inte längre som en egen mat att lämna ute.
   `veckomeny_placement_flow.dart`: inget tak på antalet frågor. Varje ord frågas om högst en gång, så
   frågorna tar slut ändå. Matristestet går igenom varje följd av ja och nej och jämför hela läsningen.
8. `fixed_day_reading.dart` (fasta dagar): texten delas vid "och", så den läses nu även hel. "Ägg och nötfritt"
   nekas med en fråga i stället för att spara bara nötterna, och "utan nötter och ägg" håller ute båda.
   "Fisk, glutenfritt" sparas som förut, eftersom fisken är dagens rätt och syns som det.
9. `global_extractor.dart`: "utan ägg, och nötfritt" lämnade ute ordet "och" som om det vore mat.

## Gränser
- Inget nytt läses som nej utom stavningarna i punkt 1 och 2. "Är bannlysta" fortsätter vara en fråga
  (V-131, V-173: okänt nej stannar och frågar). "Räkfritt" likaså.
- Ett önskemål om maten ("fisk på fredag", "räkor och ris") får ingen ny fråga. Bredvid ett "-fri"-ord
  utan "med", dag eller "gärna" får det en.
- En fråga försvinner bara när maten nu hålls ute ("ingen soya") eller när "o" gjorde ett önskemål oklart
  ("fisk o ris") eller ordet var okänt ("biff med soyasås"). Ingen AI, inget loggas.

## Router
`python3 tools/stakeholder_router.py --json` på filerna: tier single (Security Architect, Product
Manager), inga high-stakes-träffar. Ingen egen granskare kallad; villkoren nedan är tagna ur rollerna.
- Säkerhet: jämför gammal och ny kod på genererade meningar; inget som hölls ute eller frågades om före
  får försvinna.
- Produkt: motexempel som bara vill ha maten får inga nya frågor.

## Klart när
- Egna meningar och motexempel som test, `flutter analyze`, `test/unit/services/menu`,
  `test/unit/viewmodels/menu`, `test/unit/services/search`.
- Jämförelsen gammal/ny på cirka 1 900 genererade meningar är genomgången.

## För Malin
Skrev man till exempel "ägg-fritt" med bindestreck, eller "ägg- och nötallergi", kunde appen göra en
veckomeny utan att ta hänsyn till äggen och utan att säga något. Nu håller appen maten ute, eller så
frågar den. När den frågar nämner den varje mat, inte bara ordet "allergi". Ibland kommer det därför en
fråga till innan menyn görs, till exempel om räkorna när man skriver "räkor och glutenfritt". Skriver man
många saker på en gång kommer frågorna en i taget tills alla är besvarade.

När man svarar ja på en fråga om en allergi ändras inte det man själv har skrivit. Appen lägger till en rad
under, till exempel "Tillägg: utan ägg", som gäller hela veckan, och raden följer med när önskemålet sparas. Förut skrev appen om
texten, och då kunde nötterna, en taco på tisdag eller lördagens gäster försvinna.

- Fasta dagar: "ägg och nötfritt" går inte att spara förrän det är tydligt vad som menas. Förut sparades
  bara nötterna. "Räkor och glutenfritt" nekas också. "Fisk, glutenfritt" går bra som förut.
- "Vad vill du ändra?" frågar på samma sätt.
- Receptsöket och sökfältet på en tom dag förstår nu soy, soya, svavel, svaveldioxid och coeliaki, och
  visar bara recept som är fria från det. Annars söker de som förut.
- Kvar: "är bannlysta" och "räkfritt" läses fortfarande inte som ett nej, utan appen frågar.
