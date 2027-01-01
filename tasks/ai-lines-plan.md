# AI pekar ut raderna på receptsidor utan receptdata (BUT-2609)

Beslut: Malin 2026-12-27 08:30 UTC, kort "Hur ska appen läsa receptlänkar framöver?" → "AI när
receptdata saknas". Villkor samma dag 08:30–08:31: "Men att vi ser till att vi lär oss allt
eftersom", "Så att den på sikt kan slippa ai". Bara svenska och engelska sidor.

## Underlag

Mätningarna (sidor, facit, svar och siffror) ligger i projektets delade mapp `importjamforelse/`, i `resultat.md`
och `plan.md` där. De innehåller sajters text och läggs aldrig in i repot. Vald modell: gemini-3.1-flash-lite, med
2.5 som reserv. Båda frågorna provades utan svarsschema; ett schema kräver nytt prov.

## Så ska det fungera

1. Sidan hämtas som i dag. Är receptdatan på sidan hel (varor och steg, ingen rad med flera varor, och sidans egen
   lista har inga matrader som datan saknar)
   läser reglerna den. Oförändrat, ingen AI.
2. Allt annat, även det reglerna läst ur löptexten och ofullständig receptdata, hålls som reserv, och sidan
   delas i textrader. Är texten längre än gränsen (`MAX_PAGE_CHARS`) frågas inte AI:n: dagens väg, aldrig ett tyst klipp.
3. AI:n svarar bara med radnummer, och med ordagranna citat när en rad har flera varor. Appen tar orden
   ur sina egna rader. Ett nummer utanför sidan kastas. Stämmer ett citat inte ordagrant söks samma ord
   i böjd form på raden ("ris" mot "riset") och sidans ord används. Går inte det behålls hela raden om den är kort (gränsen sätts i del 2).
   I en lång brödtext tas raden inte med, men receptet får då inte stå som "fri från" (steg 5).
   Portioner godtas bara om talet står på raden eller raden intill.
4. Kontroll per vara, inte per rad: en känd matvara med mängd på en rad AI:n hoppade över, eller en vara som
   inte kom med ur en vald rad, ställs i en andra kort fråga. Rader den kallar recept, eller inte svarar om,
   läggs till på sin plats.
5. Är de överhoppade raderna fler än 40, eller fler än dubbelt så många som de valda, är det sidans andra
   recept: de läggs inte till. Där, när ett citat inte gick att hitta, och när en bortvald rad nämner en allergenvara som inte finns bland
   raderna, får receptet aldrig stå som "fri från": utfallet blir "okänt".
6. Reglernas läsning fyller i steg och portioner som AI:n saknar, och varor reglerna hittat utan
   mängd går genom samma kontroll.
7. Slut på läsningar, avstängt, fel eller nät borta: reglernas läsning, utan meddelande. Saknas samtycke:
   frågan enligt FO-27, en gång. Ett nej sparas och frågan kommer inte igen; det går att ändra i
   inställningarna eller med knappen "Läs med AI" (FO-86, BUT-2808).
8. Högst två betalda anrop per länk. Har radfrågan nått AI:n görs inte dagens extrahering också.

## Ändringar

Avsteg i del 1, med skäl: inget svarsschema till modellen (provet kördes utan), servern prövar svaret själv. Ett
citat som inte står på sidan släpps inte av servern utan lämnas utan rad, så att appen kan söka den böjda formen
(steg 3). För lång sida eller rad ger fel, aldrig ett klipp.

### Del 1, server (Opus)
- [x] `functions/src/llm/page-lines.ts` (ny): egna instruktioner med egen version, tolkning och
      kontroll (heltal inom sidan, citat, portionstal). Rena funktioner.
- [x] `structure-recipe.ts`: lägena `pageLines` och `skippedLines` tar `lines: string[]`, aldrig hopslagen text.
      Egen gren efter nödstopp och rensning, före `getPromptsConfig` och språkinstruktionen (den motverkar
      ordagranna citat). Tak på antal rader, radlängd och total längd. Okänt läge ger fel i stället för `extract`.
- [x] Personuppgifter rensas RAD FÖR RAD, numrering efteråt. Dagens mönster går över radbrytningar och slukar
      rader ("Storgatan" följt av "2 dl mjölk"). Test: antal rader oförändrat, "0 120 300", "mormor" + "Mjölk 2 dl".
- [x] `gemini-client.ts`: 3.1 i `eu` först, temperatur 0, 6 000 svarstokens; 2.5 i `europe-west4` som reserv.
      `generateWithFallback` och `usedModelId` har 2.5 inbyggt i dag: rätt modell i kostnad och logg. Google kan
      stänga reserven när som helst, så reglerna är den provade sista utvägen.
- [x] Provsparandet (`captureLlmSample`) anropas uttryckligen med källan, aldrig för YouTube. Nya lägen i
      `docs/security/llm-sample-retention.md`.
- [x] `parse-tier-vocabulary.ts` och `log-parse-event.ts`: nytt namn på vägen, och orsaken `noRecipeData`.
- [x] Tester: `page-lines.test.ts` (påhittat nummer, påhittat citat, instruktion gömd i sidan, tomt och avkapat
      svar), `structure-recipe-page-lines.test.ts` (modellordning, reserv, kostnad, samtycke, okänt läge),
      `vertex-region.test.ts`, `gemini-model-pricing.test.ts`.
- [x] `docs/architecture/llm-versions.md`, och arbetsflödeskartan om dess `triggers` träffas.

### Del 2, app (Opus: varor och allergener)
- [x] Radläsaren: `lib/services/parsing/page_lines.dart` om den ger samma rader som mätningen, annars utökad.
- [x] `lib/services/import/page_lines/pointed_recipe.dart` (ny): nummer och citat till recept, delrubriker blir grupper.
- [x] `page_lines/skipped_food_lines.dart` (ny): steg 4–6 med appens egen matordlista.
- [x] `page_lines/page_lines_reading.dart` (ny): ordningen, de två anropen, sammanlagd kostnad (`usedLlm`, `llmCost`).
- [x] `url_import_strategy.dart`: reglernas läsning ur löptext (kvalitet från 0,65) och ofullständig receptdata
      returneras i dag direkt; de hålls i stället. Anropet ligger efter robotkontrollen och uträkningen av inlägget,
      före första `readHtmlText()`. Respekterar `skipLlm`, `plainHttpOnly` och `ImportCancel`. Flagga av ger exakt
      dagens ordning.
- [x] `llm_service.dart`, `llm_models.dart`, `llm_enhancement_service.dart`: nya svarstypen räknas som lyckad med
      rätt kostnad. Andra frågan får en egen typ: kostnadstaket gäller, men den räknas varken mot de 30 läsningarna
      eller de 20 förbättringarna. Misslyckas första frågan skickas inte den andra. Svar utan nya formen avvisas.
- [x] Spärren mot "fri från" i steg 5: egen signal på receptet, på samma sätt som `missing_part_guard.dart`.
      Test hela vägen till allergiutslaget.
- [x] Samtycke: bara `consentMissing` följer med ett recept som reglerna läst, aldrig kvot eller avbrott. Ny text
      i dialogen (sv/en): "Appen hittade inget helt recept" är fel när reglerna läst något. Nej sparas.
- [x] `parser_shadow_sampler.dart` undantar det nya namnet, som `'LLM'`.
- [x] Remote Config `enable_ai_page_lines`, AV från start.
- [x] Tester med egenskrivna sidor (aldrig sajters text): deg med två bakverk, vara utan mängd, mängd och vara på
      skilda rader, två varor på en rad med bara den ena citerad, många receptkort, köplänkar, dubblettlista,
      kommentar med mängd, för lång sida, avbruten import, YouTube-länkad sida.

### Del 3, lära sig och på sikt slippa AI
- [x] Mått: andelen länkar som läses med AI, ur importloggen (vägens namn och `noRecipeData`). Ingen sidtext, ingen
      ny personuppgift.
- [ ] Varje prov: de låsta sidorna plus minst 15 nya osedda. Samma poängsättning. Resultatet som en rad
      i samma tabell: regler, AI, andel som behöver AI.
- [ ] Där AI och regler skiljer sig på våra egna provsidor noteras feltypen. En regel byggs när samma
      feltyp finns på minst tre sajter, aldrig för en enskild sida.
- [ ] Policyn tillåter redan rättelseloggen, importloggen och prov från AI-läsningen i 30 dagar. Inget
      nytt samlas in från appen.

#### Går det att slippa AI?
- Provet 2026-12-27 (siffrorna i `resultat.md`): sajtmallar räcker inte. En liten egen läsare räcker inte ensam, men
  där den och reglerna är överens hade de rätt varor. Det är vägen: AI:n hoppas över sida för sida när två egna
  läsare är överens.
- Nästa steg efter del 2, eget beslut: hämta minst 1 000 publika sidor själva, låt AI:n peka ut raderna, träna
  en större modell och mät mot de låsta sidorna. Kontrollera först leverantörens villkor för att träna på AI-svar.
- AI stängs av när den egna läsningen, på låsta och minst 100 nya sidor, har minst lika många rätt som
  AI:n, ingen tappad vara och ingen falskt fri. Då får Malin ett kort. Fram till dess visas andelen i varje prov.
- Förberett redan i del 2: radläsaren är gemensam, så en egen modell får samma indata som AI:n.

### Policy och påslag, i den här ordningen
- [ ] 1. Serverdelen i staging, grönt prov, sedan prod med ifyllt `functions_only`.
- [ ] 2. Policyn, version 1.92 (läggs in först när 1.91 är i main): text från webbsidor går till EU-multiregionen, `europe-west4` är reserv. Lydelsen GODKÄND av Malin
      på kort 2026-12-27 09:03 UTC: "Text från webbsidor bearbetas i Googles EU-multiregion (inom EU), övrig text i Nederländerna.
      Är AI-modellen inte tillgänglig på den ena platsen används den andra. Ingen överföring till USA."
      Kopiorna är inte lika, rätta var för sig: `assets/legal/privacy_policy_{sv,en}.md`, `docs/legal/privacy_policy{,_sv}.md`,
      `docs/ops/play-data-safety-runbook.md`. Ny policyversion ger inget nytt samtyckeskrav (egen version).
- [ ] 3. Appdelen inne och provad.
- [ ] 4. `enable_ai_page_lines` på.

### Löftesrader
- [x] Nya rader i `docs/loften/formularet.md` (FO-80 till FO-83): AI läser länkar utan receptdata; text ur sidan, aldrig AI:ns ord;
      överhoppad matrad tappas aldrig tyst; appen ska på sikt klara sig utan AI (mått och gräns). Raderna FO-35 och FO-77 ändras i del 2, när appens läsning ändras.

Samtyckestexten i dialogen: Malin valde "Byt till den nya" på kort 2026-12-27 17:48 UTC. Den nya lydelsen visas när
`enable_ai_page_lines` är på, annars den gamla. Ingen ny samtyckesversion.

## Klart när
- [ ] `flutter analyze`, berörda tester och funktionstester gröna.
- [x] Hela kedjan i Dart mot riktig modell på de låsta sidorna: ingen tappad vara, ingen falskt fri, minst lika många rätt som i provet.
- [x] Prov 14:s nya sidor: kört 2026-12-27. En sida utan ingredienslista tappade riset för att citatet var omböjt;
      därav regeln om böjd form i steg 3.
- [x] Samma sidor genom den byggda appvägen: ingen tappad vara, ingen falskt fri. Kört 2026-12-27 med modellens
      inspelade svar på första frågan (den andra har inga inspelade svar): ingen vara tappad, ingen falskt fri. Samma dag med riktiga svar på båda frågorna, se `tasks/skipped-lines-plan.md`.
- [ ] Från importtråden, prov 14: sidor med receptdata där sidans egen lista har fler varor än datan läses som ofullständiga
      (steg 1), och steg som bryts mitt i en mening mäts i varje prov.
- [x] Reglernas väg oförändrad utan samtycke: samma svar som före på de låsta sidorna.
- [ ] Prov på telefonen: en blogg utan receptdata, en receptsajt med data, nej till AI, flygplansläge.
- [ ] Funktionen i staging grön, sedan prod med ifyllt `functions_only`. Policyn publicerad före påslag.

## Sammanfattning för Malin
När en receptsida är tydligt uppmärkt läser appen den själv, som i dag. På andra sidor får Googles AI peka ut
vilka rader som är receptet, och appen hämtar orden från sidan. AI:n kan alltså inte hitta på en vara. Hoppar den
över en rad som ser ut som en matvara frågar appen en gång till, och är det oklart följer raden med. Appen frågar en
gång om AI får läsa; säger man nej fungerar allt som nu. Varje prov visar hur stor del av länkarna som behöver AI, och när appens egen läsning är
lika bra och aldrig tappar en vara får du frågan om att stänga av AI:n.
