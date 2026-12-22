# BUT-2632 och BUT-2633: riktiga ingrediensrader som försvann vid import

## Orsak
**BUT-2632, webbsida utan maskinläsbart recept (`RuleBasedTier`)**
- `SwedishLineClassifier.classifyLine` ger en rad utan känt matord eller enhet etiketten titel
  eller skräp. `extractStructureFromSections` kastar sådana rader utan spår.
- `ViterbiContextProcessor` räddar dem bara när de står direkt intill en ingrediensrad. En tom rad
  emellan bryter kedjan, och då försvinner raden. Rubriken "Ingredienser, 8 portioner" läses
  dessutom som portionsuppgift och inte som rubrik.
- Samma fel, annan väg: tidsmönstret saknar ordslut. "2 hg räkor", "2 hela ägg" och
  "3 hasselnötter" läses som en tid i timmar och kastas, även utan tom rad.

**BUT-2633, text (`TextImportStrategy._recipeLines`)**
- "Prenumerera", "Visa alla", "Mer från" och "Gillade du" behandlas som receptets slut. Allt under
  kastas tills en ingrediensrubrik eller delrubrik kommer, även när raden är en knapp mitt i.

## Vägval
- Hellre en skräprad kvar än en riktig rad borta. Alternativet (kasta vid tvekan) är felet som
  rättas här. Priset: skräprader som användaren får ta bort i formuläret. Efter en knapp i en text
  utan rubriken "Gör så här" kan det bli många: titlar på relaterade recept längre ner på sidan
  kan bli ingredienser eller steg, se "Kvar".
- "Räknudlar för 4 personer" i listan läses både som ingrediens och som portioner. Alternativet
  (bara portioner) kan dölja en allergen. Priset: "Sallad för 4 personer" blir en extra rad. En
  portionsrad utan matord ("Recept för 4 personer") är bara portioner.
- En rad som börjar med en mängd mat läses även efter "Kommentarer" och "Fler recept".
  Alternativet (sluta helt där) tappar ingredienser under en annonsruta mitt i receptet. Priset:
  en kommentar som "1 dl grädde extra" kan bli en ingrediens.
- Svagaste punkten: rader utan mängd och utan känt matord, se "Kvar".

## Ändring
1. `swedish_line_classifier.dart`: tidsmönstret kräver att ordet tar slut. Portioner och tid som
   står på en räddad rad läses också, om sidan inte anger dem själv.
2. Ny `lib/services/parsing/parsers/ingredient_block.dart` (ren funktion): vilka kastade rader som
   står i ingredienslistan. Listan börjar vid en ingrediensrubrik eller en rad med mängd mat och
   slutar vid metoden. Under metoden börjar en ny lista bara vid en ingrediensrubrik eller en
   delrubrik över en rad med mängd, samma regel som textvägen. En rad i listan står kvar om den inte själv är sidtext
   (`PageTextRows.find`), näringsruta, tid eller portioner, eller löpande text.
   `extractStructureFromSections` frågar den, så både den regelbaserade och den neurala
   klassificeraren omfattas.
3. `rule_based_tier.dart`: spärren mot menytext bedömer bara klassificerarens egna rader. Annars
   kan de få hela sidan att underkännas. Spärren är i övrigt oförändrad.
4. `heading_word_lists.dart`: egen fråga för rader som kan vara en knapp eller annons inne i
   receptet. `recipeTrailerKind` ändras inte.
5. `text_import_strategy.dart`, `_recipeLines`: efter en sådan knapp fortsätter receptet så snart
   en rad med mängd mat, ett matlagningssteg eller en rubrik följer, och raderna däremellan
   följer med utom sidtext enligt `PageTextRows.find`. Följer inget sådant står bara rader kvar
   som kan bli ingredienser. En rad med mängd mat läses också efter "Kommentarer", "Fler recept"
   och en näringsruta, men den öppnar inte receptet igen.
6. `page_text_rows.dart`: priser, portionsväljarens knappar och receptkortets svårighetsgrad och
   måltid räknas som sidtext.
7. `recipe_parser_service.dart`: `parserVersion` höjs, annars svarar cachen med den gamla läsningen.

## Acceptanskriterier
- I ingredienslistan står raden kvar vid tvekan. Undantaget (efter en knapp, utan att receptet
  fortsätter) står under "Kvar".
- Sidtext som säkert känns igen hålls ute med samma definition som BUT-2629.
- Kommentarer och relaterade recept hålls ute som i BUT-2455, utom rader som börjar med en
  mängd mat.
- Ingen läsning av ingredienser inne i meningar. Kolonrubriker som "Räkor:" förblir
  rubriker (BUT-2626). Regeln för "Mjölk:" gäller (BUT-2242).
- Inga nya AI-anrop.

## Utanför
- Ihopslagning i inköpslistan (BUT-2630) och redan sparade recept.

## Verifiering
- Nya test med påhittade namn, röda före rättelsen.
- Befintliga test för BUT-2455 och BUT-2629, golden för inläsning och importgrinden.
- Riktiga receptsidor körs lokalt före och efter, utanför repot.
- `flutter test test/unit/services/import test/unit/services/parsing`
- `flutter analyze --fatal-infos`
- `bash tools/check_before_push.sh` före push.
- Testfiler: `ingredient_block_test.dart`, `page_text_rows_test.dart`,
  `text_import_recipe_end_test.dart`, `url_import_page_text_test.dart`.

## Resultat (22 dec)
- Byggaren körde testkatalogerna ovan efter granskningens rättelser: alla godkända; analysen ren.
- 22 riktiga receptsidor lästa utan maskinläsbart recept: rader som saknades kom med ("smör, till
  stekning", "smetana", "fiskrom"). Ingen sida tappade en <!-- claim-lint:ok local measurement on pages kept outside the repo, 2026-12-22 -->
  listad ingrediens; två sidor gick från 6 och 11 saknade rader till 0; några fick 1–3 skräprader. <!-- claim-lint:ok local measurement on pages kept outside the repo, 2026-12-22 -->
- Importgrindens golv är oförändrade.

## Kvar, inte löst här
- Textvägen kastar i ett senare steg "Öl" och "Smör till degen" även under "Ingredienser", och en
  rad utan mängd under metoden ("Hasselnötter") blir ett steg eller försvinner.
- Webbsida utan ingrediensrubrik: en rad utan mängd ovanför den första raden med mängd läses inte.

- Efter en knapp där receptet inte fortsätter: en rad utan mängd vars matord ingen ordlista
  känner kastas (som före ändringen).
- Efter en knapp i en text utan rubriken "Gör så här" fortsätter läsningen så snart en rad med
  mängd mat eller ett matlagningssteg kommer. Då följer resten av sidan med: titlar på
  relaterade recept kan bli ingredienser eller steg, och en titel med ett matord kan ge en
  allergimärkning som inte stämmer. Den kan inte dölja en allergen.
- De klistrade textraderna ovan får ett eget ärende.

## Öppna frågor
Inga som ändrar bygget.

## På svenska till Malin
Appen tappade ibland riktiga ingredienser när ett recept lästes från en webbsida eller klistrad
text. Då kunde en allergen missas. De flesta sådana rader kommer nu med. Alla är inte lösta: i
klistrad text kan korta rader som "Öl" och "Smör till degen" fortfarande försvinna, och det får
ett eget ärende. Priset är att skräprader kan följa med. Oftast är de få, men på vissa sidor kan titlar på andra recept hamna
bland ingredienserna eller stegen. Ändringen går att backa.

## Stakeholder check (router tier: single, 2026-12-22)

Parsing integrity: the row stays when unsure, the classifier's drop is replaced by the page-text
definition that already exists. Cost: no new AI calls.
