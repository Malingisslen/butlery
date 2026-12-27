# Veckans kost ska även gälla rätten med egen dag

## Mätt på main (2e9f1f09)
- "veganskt, tacos på tisdag" ger `globalDietaryRequire {vegansk}`, men tisdagens nål får ingen kost. Rätter
  utan dag får den genom `withWeek`. Ett ja på en kostfråga når redan nålen (`agreed_wish.dart`).
- Veckans egen kontroll (`MenuService._passesGlobals`) stoppar varje taggat recept som inte är säkert
  veganskt, även på dagen. Bara otaggade recept släpps igenom.
- En taco, ett kök eller ett tema kräver en tagg, så ett otaggat recept kan inte bli tisdagens taco. Hålet
  finns där nålen inte kräver någon tagg: "veganskt, billigt på fredag" ("billigt" är bara ett önskemål), och
  "veganskt, vegetariskt på onsdag" med ett otaggat recept som användaren själv märkt vegetariskt.

## Är det med flit?
Inget beslut hittat i accepted-deviations, löftena, kommentarer eller tester. V-144 säger att en kost utan
antal gäller hela veckan. Undantaget för otaggade recept (Malin 2026-12-04) gäller "utan X" och rörs inte.

## Ändring
1. `menu_constraint_parser.dart`: veckans kost läggs på varje nål i önskemålet. Den läggs på efter
   allergispärren (`stripPin`), annars skulle en nål vars rätt spärren tagit bort leva kvar på kosten ensam.
   Tidsgränsen fungerar som förut.
2. `agreed_wish.dart`: bara kommentaren, som säger att nålarna får kosten "here", alltså bara vid ett ja.

## Rörs inte
- Fasta dagar: deras nålar läggs till efter läsningen (`RecurringRulePins.merge`) och får inte veckans kost.
- Rester och bjudningar läser bara nålens dag och måltid, eller har inga nålar.
- Allergier och uteslutna ord på nålen.

## Klart när
- Test: kost på nålen (skriven och svarad ja ger samma), egen kost, "gärna", veckans tid, spärrad nål, två
  veckor, fast dag oförändrad, och ett otaggat recept på "veganskt, billigt på fredag" genom `MenuService`.
- `flutter analyze`, `test/unit/services/menu`, `test/unit/viewmodels/menu`.

## What this means in plain language
- Skriver man "veganskt, billigt på fredag" kunde fredagen få ett recept som appen inte vet är veganskt. Nu
  får den bara ett som appen vet är det.
- Finns inget sådant recept blir det ingen rätt för den dagen från önskemålet, i stället för en osäker.
- "Veganskt, tacos på tisdag" var redan skyddat och ger samma rätter som förut.
- Fasta dagar fungerar som förut.
