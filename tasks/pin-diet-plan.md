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

# BUT-2768: veckans kost ska även gälla sparade fasta dagar

Koordinatorns beslut 2026-12-27, inte Malins. Lätt att ändra: det är en rad i `RecurringRulePins.merge`.
Ersätter "Rörs inte: Fasta dagar" ovan.

## Mätt på main (98048500)
- `merge` ger den fasta dagen bara dess egen text. En fast dag utan taggkrav ("max 20 min") kan därför få ett
  otaggat recept i en vegansk vecka.
- Appen säger redan när en fast dag inte fick sin rätt: snackbaren "Fast tisdag middag blev inte av: Tacos" med
  "Visa" (`recurringRuleUnmatchedNotice`). Den säger inte varför, inte heller när kosten är skälet.
- "Fyll i resten" utan ny text får kosten ur veckans sparade önskemål genom att receptlistan filtreras
  (`WeekWish.joins`). Kosten är redan strikt där, men skälet är okänt i `MenuService`.
- Grupper: fasta dagar visas bara i gruppens vecka och någon väljer rätt för hand. De går aldrig genom `merge`.
- Alla andra rätter i förslaget kräver redan säker kost: platserna genom `withWeek` och `UsualWeek`, hushållets
  önskerätter genom `WeekWish.fits`. En nål utan tagg som tar "första rätten" tar alltså en rätt som följer
  veckans kost. Det låses med ett test genom generering och placering.
- `DishWishPlacement` letar upp den fasta dagens rätt i receptet som det är skrivet. En rätt som blir vegansk med
  ett byte skulle inte kännas igen när nålen har kost, och en önskerätt kunde ta dess plats.

## Ändring
1. `recurring_rule_pins.dart`: `merge` lägger `globalDietaryRequire` på varje nål. `lostToDiet` säger vilka
   fasta dagar som har recept, men inget som säkert följer veckans kost.
2. `parsed_menu_request.dart`: `RecipeConstraint.withoutDiets`, för frågan i punkt 1.
3. `menu_service.dart`: `lastRulesLostToDiet` efter varje generering.
4. `menu_week_scope.dart`, `week_wish.dart`, `veckomeny_week_pass.dart`: "Fyll i resten" talar om vilken kost
   receptlistan filtrerats på, bara för förklaringen.
5. `menu_generator.dart`: önskerätterna placeras bland rätterna som de lagas; recepten skrivs tillbaka efteråt.
6. `menu_viewmodel.dart`, `veckomeny_notices.dart`, arb: skälet läggs till i samma snackbar.

Texter (nya, i befintlig stil, `choiceAdjective` ger ordet):
- En dag: "Fast tisdag middag blev inte av: Tacos. Vi hittade inget veganskt recept som passar."
- Flera: "Några fasta dagar fick inget recept den här veckan. Vi hittade inget veganskt recept till tisdag och
  torsdag."

## Rörs inte
- Veckans tidsgräns gäller fortfarande inte fasta dagar.
- En fast dag vars egen text är en kost ("Vegetariskt") i en vecka utan kost fylls som förut av en vanlig rätt
  när inget passar, och en skriven nål med bara kost likaså.
- Allergier: skälet nämner bara kosten i önskemålet, aldrig någons allergi.

## Router
Nivå "single" (Product Manager, Security Architect), inga högriskträffar.

## Klart när
- Test: `merge`, `lostToDiet`, otaggat recept genom generering och placering, bytt rätt på fast dag bredvid en
  önskerätt, "Fyll i resten", texterna.
- `flutter analyze`, `test/unit/services/menu`, `test/unit/viewmodels/menu`, `menu_service`-testerna, berörda
  widgettester, `node tools/check_loften.mjs`.

## What this means in plain language
- Skriver man "veganskt" för veckan gäller det nu även de fasta dagarna. Appen lägger inte längre dit ett recept
  den inte vet är veganskt.
- Finns inget veganskt recept till den fasta dagen säger appen vilken dag det gäller och varför. Dagen kan då få
  en annan vegansk rätt ur förslaget, aldrig en som bryter mot kosten.
- Den fasta dagen ligger kvar till nästa vecka.
- Gruppers fasta dagar fungerar som förut.
