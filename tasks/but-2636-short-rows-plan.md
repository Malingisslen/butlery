# BUT-2636: korta ingrediensrader som fortfarande försvinner vid import

Regel: hellre en rad för mycket än en rad borta. En rad som inte läses kontrolleras aldrig mot
allergier. Föregångare: `tasks/but-2632-dropped-rows-plan.md`.

## Vägval

1. **Vad som räknas som mat när inget annat vittnar om raden.** Utan rubrik eller mängd intill
   (under metoden i klistrad text, ovanför första mängdraden) blir raden en ingrediens bara när
   HELA raden är mat som registret känner ("Hasselnötter", "Smör till formen", "Salt och
   peppar"). Alternativ: varje rad som innehåller ett matord. Det tar även "Krämig räkpasta med
   dill" och andra recepttitlar. Priset för valet: okänd mat på de platserna ("Nougat" ensam)
   missas fortfarande.
2. **Priset för det valet ändå.** Registret har också rätter ("Pannkakor", "Räkpasta") och
   kategoriord ("Fisk", "Kyckling"). Ett sådant ord direkt under sista steget i en klistrad text,
   eller direkt ovanför första mängden på en sida utan ingrediensrubrik, blir en extra rad och kan
   visa en allergen som inte finns i rätten. Den kan inte dölja någon.
   Frågan ställs också till listan i punkt 4, så "Is" och "Ål" ensamma räknas.
3. **Rad utan mängd under metoden: bara klistrad text.** På en webbsida står menyer och
   kategorier där ("Fisk", "Bröd"), och extra rader skulle bli vanliga. Webbsidan läser redan en
   ny del under en delrubrik med mängd. Priset: "Hasselnötter" ensam under metoden på en webbsida
   blir ett steg, som i dag.
4. **Tvåbokstavsord: en kort fast lista** (öl, ål, te, is, id, æg, øl). Alternativet, att behålla
   alla, släpper in "ok", "av" och "ml", som fotoläsningen ofta lämnar efter sig.
5. **Bildrad: bara bilder av mat.** Raden är okänd för allergikontrollen, så receptet blir "ej
   kontrollerat" i stället för felaktigt fritt. Pilar, hjärtan och bestick hålls ute.

6. **Räknad rad med okänd mat direkt under sista steget** ("2 pumpernickel"): läses, om ordet
   efter siffran har liten bokstav och raden inte är en räknare som känns igen ("87 kommentarer",
   "12 röster", ett datum). Alternativ: lämna den. Priset: en räknare som listan saknar blir en
   extra rad.

**Svagaste punkten:** punkt 3 i ändringen (rader under metoden i klistrad text), eftersom ett foto
läses samma väg och kan bryta en mening så att "hasselnötter" står ensamt. Skyddet är att raden
över måste vara ett avslutat steg och raden under inte får fortsätta meningen. Två mätningar
täcker fototext: `foto` i importgrinden (fyra recept, körs i CI) och kokbokskorpusen, som
ligger utanför repot och räknar om inläsningen ur sparad OCR-text (`tools/corpus_measure.dart`).
`test/corpus` i repot prövar verktygen och ingen fototext. Sjunker ett golv eller korpusens poäng
dras just den delen tillbaka och rapporteras.

## Orsaker (körda mot koden 2026-12-22)

**Klistrad text, `TextImportStrategy`**
- "Öl", "Ål", "Te", "Is": kortare än tre tecken stoppas på flera ställen efter varandra: <!-- claim-lint:ok length thresholds in the parser, not a count of repo things -->
  `RecipeSectionDetector.isGarbage`, `IngredientRowJudge.judge` (skräp vid högst två bokstäver),
  `isValidIngredient` och slutstädningen `_deduplicateIngredients`.
- "Naan": skräpmönstret för resten "na" är en teckenklass (`[na\.\s,]+`) och träffar hela ordet.
- "Smör till degen": `isValidIngredient` underkänner varje rad med "degen", "smeten",
  "blandningen" eller "efter gräddning". Under "Ingredienser" prövas råraden, utan rubrik den
  städade raden ("smör"), så raden försvinner bara under rubriken. **Även "2 ägg till degen"
  försvinner där.** Det stod inte i ärendet.
- Under metoden: när stegen har börjat blir varje rad utan enhet ett steg, och steg på högst tio <!-- claim-lint:ok length thresholds in the parser, not a count of repo things -->
  tecken kastas. "Hasselnötter" blir ett steg, "Räkor" försvinner. **Även "3 ägg" försvinner**, och
  under "Topping:" läses bara raderna med enhet. Det stod inte heller i ärendet.
- Ovanför första mängden utan rubrik: bara raden närmast mängden läses. "Räkor" över "Smör"
  försvinner. Samma fel som webbfallet, också nytt.

**Webbsida, `RuleBasedTier`**
- "Ål", "Te", "Is" och "🦐": `IngredientBlock._couldBeRow` frågar `IngredientRowJudge`, som säger
  skräp. "Öl" klarar sig genom glutenlistan.
- Rad ovanför första mängden utan rubrik: listan öppnas först vid mängdraden.
- "2 nötkluster" direkt under sista steget: klassificeraren ärver etiketten "steg" av raderna
  över, och `IngredientBlock._isStep` litar på den. Det befintliga testet är grönt bara för att
  "Svar till" står emellan. Ordlistan känner igen "nöt" i ordet.

## Ändring

1. `heading_word_lists.dart`: listan över tvåbokstavsmat. `isGarbage`, `isValidIngredient`,
   `IngredientRowJudge.judge` och `isPlausibleBareRow` frågar den, efter att punktlista, parentes
   och skiljetecken tagits bort.
2. `recipe_section_detector.dart`: "na"-mönstret kräver hela ordet "na". Ett ord för deg eller smet
   underkänner inte en rad där något står före "till", "i", "för" eller "efter" och raden inte
   har ett matlagningsverb. "Häll i smeten", "Smeten ska vara slät" och "Resten av smeten" hålls
   ute som i dag.
3. `text_import_strategy.dart`, under metoden:
   - Först prövas den befintliga regeln för kolonord: "Mjölk:" är en ingrediens (BUT-2242).
   - En delrubrik över en rad med mängd mat öppnar listan igen, som `_recipeLines` och webbvägen
     redan gör. Med kolon ("Topping:") blir den gruppens namn. Utan kolon ("Topping", "Till
     servering", ur den befintliga rubriklistan) öppnar den bara listan och raderna får ingen
     grupp, enligt BUT-2242. Medan listan är öppen igen går en rad som inte är mat tillbaka till
     metoden när den börjar med ett matlagningsverb, slutar med punkt eller utropstecken,
     fortsätter en mening eller önskar något ("Smaklig måltid"), och likaså en okänd rad efter en
     tomrad utan mat direkt under. Där stängs listan. En matrad längre ner läses ändå, så
     "Riven ost" efter "Toppa kakan" är kvar, men då inte med punkt efter ("Skalla mandeln."). "Nougat" direkt i listan är en rad.
     "Detta behövs:" avslutar de reglerna för listan, och en ny metodrubrik ("Gör så här") avslutar
     dem för raderna under delen.
   - Utan rubrik: en räknad rad utan verb ("3 ägg", "2 nötkluster", "2 pumpernickel") eller en rad
     som helt är känd mat blir en ingrediens i stället för ett steg, om raden över är ett
     avslutat steg eller en sådan rad, och raden under inte börjar med liten bokstav.
4. `text_import_strategy.dart`, ovanför första mängden utan rubrik: rader som helt är känd mat tas
   med, och korta namn mellan dem och mängden ("Räkor", "Nougat", "2 dl grädde"). Titel, sidord,
   portioner, tid och meningar bryter. Titeln bryter också när den står en gång till
   ("Pannkakor:"), så att raden under den ("Snabbt och gott") inte blir en ingrediens.
5. `text_import_strategy.dart`, slutstädningen: en rad som helt är känd mat kastas inte för att
   de mindre ordlistorna saknar den ("Naan" utan rubrik).
6. `page_text_rows.dart`: ny ren funktion bredvid `namesFood`: är hela raden känd mat? Bara
   bokstäver (så "#räkor" faller), ändamålet ("till servering") borträknat, delar vid "och",
   "eller" och komma prövade var för sig mot registret och tvåbokstavslistan. Där bor också
   frågan om en rad är en räknare och ingen mat. En siffra med högst två bokstäver efter ("1 r",
   "5 v") är ingen rad om bokstäverna inte är ett ord i tvåbokstavslistan ("2 öl").
7. `ingredient_row_judge.dart`: en rad med bara bilder av mat är inte skräp. "Salta" följt av bara
   känd mat ("Salta jordnötter") är ett matnamn och inget verb, i alla lägen på båda vägarna.
   "Salta fisken", "Salta och peppra" och "Salta jordnötter." med punkt är steg.
8. `ingredient_block.dart`: samma läsning uppåt från första mängdraden som i punkt 4, bara när
   ingen ingrediensrubrik finns. Sidans titelrad tas aldrig, och inte heller rätten när den står
   ensam igen under "Pannkakor - Sajten". En räknad rad utan verb och utan
   meningsslut är inget steg fast klassificeraren säger det; är maten okänd gäller det bara
   direkt under sista steget.
9. `recipe_parser_service.dart`: `parserVersion` höjs, annars svarar cachen med den gamla
   läsningen. Mekaniskt: radantal i `docs/architecture/ACCEPTED_LARGE_FILES.md`.

Inga nya AI-anrop, databasläsningar eller texter i appen.

## Acceptanskriterier

- Varje rött test nedan är grönt utan att testet ändras.
- Det som ska vara ute är ute: "ok", "av", "ml", pilar och hjärtan, "Häll i smeten", "2 Stek
  fisken", "Smaklig måltid", "#räkor", en mening bruten över rader, "87 kommentarer".
- "Räkor:" är fortfarande rubrik (BUT-2626) och "Mjölk:" ingrediens (BUT-2242). Ingen läsning av
  ingredienser inne i meningar.
- En rubrik utan kolon grupperar inga rader i klistrad text (BUT-2242).
- Importgrindens golv sjunker inte, och `extraIngredients` och `extraSteps` i
  `test/import_gate/floors.json` höjs inte. Inget befintligt test försvagas.
- Villkor för tier single (Data / ML Engineer, parsing & tagging integrity):
  - en rad försvinner aldrig för att den är kort eller okänd, bara för att den känns igen som
    något annat;
  - ingen ändring gör att ett recept läses som fritt från en allergen det tidigare inte gjorde
    på grund av en borttagen rad; importgrindens "falskt fria" är noll;
  - taggning, allergiregler och `kTagGeneratorVersion` rörs inte;
  - cachen kan inte svara med den gamla läsningen;
  - inga nya AI-anrop och inga nya läsningar eller skrivningar mot Firebase.
- Steg som inte är en ren matrad ligger kvar, ordagrant och i samma ordning.

## Verifiering

- Röda före ändringen, körda 2026-12-22: 67 röda, 46 gröna. <!-- claim-lint:ok measured test run, 2026-12-22 -->
  Gröna är befintliga
  test och de nya som vaktar vad som ska hållas ute.
  - ny `test/unit/services/import/short_ingredient_rows_test.dart`
  - `test/unit/services/parsing/parsers/ingredient_block_test.dart`
  - `test/unit/services/import/url_import_page_text_test.dart` (hela kedjan)
- `flutter test test/unit/services/import test/unit/services/parsing`
- `flutter test test/golden test/import_gate`
- Kokbokskorpusen och de sparade riktiga receptsidorna från BUT-2632, före och efter, lokalt och
  utanför repot.
- `flutter analyze --fatal-infos`
- `bash tools/check_before_push.sh` före push.

## Resultat (22 dec)

- Importgrinden håller alla golv; `floors.json` är orörd. Första körningen gav en extra rad på en
  sida ("8 bitar" under ingressen). Orsaken rättades och har ett eget test.
- Kokbokskorpusen (fototext, 379 verifierade recept): ingen rad försvann, 22 rader <!-- claim-lint:ok local measurement on a corpus kept outside the repo, 2026-12-22 -->
  kom till, nästan alla mat ("marsipan", "muskotnöt", "1 ägg"). Hel ingrediens 62,4 till 62,5 %, <!-- claim-lint:ok local measurement on a corpus kept outside the repo, 2026-12-22 -->
  steg oförändrat 73,9 %. <!-- claim-lint:ok local measurement on a corpus kept outside the repo, 2026-12-22 -->
  En rubrik till en annan rätt ("Tv cheesecake") lästes förut som steg och nu som ingrediens.
- 22 sparade receptsidor: ingen rad försvann. "1 saffran" kom med på en, och en webbplats fyra <!-- claim-lint:ok local measurement on pages kept outside the repo, 2026-12-22 -->
  sidor fick var sitt menyord ("gratänger") som extra rad.

## Lämnas, och varför

- **Okänd mat utan mängd och utan rubrik** ("Nougat" ensam under metoden eller ovanför listan):
  går inte att skilja från "Smaklig måltid" eller en meny.
- **Räknad rad med okänd mat längre ner på en webbsida**, inte direkt under sista steget: har
  samma form som sidans räknare. Under en ingrediensrubrik läses den.
- **Rad utan mängd under metoden på en webbsida:** se vägval 3.
- **Ensam matrad under ett steg som inte avslutas med punkt**, utan tomrad emellan: kan vara
  resten av meningen.
- **Bildrad i klistrad text:** bilder tas bort ur all klistrad text innan raderna läses. En
  ändring där rör titlar och betyg också.
- **Sidans första rad är en ingrediens** ("Räkor" överst utan titel): läses som titel.
- **"Jäst, lös upp i vattnet":** "lös upp" underkänner raden som i dag.

## Utöver ärendet

Tre fel stod inte i ärendet men tappar en allergen på samma sätt, i samma steg. De är med, enligt
koordinatorns regel "hellre en rad för mycket":
- "3 ägg" under metoden i klistrad text,
- "Topping" som öppnar listan igen under metoden i klistrad text,
- rader utan mängd ovanför första mängdraden i klistrad text ("Räkor" över "Smör").

"2 ägg till degen" rättas av samma ändring som "Smör till degen".

## Stakeholder check (router tier: single, 2026-12-22)

`python tools/stakeholder_router.py --json <filerna i lib>`: inga high-stakes-träffar. Panel: Data /
Integrations Engineer, Data / ML Engineer (parsing & tagging integrity), Financial Controller /
FinOps, Monetization / Subscriptions Lead. Villkoren står bland acceptanskriterierna. De är
skrivna av byggaren utifrån rollens uppdrag i `docs/architecture/ROLE_RESPONSIBILITY_MAP.md`,
ingen fristående granskare har gett dem.

## Öppna frågor

Inga till Malin.

## På svenska till Malin

- Appen tappar fortfarande några korta ingredienser när ett recept klistras in eller läses från en
  webbsida: "Öl", "Ål", "Naan", "Smör till degen", "2 ägg till degen" och en rad som bara är en
  bild av en räka. Efter ändringen kommer de med, så att allergikontrollen ser dem.
- Ingredienser under tillagningen i en klistrad text, som "Hasselnötter", "3 ägg" eller raderna
  under "Topping", blir ingredienser i stället för steg eller ingenting.
- Saknar receptet rubriken "Ingredienser" läses även det som står ovanför första mängden, som
  "Räkor".
- Priset är att en rad för mycket ibland följer med, till exempel namnet på en annan rätt eller
  ordet "Fisk" från en meny. Då kan en allergi visas som inte stämmer, men ingen döljs av det.
- En rad med bara en bild gör att receptet visas som "ej kontrollerat", för appen kan inte läsa
  bilden.
- Kvar att missa: mat appen inte känner till och som står ensam utan mängd under tillagningen
  eller ovanför listan, en ensam ingrediens under tillagningen på en webbsida, och bilder i
  klistrad text.
- Redan sparade recept ändras inte. Ändringen går att backa.
