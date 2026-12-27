# Prov 14: småfel från kedjetestet

**Det här ändrar svar om allergi och kost:**
- Rader med engelska mått ("500 milliliters vegetable stock") får samma svar som raden med "ml" eller "g". Det kan
  vara "fri från" där raden i dag säger "vet inte".
- Uppslag på namnet "vita bönor" säger inte längre ägg. Raden sparades förut som "vita", som i registret är ett
  annat namn på äggvita.
- En flaska ("sprayflaska") läses inte längre som fläsk. Den raden går från "innehåller" till "vet inte", aldrig
  till "fri från".

Bas: main efter att PR 2153 (BUT-2745, version 2.4.31) har gått in. Inget Linear-ärende (arbetsytan är full).
Bygger på BUT-2744 (gångar) och BUT-2630 (namn på listan). Koden finns som en patch, skriven och testad på den gamla
basen innan planen var godkänd. Den är nu inlagd på den nya basen, och kontrollerna är körda där.

Router: tier single (Data/ML). Villkor: planens granskning och Data/ML-rollens villkor uppfyllda före commit.
Kostnad: ingen ny läsning eller AI. Versionshöjningen taggar om varje recept en gång.

## Orsaker (mätta med appens egna läsare)
1. "torkade vita bönor som du själv blötlägger ...": "ägg" i "blötlägger" ger mejerigången. Radläsaren tar bara
   färgordet som namn ("vita") och släpper "bönor".
2. "milliliters" är inget känt mått, så det hamnar i namnet. Med fotnot blir namnet bara "milliliters".
3. "4 medelstora morötter, skalade och skurna i skivor": radläsaren hittar inget namn efter "medelstora" och
   lämnar allt utom "skalade". Listans städning känner inte "skurna i skivor".
4. "soya", engelsk koriander och blomkål saknas i gånglistan.
5. "sprayflaska": utan prickar är "fläsk" + ändelsen "a" samma bokstäver som "flaska", så flaskan läses som fläsk.

## Ändringar
- [x] `shopping_aisle.dart`: läs inte "som du ..." och "blötlägg..."; lägg hör till kött; torkade bönor till
      torrvaror; soya, coriander och cauliflower får sin gång.
- [x] `crf_ingredient_parser.dart`: ett namn som bara är en färg tar med ordet efter (och "torkade" före);
      "medelstora" läses som "stora".
- [x] Samma fil: orden som inte följer med en färg (nu `_afterColour`) innehåller också "utan", "samt" och "från".
      "Utan" har ett test. Ingen rad hittades där "samt" eller "från" gör skillnad, så de två är otestade.
- [x] Ta reda på varför "2 medelstora gula bröd, skuret i bitar" och "2 medelstora gula purjolök, skuren i ringar"
      läses sämre än förut. Rätta orsaken och lägg båda raderna i testet, eller ta bort "medelstora" som "stora".
      Orsaken fanns redan för "stora" och "2 gula bröd": radläsaren känner inte "skuren i bitar" och lägger det i
      namnet. "Skuren i" läses nu som "skivad i". "Tunt skuren skinka" är oförändrad.
- [x] `unit_definitions.dart`, `ingredient_parser.dart` och `crf_ingredient_parser.dart`: engelsk stavning av
      metriska mått läses som den svenska. Inte i `_shortForms`, som servern speglar.
- [x] `shopping_line_cleaner.dart`: "skurna i skivor" och liknande tas bort efter kommat, "medelstora" först, och
      ett upprepat mått först i namnet ("(about 1 and 2/3 cup)").
- [x] `compound_head.dart`: "fläsk" och "läsk" hittas inte i "flaska"/"flaskor".
- [x] `tag_generator.dart`: `kTagGeneratorVersion` 2.4.32.
- [x] `.claude/rules/accepted-deviations.md`: en rad som börjar med SUPERSEDES och ersätter "it is 2.4.31". Den
      säger 2.4.32, att en flaska inte är fläsk eller läsk och att raden blir "vet inte", och att engelska mått ger
      samma svar som de svenska, "fri från" inräknat.
- [x] `docs/architecture/ACCEPTED_DEVIATIONS.md`: posten med samma tre delar och skälen, i samma ändring.

## Tester
- [x] `test/unit/services/shopping/shopping_aisle_test.dart` (punkt 1 och 4)
- [x] `test/unit/services/shopping/shopping_line_cleaner_test.dart` (punkt 2 och 3)
- [x] `test/unit/services/parsing/crf/crf_ingredient_row_reading_test.dart` (punkt 1, 2 och 3)
- [x] `test/unit/utils/text/ingredient_parser_test.dart` (punkt 2)
- [x] `test/unit/services/tagging/misread_rows_test.dart` (punkt 2 och 5)

## Klart när
- [x] Nya tester faller på den gamla koden med fel svar, inte med kompileringsfel.
- [x] Punkt 2: en rad med engelskt mått får samma svar för varje allergi och kost som raden med det korta måttet
      ("milliliters" som "ml", "grams" som "g").
- [x] Punkt 5: ingen allergi- eller kostmärkning går från "innehåller" eller "vet inte" till "fri från".
- [x] Gammal och ny kod körd på rader ur JSON-filerna under `test/` och `scripts/` och egna rader runt felen,
      varje skillnad läst.
- [x] Berörda tester, importgrinden, taggningens tester och analyze gröna.

## Risk och ångra
Störst risk: en rad med engelskt mått får ett felaktigt "fri från", om raden med "ml" redan hade det felet. Ångra:
backa ändringen och höj versionen till nästa nummer, så att recepten taggas om. Namn som hunnit sparas vid import
ligger kvar.

## För Malin
Det viktigaste först: recept med engelska mått, som "500 milliliters", får nu samma allergisvar som om det stod "ml".
En del rader går därför från "vet inte" till "fri från". Vita bönor kan inte längre tas för äggvita när appen slår
upp namnet.

Fem småfel rättas. Bönor hamnar inte längre bland mejerivarorna, "milliliters" läses som ett mått, morötterna heter
bara "morötter" på listan, och soya och engelsk koriander får rätt gång. Rapsolja i sprayflaska får inte längre
taggen fläskkött. Den raden visas i stället som osäker, eftersom appen hellre säger "vet inte" än "fri från".

Risken är liten, och ändringen går att backa. Då taggas recepten om en gång till.
