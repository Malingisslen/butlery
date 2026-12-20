# Löftesliggare: Näring per portion

> Löftesliggare, inventerad 2026-12-19 (CLAUDE.md regel 12). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut. Räkna status med `grep -c "| EJ BYGGT |" docs/loften/naringen.md`. EJ BEVISAT = inventeringen hittade inget bevis, inte att det saknas: verifiera innan du bygger om. Inventeringen gjordes med kodsökning, inte körning.


Källor: P = but-2499/plan.md, GP = grundsatt-plan.md, KR = kcal-ratt-plan.md, AV = adminvy-plan.md, AV2 = adminvy-del2-plan.md, LO = luckor-overlamning.md, U = underlag.md (alla i /mnt/project-files/but-2499/). Kod mot origin/main 91e73087c (19 dec). "EJ BEVISAT" = sökningen hittade inget, inte att det saknas. <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Ramar och visning
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-01 | Näringsvärden per portion i tabell på receptsidan | U:6 | BYGGT | recipe_detail/nutrition/nutrition_sheet.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-02 | Remsan av från start | U:7 | BYGGT | user_profile.dart showNutritionStrip = false | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-03 | Ingen visning i vecka, sök eller önskemål | P:275 | BYGGT | näringskod bara i recipe_detail + inställning | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-04 | Livsmedelsverket som källa, räknas i telefonen, ingen AI | P:9-11 | DELVIS | källa assets/data/livsmedel_naring.json; AI-frihet ej grep-verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-05 | Hushållets val vinner alltid | GP:16 | EJ BEVISAT | nutrition_viewmodel.dart sparar val; prioritet ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-06 | Standardmängd bara för smak och stekfett | P:10 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Mål och facit
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-07 | 9 av 10 facitrecept ≥90 % räknade, inga kontrollerade siffror fel | P:48; U:36 | DELVIS | målet "visar siffra rätt" mätt 19 dec (se N-12): 13 av 15 visade inom ±15 %, 7 av 22 öppna recept döljer siffran. Ingen spärr i CI, eftersom facit ligger utanför repo <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-08 | Vakt: hoppade rader ≤7,7 % | P:51-52 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-09 | Handfacit 30 recept, kcal ±10 % | P:53-54; KR | DELVIS | 30 poster i test/fixtures/nutrition_line_facit.dart; ±10 % ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-10 | Radfacit ~80 rader, ett fall per felklass | P:55-56 | DELVIS | 77 LineCase-rader i samma fil | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-11 | Korpus: 25 % hålls undan | GP:96 | EJ BEVISAT | "isHeldOut" finns inte i kod | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-12 | Blint facit 44 recept: ≥90 % visade inom ±15 %, ingen över ±30 % | KR:21-25 | DELVIS | öppna halvan (22 recept, `dart run tools/nutrition_blind_facit_eval.dart open`) mätt 19 dec 2026 med rubriker lästa som länkimporten läser dem: 15 visar siffra, 13 av 15 inom ±15 %, 0 över ±30 %; målet 90 % är EJ NÅTT. Förseglade halvan kördes 16 dec: 10 av 22 visar siffra, 9 av 10 inom ±15 %. Facit och rapport utanför repo (upphovsrätt) <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-13 | Två oberoende räknare, facit fryst | KR:32-33 | EJ BEVISAT | utanför repo | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-14 | Förseglad halva körs efter steg 2–4 | KR:65 | EJ BYGGT | ingen körning efter 16 dec (kräver nytt blint facit) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-15 | 100 nya webbrecept ≥85 % visar siffra | KR:23, 67 | DELVIS | mätt 16 dec 88/100 (projektminnet); ej i repo | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-16 | Kokboksfacit: täckning ≥85 % visar siffra eller redovisas | KR:24-25 | EJ BEVISAT | korpus 84,2 % 16 dec (projektminnet) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-17 | Korpusmätning före och efter i varje PR | P:100, 193 | EJ BEVISAT | PR-texter inte i repo | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-18 | Stoppregel: undanhållen ≥90 % under 60 % ger kort till Malin | GP:121-122 | EJ BYGGT | ingen mätning i repo | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-19 | Mätrapport-spärrar i CI | brief | DELVIS | path-triggers finns; ingen mätrapport-gate funnen | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-20 | Undanhållen fjärdedel redovisas separat | GP:88-96 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-21 | Linear BUT-2499 Done först när målet nåtts i riktiga appen | P:185-186 | EJ BEVISAT | Linear ej kontrollerad; ärendet är öppet | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Visningsspärr
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-22 | Visa siffra vid ≥80 % räknade rader | P:61-63 | BYGGT | nutrition_summary.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-23 | Saknad rad ≥15 % av räknad vikt stoppar | P:61-69 | BYGGT | nutrition_summary.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-24 | Rimlighetsgräns >1 600 kcal/portion döljer | KR:7, 41 | BYGGT | nutrition_summary.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-25 | Under 40 kcal/portion visas bara när varje rad räknats (Malin 19 dec, kort: "Dölj bara om ett recept saknar rader"; två av 44 blinda facitrecept ligger sanna under 40, så en hård gräns hade dolt riktiga siffror) | KR:7, 41; Malin 19 dec | BYGGT | `minKcalPerPortionWithGaps` i nutrition_summary.dart; test i nutrition_reliable_test.dart ("a very light dish with a left-out line is hidden as missing", provat rött utan villkoret) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-26 | Dölj när frityrfett kan väga tungt | KR:36-39 | BYGGT | soaksUpFat; isDeepFrying nutrition_line_state.dart; döljer sedan 20 dec bara när det friterade inte är huvudsaken, se N-101 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-27 | Dölj när saknad rad inte är "lätt" | KR:38-39 | DELVIS | _isLight finns; regeltext ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-28 | Tredjedelsgräns för "Ingår inte" | GP:141-143 | BYGGT | nutrition_summary.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-29 | Text "Kunde inte räkna ut näringen" (inte "säkert") | P:257; U:37 | BYGGT | app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-30 | Band och "Fyll i för att räkna"-lista i tabellen | P:132-141 | BYGGT | nutrition_unreliable_section.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-31 | Remsan visar "Kunde inte räkna ut" i stället för siffror | P:141-142 | EJ BEVISAT | nutrition_strip.dart ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-32 | "Beräknat på N av M" kvar när siffra visas | P:143 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-33 | Tomt recept, offline, recept utan portioner | P:203-205 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Rader och uppslag
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-34 | "A + B" och "X och Y" räknas båda | P:115 | DELVIS | "och"-par finns (nutrition_line_shapes.dart); "+" ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-35 | Ledtext före kolon, mängd i namn, knippa, saften av, rivet skal | P:117-119 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-36 | "eller"-rad räknas på första alternativet | P:78-82 | BYGGT | nutrition_calculator.dart ~122-130 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-37 | Valfria rader hoppas över med skäl "valfri" | P:121-122 | DELVIS | optional-flagga finns; skälet ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-38 | Nypa, aning och knivsudd räknas inte som saknade | LO:12-13 | DELVIS | pinchUnits (nutrition_calculator.dart) saknar knivsudd | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-39 | Icke-mat räknas inte som saknad | GP:44 | DELVIS | kind nonfood i CSV (4 rader); hanteringen ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-40 | Kopp = 1,5 dl | LO:18 | BYGGT | nutrition_line_shapes.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-41 | Tillståndsord kokt/torkad/light måste stämma, ≥40 kända felpar | KR:46-49 | DELVIS | nutrition_line_state.dart, nutrition_state_pairs.dart; antal par ej räknade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-42 | Nya rader: kokt ris/pasta/potatis, torkad svamp, kokosmjölk light, lättmjölk | KR:50-51 | EJ BEVISAT | enskilda namn ej kontrollerade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-43 | Ben och skal räknas som ätlig del, märkt Uppskattad | KR:57-59 | DELVIS | edibleShare nutrition_line_state.dart (kodtabell, inte kolumn edible_share som KR:11 valde) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-44 | Fritering, kokvatten, lag och marinad = Ingår inte | KR:60-61 | BYGGT | _pouredAway nutrition_line_state.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-45 | Okänd vara = närmaste släkting, märkt Uppskattad, knapp Ändra | GP:127-131 | BYGGT | nutrition_relative.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-46 | Släkting aldrig över gruppgräns; hushållets val vinner; allergier oförändrade | GP:127-133 | EJ BEVISAT | nutrition_relative_test.dart ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-47 | Hela ingrediensordlistan i näringstabellen | GP:28-41 | DELVIS | NUTRITION.csv ~1 955 rader; ~368 av 2 233 saknar rad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-48 | Dagens 393 poster och 409 alias får id eller extra_names | GP:98-99 | EJ BEVISAT | ej mätt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-49 | Stäm av 2 233 mot 2 235 | GP:100 | EJ BEVISAT | ej gjord i repo | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-50 | naring_matchning.json v2 och build med --check | GP:54 | BYGGT | assets/data/naring_matchning.json; tools/nutrition_table_build.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-51 | CI-lint: lv-id, g/dl, styckvikt, kcal-spann, tillstånd, färsk JSON | GP:113-118 | DELVIS | nutrition_table_lint_test.dart, nutrition_table_fresh_test.dart finns; kontroller ej lästa | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-52 | Volymvikter jämförda mot källor, >15 % flaggas | GP:74-80 | DELVIS | nutrition_weight_refs.csv; FLAG_LIMIT 0.15 i nutrition-review-data.ts; full jämförelse mot LV PM 2024 ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-53 | LV PM 2024 aldrig i repot | P:26; KR:12 | BYGGT | ADR-0050; inga PM-filer | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-54 | Licenskort PM 2024 | GP:81-82 | SKIPPAD | Malin 16 dec: "Bara som kontroll", inget mejl till LV | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-55 | "Räknat som" räknas som fullt räknad; 10 %-tak bara i rapport | helhetsgranskning 16 dec | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-56 | Ingen Atwater-kontroll | helhetsgranskning | EJ BYGGT | 0 träffar; ej beslutat att hoppa över | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-57 | Per-styck-visning parkerad | helhetsgranskning | SKIPPAD | parkerad, ingen kod | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-58 | Luckorna i ordlistan | LO:19-20 | DELVIS | helt saknade: lantleverkorv, sopprötter, peperoni; spirulina bara i JSON | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Livsmedelsval och insamling (del 4)
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-59 | "Välj livsmedel" på känd rad utan livsmedel | P:164 | BYGGT | app_sv.arb; nutrition_viewmodel.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-60 | Okänd rad får "Säg vad varan är" (efter BUT-2483 steg 2) | P:160-167 | EJ BYGGT | 0 träffar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-61 | Anonym kanal: livsmedelsval skickas, Claude granskar, tröskel 3 | P:84-91 | EJ BYGGT | väntar BUT-2483 steg 4 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-62 | Av-knappen "Allergener & kost" styr insändningen | P:87 | EJ BYGGT | ingen kod | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-63 | Väljarens text "Valet gäller alla recept…" | P:176-180 | EJ BYGGT | 0 träffar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-64 | Policytext godkänd av Malin före merge | P:180; U:38 | EJ BYGGT | ej i repo | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-65 | Analytics "kunde inte räkna visades" / "fyllde i rad" bakom samtycke | P:236-240 | EJ BYGGT | 0 träffar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-66 | Kantfall offline: inskicket tappas tyst | P:203 | EJ BYGGT | hör till del 4 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Tillgänglighet och varumärke
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-67 | Rad läses som en enhet; "Ingår inte" som rubrik och lista | P:249-250 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-68 | Remsan är en riktig knapp, minst 48 dp | P:247 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-69 | Test vid 200 % text och 320 px | P:198-199 | EJ BYGGT | ingen skärmkontroll gjord | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-70 | Manuell TalkBack-körning eller notering | P:254 | EJ BYGGT | ingen gjord | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-71 | Kontrast mätt; inga nya poster i known_a11y_findings | P:251-252 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-72 | Tyst signal: inget nytt när remsan är av | P:259-260 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-73 | Texter mot butler-voice-guide; engelska aldrig "safe" | P:263 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-74 | Inga nya färger, ikoner eller komponenter | P:144 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-75 | Goldens för näringsvyn | GP:146 | EJ BEVISAT | ej hittade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-76 | Widgettester för nutrition_sheet och nutrition_strip | P:198 | EJ BEVISAT | ej hittade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Granskning i adminvyn (G2)
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-77 | Fliken Näring: Stämmer, Fel, Ändra, formulär, livsmedelsväljare | AV:13-18 | BYGGT | nutrition_review_view.dart m.fl. (#1606) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-78 | Kö som "Väntande förslag" med knappen "Skapa granskning" | AV:22-24 | BYGGT | projektminnet: första förslaget #1626 skapades via fliken 19 dec (sökningen på texterna i lib gav 0 träffar: kontrollera namnen) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-79 | Bot-PR på bot/nutrition-changes | AV:24-36 | BYGGT | nutrition-change-pr.ts; #1626 mergad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-80 | Egen kötak 400 och delat lästak | AV2:11-12 | BYGGT | nutrition-change-pr.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-81 | Funktionen litar inte på kön (fältkontroll, signatur mot main) | AV:45-49 | EJ BEVISAT | filer finns; kontroller ej lästa | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-82 | Regler nutritionCreateOk; admin_data/naring_lv läs admin, skriv nej | AV:83-84 | BYGGT | firestore.rules | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-83 | Bredare radsignatur och mutationsprov per kolumn | AV:50-55 | DELVIS | nutrition_row_rules.dart; mutationsprov ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-84 | Malins godkännanden i nutrition_malin_review.csv | AV:40-44 | DELVIS | 1 rad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-85 | Granskning före lansering: 167 flaggade + ca 200 vanligaste | Malin 16 dec (kort) | EJ BYGGT | 1 Malin-godkänd rad av ~1 955 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-86 | "Vanligast först" (fält uses) | AV2:17-18 | BYGGT | nutrition_row_uses.csv | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-87 | Källor och licenser synliga i fliken | AV:79-82 | EJ BEVISAT | ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-88 | Seed-jobb för LV-vikter (103 rader) | AV:66-69 | BYGGT | workflow + funktion finns; seed prod 18 dec (projektminnet) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-89 | LV-läckvakt i CI | AV:97 | EJ BEVISAT | test ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-90 | Radering, Art. 15 och TTL för nutrition-kind | AV:76 | DELVIS | TTL-test finns; Art. 15/radering ej verifierade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-91 | Mark-applied för näringsförslag | AV:70-72 | EJ BEVISAT | ej sökt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-92 | Arbetsflödeskarta för admin-näring | AV:76 | BYGGT | workflow-map.html | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-93 | Privata artefaktsidan borttagen | GP:14 | BYGGT | #1616 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-94 | Fliken dold tills regler, funktion och adminweb är ute | AV:110-111 | EJ BEVISAT | allt i prod 18 dec enligt projektminnet | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-95 | Stagingkörning med riktig PR | AV2:37 | EJ BEVISAT | ej gjort enligt projektminnet | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-96 | Granskade rader räknas mot main | AV:47-49 | BYGGT | #1627 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-97 | ADR för valet av byggare | AV:97 | BYGGT | ADR-0050 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Övrigt
| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| N-98 | Kända olösta fall spåras: fiskfiléer, matjesfiléer, salta sillar, märkesprodukter, "paprikor i olika färger", 1 l olja utan friteringsord | 16 dec | DELVIS | "paprikor i olika färger", ordet efter ® och 1 l olja utan friteringsord lästa (`nutrition_row_shapes_test.dart`); fiskfiléer, matjesfiléer och salta sillar har ingen spårpost i repot | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-100 | Dolda och felräknade recept ska lösas per felklass, inte lämnas ("det låter som saker vi borde kunna lösa") | Malin 19 dec | DELVIS | radläsningen byggd (`test/unit/services/nutrition/nutrition_row_shapes_test.dart`): rader ihopslagna med "•", serveringsrad utan mängd som liten rad, namnet före kommat, isärskrivet sammansatt ord, styckdel av djur, ordet efter ®, "(à ca 150 g)", "paprikor i olika färger". Mätt 19 dec: 100 webbrecept 88 → 90 visar siffra; kokbokskorpusen 317 → 318 av 379, i dess undanhållna del 81 → 80 av 102 (soltorkade tomater är nu rätt livsmedel men saknar styckvikt). Livsmedelslistan kompletterad (`test/unit/services/nutrition/nutrition_food_gaps_test.dart`): smetana, färdig pizzadeg, rösti, färdiglagad risotto, 5-minuterssill, risgröt, mått i cm, styckvikt för soltorkad tomat, paket körsbärstomater, knippe rädisor, buljong skriven "tärning grönsaksbuljong". Mätt 19 dec efter listan: 100 webbrecept 90 → 92 visar siffra (rösti- och smetanarecepten); kokbokskorpusen 318 → 320 av 379, undanhållna delen 80 → 81 av 102; öppna facithalvan 15 → 17 av 22 visar, 15 av 17 inom ±15 %, men de två nya (web-11, korpus-19) är recept vars facit lästes när sillen och skotten valdes, så den siffran är inte oberoende. Fortfarande dolda bland webbrecepten trots rätt livsmedel: pizzan (w100-060, stoppas av rimlighetstaket vid 2 001 kcal per portion), arancini på kall risotto (w100-027) och på risgröt (w100-028). Läst därefter (`nutrition_row_shapes_test.dart`): vikten efter kommat vid ett stycke ("1 bit rotselleri, ca 200 g") och en rad som hänvisar till receptets eget grundrecept ("4 portioner risotto (se grundrecept)", räknades förut som okokt ris); 100 webbrecept 92 → 93 visar siffra (arancini på risotto, utan eget facit), öppna facithalvan och kokbokskorpusen oförändrade. Pizzan (w100-060) står kvar dold: 800 g deg, 90 g olja och burrata ger 2 001 kcal per portion enligt receptets egna mängder, så rimlighetsgränsen på 1 600 gör sitt jobb. Burkvikt för ost i olja är inte byggd, vikten på burken (265 g med olja) och vad som blir kvar avrunnet är inte verifierad. Tre fel från det nya blinda facit rättade (`nutrition_food_gaps_test.dart`, `nutrition_row_shapes_test.dart`; ingen siffra ur facit läst): "syrad grädde" räknades som vispgrädde 40 % och läses nu som crème fraiche 32 % (lätt: 13 %), en "laxsida" utan vikt fick en gissad filévikt på 125 g och saknar nu vikt tills receptet anger den, och en ersättning i parentes ("kan bytas ut mot valfritt vegokött eller tempeh") gör inte längre raden "valfri" eller till två livsmedel, så 400 g tofu räknas; en rubrik utan mängd ovanför raden för samma livsmedel ("Tofu" över "400 g fast tofu") är inte längre en lucka, också när livsmedlet är slutet på ett sammansatt ord ("Spenat" över "100 g babyspenat"). En tillredningsnot som "delad på mitten" hindrar inte längre att "1 hel vitlök delad på mitten" hittas, och varumärkesosten "Kvibille Ädel" läses som ädelost. Fett i badmängd i en rad (1 l olja, 500 g kokosfett eller mer) är frityrfett som hälls bort och räknas inte; receptet räknar bara fettet maten tar upp, se N-101. "Rörsocker strö" (Dansukker) och "rättika" hittas nu i livsmedelslistan (`nutrition_food_gaps_test.dart`). Saknas: tryffelcrème (inget livsmedel i Livsmedelsverkets tabell), rubriker utanför importens ordlista som fortfarande blir rader ("Pannbiff", "Tryffelmajonnäs"), sidor där kameran blandat brödtext i raderna | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-99 | Mockup godkänd av Malin före vyändring | GP:149-151 | BYGGT | godkänd 7 och 16 dec | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| N-101 | Friterade rätter där det friterade är huvudsaken får en uppskattad siffra: 7 % av det som läggs i oljan (10 % med panering, smet eller deg), aldrig mer än oljan i recepten; sås, tillbehör och annat i andra sektioner tar inget upp, smet under egen rubrik hör till det friterade, varje bad får bara sin egen sektion; annars fortsatt dolt | Malin 20 dec (ersätter att friterat alltid döljs, 16 dec); lagad 20 dec 17:05 ("Laga friterat") | BYGGT | `nutrition_baths.dart`, `test/unit/services/nutrition/nutrition_baths_test.dart` (pommes inom 10 % av Livsmedelsverkets pommes frites; nuggets 234 mot 221 och friterad fisk 188 mot 212 kcal per 100 g inlagd vikt, båda inom 20 %; ärtkräm och remoulad tar inget upp; smet under egen rubrik; två bad i varsin sektion). Mätt men ej inom 20 %: friterade räkor med mjöl 211 mot 287 och kyckling i frityrsmet 191 mot 310 kcal per 100 g (smet tar troligen upp mer än 10 %, ej justerat utan fler mätpunkter) | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| N-102 | Inlagt som tillbehör räknar lagens andel mat / (mat + lag) på vikt; en ren inläggning (den inlagda maten är minst hälften av det som ätes) döljs som förut. Lagen känns igen på förhållandet: ättika, ättiksprit eller vinäger med socker eller salt, vätskan (ättika + vatten) minst 30 % av matens vikt och ättikan minst en tiondel av vätskan, inte på 40 g ättiksprit; kryddor i lagen (ingefära, peppar, lagerblad m.fl.) är inte mat | Malin 20 dec; ren inläggning döljs, lag på förhållande och kryddor 20 dec 17:05 | BYGGT | `nutrition_baths.dart`, `NutritionLine.wholeBrine`, `nutrition_baths_test.dart` (sill i 1-2-3-lag som tillbehör ger 18,5 ±2 g socker per 100 g mot LV:s 17,7–19,3; ren inlagd rödbeta och gurka med 30 g ättiksprit döljs; lite vinäger bredvid mycket mat är ingen lag; kryddor ur matens vikt). Mätt: snabbpicklad rödlök (web-13) döljs nu, den låg +34 % som visad | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| N-103 | Täckningen för vanliga recept i facit 4 höjs genom att rätta allmänna felklasser, inte enskilda recept: tillagningsord i parentes ("tagliatelle (torkad)") och "ej light" läses rätt, vanliga portions- och förpackningsmått finns för pasta, nachochips, mascarpone, rucola, blåmusslor, "kikärtor" utan tillagningsord är burk (avrunna) | Malin 20 dec (ersätter inte N-14, facit 4 är nytt mått) | DELVIS | `nutrition_line_state.dart` (negation, okokt), `Butlery_Ingredients_NUTRITION.csv`; tester `nutrition_food_gaps_test.dart`, `nutrition_line_state_test.dart`; öppna delen av facit 4 visar 25 av 39 vanliga (var 21), 19 av 25 inom ±15 %, en över ±30 %; varumärkesnamn ("Zeta Linguine", "Anamma", "Kelda") och rubrikrader utan mängd är ännu inte lösta | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
