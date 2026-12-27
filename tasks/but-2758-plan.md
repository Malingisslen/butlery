# BUT-2758: felvarning för ägg och mjölk i engelska recept

Beslut: Malin 2026-12-27, kortet "Får jag ta bort felvarningen för ägg och mjölk i engelska recept?", svar "Ja, ta bort
den". Det gäller orden "white" och "unsweetened" när de står ensamma som beskrivning. "Egg whites" och "evaporated
milk" ska varna som förut.

Router: `stakeholder_router.py` ger **full panel** (`ingredient_lookup_service.dart` räknas som hög risk). Panelen,
planens granskning och commit-grindarna sköts av huvudtråden och är inte gjorda när planen skrivs.

Kostnad: ingen ny läsning från servern och ingen AI (registret ligger i minnet). Versionshöjningen taggar om varje
recept en gång.

## Orsak (mätt med appens egen taggning)
Raderna är `1 Medium Onion (White, Yellow or Brown, Chopped)` och
`14 ounces Canned Coconut Milk ((1 can, 400ml) Full Fat, Unsweetened)`.

- **Ägg:** "white" är ett annat namn på äggvita i registret, och ordet i parentesen läses som en egen vara.
- **Mjölk:** ärendets förklaring stämmer inte. Appen bortser redan från namnet "unsweetened" (BUT-2608). Felet är att
  parentesen inte tas bort, för "unsweetened" och "400ml" är okända beskrivningar. Då letar appen i hela texten och
  hittar "milk" i stället för "coconut milk".

## Lösning
Registret ändras inte, varken CSV-filen eller Firestore. Rättningen läser raden och slår upp varan i det register appen
redan har. Namnet "white" finns kvar, så "3 whites" och "1 white" varnar som förut.

En rad läses utan sin beskrivning när allt detta stämmer:
1. Det som står efter första kommat eller parentesen är beskrivande ord ur en sluten lista, med "white" eller
   "unsweetened" bland dem. Ett ord utanför listan ("egg", "yolk", "milk", "of") gör att raden läses som förut.
2. För "white": ingen siffra och inget av "separated", "beaten", "whisked" och "lightly" i beskrivningen. För
   "unsweetened" får siffror stå med ett mått ("400ml", "1 can").
3. Det som står före är ett eget namn i registret ("royal icing" är det inte, så den varnar som förut), och den varan har själv inget ägg ("white") eller ingen mjölk
   eller laktos ("unsweetened"). "1 egg (white)" och "milk (unsweetened)" läses alltså som förut.
4. Raden varnar i dag för just ägg eller just mjölk. Andra rader rörs inte.
5. Ingen annan varning som användaren kan se försvinner. För "white" får ägg försvinna, för "unsweetened" mjölk
   och laktos, och det som följer av dem ("inte vegansk"). Annars läses raden som förut: "vegetarian meatballs, white"
   varnar kvar för gluten och kött, och "instant noodles (unsweetened)" för sulfiter.

Raden blir då **"vet inte", aldrig "fri från"**. Det ordnas med samma spärr som för felstavad mat (`unshown`). Ett
fel i regeln kan därför ta bort en varning men aldrig säga att maten är säker. Raden förlorar också sina andra "fri
från": "coconut milk (unsweetened)" är inte längre fri från gluten, och receptet kan förlora sin glutenfria märkning.

## Ändringar
- [x] `lib/utils/text/lone_description.dart` (ny, ren funktion): punkt 1 och 2.
- [x] `lib/services/tagging/ingredient_lookup_service.dart`: punkt 3 till 5, och spärren mot "fri från".
- [x] `lib/services/tagging/tag_generator.dart`: `kTagGeneratorVersion` 2.4.33.
- [x] `.claude/rules/accepted-deviations.md` och `docs/architecture/ACCEPTED_DEVIATIONS.md` i samma ändring: Malins
      beslut, vad det gäller, och att raden blir "vet inte".

## Tester
- [x] Ny fil `test/unit/services/tagging/lone_description_test.dart`, genom registret, uppslaget och taggningen:
  - de två raderna ur receptet varnar inte för ägg, mjölk eller laktos, och är inte "fria från" dem
  - riktiga ägg- och mjölkrader ger exakt samma svar som före ändringen, bland dem "3 whites", "1 white",
    "egg, separated (white)", "1 yolk, white", "sugar, 1 white", "milk (unsweetened)" och "evaporated milk (unsweetened)"
  - rader som annars hade förlorat en annan varning läses som förut: "vegetarian meatballs, white", "pizza seasoning,
    white" och "instant noodles", "instant oats" och "instant dry yeast" med "(unsweetened)"
  - pluralformen "onions (white)" varnar inte för ägg

## Klart när
- [x] De nya testerna faller på den gamla koden med fel svar, inte med kompileringsfel.
- [x] Gammal och ny kod körd på alla ingrediensrader ur testernas och skriptens JSON-filer och på egna rader. Varje
      skillnad är läst, och ingen rad går till "fri från".
- [x] Taggningens tester, importgrinden, övriga berörda tester och analyze är gröna.

## Utanför
Dessa rapporteras men rättas inte, för Malins ja gäller inte dem:
- samma falska mjölkvarning utan "unsweetened", till exempel "coconut milk (400ml)" och "soy milk, plain"
- "1 white or yellow onion", där "white" står före varan
- andra ensamma beskrivande ord som är namn i registret

## Risk och ångra
Störst risk: en rad med riktig äggvita som bara skrivs "sugar, white" tappar varningen och blir "vet inte". Ångra: backa
ändringen och höj versionen till nästa nummer, så att recepten taggas om.

## För Malin
Felvarningen du sa ja till tas bort. En lök som beskrivs som vit varnar inte längre för ägg, och osötad kokosmjölk varnar
inte längre för mjölk. Riktig äggvita och riktig mjölk varnar som förut.

Appen säger inte att raderna är fria från ägg eller mjölk. Den säger "Ej kontrollerat", så att ett misstag aldrig kan få
något farligt att se säkert ut. Det gäller hela raden. Ett recept med "coconut milk (unsweetened)" kan därför också
förlora sin märkning som glutenfritt.

En sak att känna till: om någon menar äggvita men bara skriver "sugar, white", utan siffra och utan ordet ägg, visar appen
nu "Ej kontrollerat" i stället för att varna för ägg. Risken är liten, och ändringen går att backa.
