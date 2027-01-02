# BUT-2732: tre kända fel i inköpslistan för två veckor

Följer på BUT-2548 del 1 (PR 2088). Inget i appen skickar två veckor än (steg B3b).
Regel för alla tre: köp aldrig för lite, dubbelt är det mindre felet.
Allergier, schema och `firestore.rules` rörs inte.
Intressentroutern på de tre tjänstefilerna: tier single (Software Architect, Product Manager), inga högriskträffar.

## Ändringar

1. **Bock mellan skrivningarna.** `menu_shopping_list_writer.dart`, ny `other_week_lists.dart`
   - Skrivningen som tömmer den andra listan läser dess rader. Har en rad bockats eller ändrats för hand sedan
     den första skrivningen räknades, görs den första om en gång med den raden medräknad.
   - Annars ingen extra skrivning. Går omräkningen fel står maten på båda listorna till nästa synk, som i dag.
   - Omvänt: en rad som räknades som bockad och har bockats ur tas inte bort från den andra listan, annars
     står maten på ingen av dem.
   - Ångra-kvittot blir båda skrivningarna räknade ihop (`WeekListFollowNotice.merge`).
2. **"Slå samman dubbletter" av.** `week_buckets.dart`, `week_list_reconciler.dart`, `fresh_row_split.dart`
   - `SettledRow` bär rätterna i stället för bara receptens id.
   - En bockad rätt svarar för samma recept, vecka, dag, måltid och mängd. Finns den rätten inte kvar i menyn
     (flyttad eller ändrad) svarar den för samma recept om den köptes till minst lika mycket.
3. **Ordningen över veckor.** `fresh_row_split.dart`, `shopping_list_content.dart`
   - Samma vara ordnas på vecka och sedan köp. En rad utan vecka på egen lista räknas till listans vecka.

## Prov

- [x] Ett prov per fel som är rött före rättningen: `menu_shopping_list_writer_two_weeks_test.dart` (1 och 2),
  `fresh_row_split_test.dart` (3), och listvyn i `shopping_household_list_test.dart` (3).
- [x] `flutter analyze` på ändrade filer, `node tools/check_loften.mjs`.
- [x] Löftesraderna V-243 och V-262, avvikelsefilerna.

## Hittat men inte rättat

Nås i dag, med en vecka och "Slå samman dubbletter" av, på veckans egen lista. Mätt med tillfälligt prov 2026-12-26.
- Samma recept på två dagar med olika mängd: bocka 100 g av 300 + 100 g kyckling och nästa synk skriver ned den obockade
  raden till 100 g (`WeekListReconciler._duplicateRank` jämför bara recept).
- Två rätter med 300 g var: det köpta till tisdagen läggs i skafferiet, skafferiet drar av måndagens rad och bocken svarar
  för tisdagens. Inget kvar att köpa, 300 g för lite.

## För Malin

Inget syns i appen än. När två veckor kan skickas till samma lista ska den inte köpa för lite: en vara som
bockas av medan listorna skrivs hamnar inte på båda, och en bockad rätt räknas bara för sin egen dag. Det som
ska köpas först står först, även över två veckor.

Ärenden för de två äldre felen: BUT-2734 och BUT-2735.

---

# BUT-2548 steg B2: fyll två veckor och en Ångra

Bygger på den godkända planen (BUT-2545, "Del 2") och byggplanen A2, A3. B1 (orden), B3a (listan) och
BUT-2546 (bjudning) ligger i main. **Läsningen av "två veckor" förblir avstängd**: `MenuService` får inget
`readsWeeks` i `content_module.dart`, så inget här når appen.

## Ändringar

1. **Flytt utan ändrat beteende.** `veckomeny_placement_flow.dart` → `veckomeny_week_pass.dart` (`runPass`,
   `applyGeneratedToCalendar`, kvittot vid publicering). Befintliga prov rörs inte.
2. **Körningen.** Nya `lib/viewmodels/menu/week_pass.dart` (värdetyper), `two_week_run.dart` (ordning, andelar,
   utfall, inga widgets) och frågor, kvitto och Ångra i `veckomeny_placement_flow.dart` (inte en egen fil, så att ingen ny
   vyfil kommer till utan förhandsvisning).
   - Vecka 1, sedan vecka 2, var och en laddad i kalendern med sina egna fasta dagar, resor, ätare och allergier.
     Allergikollen körs per vecka som i dag och rörs inte.
   - Bara tomma platser. Full vecka hoppas över. Går vecka 2 inte att fylla står vecka 1 kvar och kvittot säger det.
   - Skärmen visar "planerar" över båda (`MenuViewModel.whilePlanning`), och vecka 1:s förslag läggs tillbaka efteråt.
3. **Inga upprepningar.** `MenuWeekScope.repeatRecipeIds` → `MenuScoringContext` → tre grupper i `MenuDraw`: ny, finns i
   andra veckan, ogillad. Tom mängd ger samma dragning som i dag. Önskade rätter i någon av veckorna hoppas över.
4. **Ångra.** `two_week_rewind.dart`: en `WeekRewind` per vecka. Veckan på skärmen går genom `rewindWeek`, den andra läses,
   kontrolleras och sparas med `saveRevision(previous:)`. `withContentOf` tar med `parties` och bjudningens rätter.
5. **Samma läsning överallt.** `WeekWishes` läser veckor med samma brytare som `MenuService`.
6. **Andelar.** `MenuWeekPass.firstShareOf`: ber man om fler än som får plats fylls en vecka med plats helt.

Rörs inte: `weekly_menu_plan_viewmodel.dart`, `calendar_weekly_menu_widget.dart`, `meal_actions`, `dish_sheet`,
`veckomeny_root_actions.dart`, `weekly_menu_plan_service.dart`, `firestore.rules`, `functions/`.

## Prov

- [x] `two_week_run_test`, `two_week_rewind_test`, `menu_draw_test` (upprepning), `parsed_request_for_pass_test`,
  `week_wishes_test`, `dish_wish_placement_test`, `menu_viewmodel_two_weeks_test`
- [x] `veckomeny_two_weeks_flow_test` genom den riktiga vyn: ätare, allergier och fasta dagar per vecka, läsningar räknade
- [x] Befintliga prov för veckomenyn oförändrade, `flutter analyze`, `node tools/check_loften.mjs`
- [x] Löftesrader V-275, V-276 uppdaterade, V-283 till V-287 nya

## För Malin

Inget syns i appen än. När det slås på: skriver du "meny för två veckor" fylls de tomma dagarna i veckan du tittar på
och i veckan efter, utan att rätterna upprepas i onödan, och en Ångra tar tillbaka båda. Störst risk är att den andra
veckan får fel ätare eller allergier; därför görs varje vecka för sig med samma kontroll som i dag.

---

# BUT-2548 steg B3b: båda veckorna till en inköpslista

Bygger på den godkända planen (BUT-2545, "Del 2") och byggplanen A4, A5. Räkningen, listans namn, `generatedForWeek`,
uppslaget efter skickade veckor, kvittot över två skrivningar, följningen, exporten och omvandlingen till delad lista
finns redan sedan B3a. **Läsningen av "två veckor" förblir avstängd**, så inget här når appen.
Intressentroutern på filerna: tier single (Product Manager, Software Architect), inga högriskträffar.

## Ändringar

1. **Inställningen.** Ny `lib/services/shopping/two_week_pair_store.dart`: ett par per konto på telefonen (första veckan och
   hushållets id). `account_pref_keys.dart` tömmer den vid utloggning. Registreras i `content_module.dart` och ges till
   vymodellen i `ui_module.dart` (utanför byggplanens lista, men vymodellen skapas där).
2. **Skicka.** Ny del av vymodellen, `weekly_menu_plan_week_pair.dart`: `shoppingSource` frågar efter båda veckorna, med en
   läsning av hushållets resor. "Min resa" skickar sin vecka ensam. Arkets mål och "uppdaterar" gäller båda veckorna.
3. **Sätts** när en önskan fyllt två veckor (`veckomeny_placement_flow.dart`, en rad). **Rensas** när paret skickats, vid
   Ångra för förslaget (`two_week_rewind.dart`), när en av veckorna töms, när vecka 2 är slut och vid utloggning.
4. **Bara vecka 2 har en lista.** `week_lists.dart`: paret får en ny lista med båda veckornas namn och vecka 2:s egen lista
   töms, i stället för att vecka 1 läggs på en lista som heter "vecka 1".

Rörs inte: `calendar_weekly_menu_widget.dart`, arkets text och kvitton (B4), `firestore.rules`, `functions/`.

## Prov

- [x] `two_week_pair_store_test`, `weekly_menu_plan_week_pair_test`, `two_week_rewind_test`, `veckomeny_two_weeks_flow_test`
- [x] `device_prefs_classified_test`, `local_user_data_registry_test`
- [x] `menu_shopping_list_writer_two_weeks_test`: bara vecka 2 har en lista; vecka 2:s val, byten och tomma måltider
- [x] Befintliga: `week_list_follower_test`, `household_list_merge_test`, export och omvandling
- [x] `flutter analyze`, `node tools/check_loften.mjs`

## För Malin

Inget syns i appen än. När det slås på: har du fyllt två veckor med en önskan gäller "Till inköpslistan" båda veckorna
första gången, och de blir en lista. Tills du skickat vet bara din telefon att veckorna hör ihop. Är ingen hemma vid en
måltid köps inget till den, i båda veckorna.

---

# BUT-2548 steg B1b: fler sätt att be om två veckor

Trimmar ordläsaren från B1 efter blindprovet: 136 av 150 rätt (90,7 %), Malins golv är 95 %. Ingen allergi tappades
eller hittades på. **Läsningen förblir avstängd** (`readsWeeks`), så inget här når appen.
Intressentroutern på filerna: tier single (Product Manager, Security Architect), inga högriskträffar.
Godkänd av den ledande tråden 2026-12-27 som en del av den godkända planen, inte frågad till Malin på nytt.

Inga öppna frågor som ändrar bygget. Hellre en vecka för lite än två när en menades.

## Ändringar

`two_week_reader.dart` och `week_mention_judge.dart`, inga nya filer. Klasser av uttryck, inte enskilda meningar:

1. **Antal middagar.** Precis 14, 21 eller 28 middagar eller kvällar är två, tre eller fyra veckor, när inget annat
   antal veckor och ingen enskild vecka nämns. Antalet rätter står kvar i önskan. Inte "14 måltider", "14 luncher och
   middagar", "vecka 14 middagar", "14 middagar i månaden" eller middagar till frysen.
2. **Korta dagar.** "14d", "14 dgr", "14-dagsmeny".
3. **Dubbelt.** "Dubbla veckor", "dubbelvecka", "en halv månad", "veckomeny x2". Inte "dubbla veckomenyn", "x2 pers"
   eller "fisk i veckan x2".
4. **Två veckor i par.** "Nästa vecka och den därpå", "en meny för den här veckan och en för nästa".
5. **Engelska.** "Two week menu", "two weeks", "fortnight", bara intill ett ord för meny eller ensamt.
6. **Bara talet.** "Planera varje vecka, ta två i ett svep", "bara en vecka, jag ville ha två".
7. **Läst för mycket.** "Veckans meny" är en vecka. En kost eller ett test som varar i två veckor berättas, det beställs inte.
   "Två veckor är vi borta" ber inte om något.
8. Valet mellan flera nämnda veckor flyttas till `week_mention_judge.dart`, så att läsaren håller sig under 500 rader.

Rörs inte: numrerade veckor ("vecka 27 och 28"), som läses som i dag och är en egen fråga till Malin.

## Prov

- [x] `two_week_reader_test`: egna meningar per klass, med motexempel som ska förbli en vecka
- [x] `two_week_wish_facit_test`: de nya uttrycken runt allergifacit tappar eller hittar inte på någon allergi eller kost
- [x] Alla prov i `test/unit/services/menu` och `test/unit/viewmodels/menu`, `flutter analyze` på ändrade filer
- [x] Blindprovets 14 missar körda om: 10 rätt, de 4 kvar är numrerade veckor. De övriga 136 meningarna är inte körda om
- [ ] Nytt blindprov med osedda meningar innan läsningen slås på (V-275)

## För Malin

Inget syns i appen än. När läsningen slås på förstår appen fler sätt att be om två veckor, till exempel "14 middagar",
"dubbla veckor" och "nästa vecka och den därpå". Störst risk är att den fyller två veckor när du menade en. Därför
läser den en vecka när den är osäker. Innan den slås på görs ett nytt prov med meningar den aldrig har sett.

---

# BUT-2548 steg C: fler än 7 middagar eller luncher fyller två veckor

Källa: Malin 2027-01-01, "Jag tycker vi lika gärna kan bygga det. Fungerar det också då om man ber om fler än 7
middagar/luncher utan att specificera 2 veckor?" Beteendet nedan är det Malin fått berättat för sig av koordinatorn.
**`readsWeeks` slås inte på här.** Av ger samma läsning som i dag. Överlämningen `tasks/handover/two-week-*` låg helt i
main sedan PR 2199 och är borttagen. Intressentroutern på filerna: tier single (Product Manager, Security Architect),
inga högriskträffar.

## Ändringar

1. **Antalet avgör.** Ny ren funktion `lib/services/menu/parser/counted_weeks.dart`, efter den vanliga läsningen: fler än 7
   middagar eller fler än 7 luncher (siffror, ord, summor), räknat per måltid, ger två veckor. Talet måste både vara det
   tolken räknat och stå vid något som går att räkna som rätter, så "12 d vitamin" och "barn 10 och 12 år" räknas inte.
   Nämner önskan en vecka, en tid som är kortare, det som varit, frysen, en fest eller "att välja på" blir det en vecka.
   Ersätter regeln om precis 14, 21 eller 28 middagar i `two_week_reader.dart`.
2. **Antalen är summor.** `ParsedMenuRequest.countsAreTotals`: i "10 middagar och 5 luncher" gäller luncherna hela perioden. "5 middagar i
   två veckor" gäller fortfarande varje vecka. Även nya rätter och tillagningar delas.
3. **Inget försvinner.** `menu_week_pass.dart` lägger det som inte får plats på den sista veckan som fylls, `two_week_run.dart`
   räknar lediga luncher och hoppar över en vecka som inte får något, `usual_week.dart` skär inte bort något ur en summa, och
   brickan från vecka 1 följer med till vecka 2. Fler än 14 säger "Jag kan fylla två veckor åt gången."
4. **Ord.** "ingen kiwi, jag är väldigt allergisk", "… för jag är allergisk" och "… pga allergi" knyts till maten före som
   "jag är allergisk" redan gör (V-300). Maten är utesluten före och efter; bara den onödiga frågan försvinner.

5. **Felklasser ur det första blindprovet** (koordinatorn 2027-01-02). `plain_dish_counts.dart` skriver om varje sätt att
   räkna till "10 middagar" innan tolken läser, så veckan får lika många rätter som önskan räknar: "middagar: 15", "säg 12",
   "tolv middagsförslag", "elva middar", "10 matlådor till lunch", listor av rätter och "nej förresten 10". Engelska veckor
   och dagar läses i `english_weeks.dart`. "v 3 och 4 med fisk" är nu två veckor, liksom "en plan som räcker 2 veckor"; mat
   som räcker eller håller är det inte. Bara tal och måltidsord flyttas, och en lista med ett
   nej eller en allergi lämnas som den står.
6. **Felklasser ur det andra blindprovet** (koordinatorn 2027-01-02). `week_spellings.dart` stavar om veckorna innan de
   läses ("två vecka", "tjugoen dagar", "inte bara en vecka utan två"). Också "v 7, 8 och 9", "jul- och nyårsveckan",
   "fram till lönen om två veckor", "12 luncher att frysa in", "9 matlådor till jobbet, lunch alltså", "4 st fisk 5 st vego"
   och "sexton måltider, alla middag" läses. Hur länge mat håller är inga veckor att fylla, en summa i kronor är inga rätter,
   och "planera bara denna" gäller före två veckor som nämns i övrigt.

## Prov

- [x] `counted_weeks_test`, `two_week_reader_test`, `two_week_wish_facit_test`, `trailing_allergy_test`
- [x] `parsed_request_for_pass_test`, `two_week_run_test`, `usual_week_test`
- [x] `veckomeny_two_weeks_flow_test`: 17 middagar, 14 placerade, 3 i brickan, och användaren får veta det
- [x] `flutter analyze` på ändrade filer, `node tools/check_loften.mjs`
- [ ] Nytt blindprov av någon som inte sett reglerna, golv 95 %, innan läsningen slås på (V-275)

## För Malin

Inget syns i appen förrän läsningen slås på. Då fyller "10 middagar" två veckor, fem i varje, utan att du skriver två
veckor. "10 middagar och 5 luncher" ger fem luncher totalt. Ber du om 17 middagar fylls två veckor, tre rätter ligger
kvar i brickan och appen säger att den kan fylla två veckor åt gången. Skriver du "10 middagar den här veckan" blir det en
vecka. Störst risk är att appen läser ett tal fel och fyller två veckor när du menade en; Ångra tar tillbaka båda.

---

# BUT-2747: tre kantfall när två veckor hör ihop

Lästa i koden, sedan återskapade med prov som var röda före rättningen. Parsern rörs inte och `readsWeeks` slås inte på.
Intressentroutern på filerna: tier single (Product Manager), inga högriskträffar.

## Ändringar

1. **Ångra som nekas sent.** `two_week_rewind.dart`: paret avslutas när Ångra trycks och kommer tillbaka om ingen av veckorna
   gick att lägga tillbaka, också när det visar sig efter väntan på två sekunder. Lades en vecka tillbaka är det slut som förut.
   Ett par som fyllts sedan dess rörs inte. Stängs appen innan nekandet kommer är paret borta, som förut.
2. **En annan vald lista.** `MenuShoppingMergeReceipt.onChosenList`, satt i `menu_shopping_list_writer.dart`: paret står kvar,
   eftersom raderna där inte bär någon vecka. Förval, inte Malins beslut. Alternativet, att märka raderna med veckor, skulle
   låta följningen ändra en lista hon valt själv (V-245).
3. **"Behåll min" om en tömd vecka.** `weekly_menu_plan_week_pair.dart`: felet fanns bara när en annan vecka visades. Paret
   avslutas nu i båda fallen och kommer tillbaka om den sparningen också nekas.

## Prov

- [x] `two_week_rewind_test`, `weekly_menu_plan_week_pair_test`, `menu_shopping_list_generator_target_test`
- [x] `flutter analyze` på ändrade filer, `node tools/check_loften.mjs`
- [x] Löftesraderna V-286 och V-288, och genomgång av raderna från V-258 som var DELVIS

## För Malin

Inget syns i appen förrän två veckor slås på. Då gäller: går Ångra inte igenom hör veckorna fortfarande ihop, skickar du
varorna till en annan lista än veckans gäller nästa tryck på "Till inköpslistan" fortfarande båda, och har du tömt en vecka
och valt "Behåll min" går den andra veckan ensam.

---

# BUT-2548 rättningar efter prov i körande app (2027-01-02)

1. Listorna läses inte förrän Inköp öppnas: generatorn läser dem före källan och följet; veckomenyn läser dem en gång (bakom flaggan).
2. Bockens yta har ingen semantiknod och rubrikens nod sväljer sektionen: namnets nod når fram till ringen, `SectionBand` får egen behållare.
3. Chippet visar "utan X" (bara visningen; etiketten 'inget X' läses av parsern).
4. "Fyll i båda veckorna" när texten läses som två veckor (vårt förval, inte Malins).
5. Flagga `enable_two_week_menu`, av, som `enable_party_dinner`.

Prov: ett rött prov per fel före rättningen.

## För Malin

Efter omstart vet veckomenyn att två veckor hör ihop, den runda bocken går att trycka på, och tvåveckorsmenyn ligger bakom en avslagen brytare.

---

# BUT-2548: kortare väntan för två veckor

Mätt med 1 s fördröjning per läsning och sparning: kvittot kommer efter 1 s för en vecka (2 läsningar, 1 sparning)
och 7 s för två (7 läsningar, 2 sparningar). Mål: högst ungefär dubbelt. Routern på filerna: tier single (Product
Manager); den ledande tråden har även tagit med Security Architect.

## Ändringar

1. **`MenuRunReads`** (ny, `lib/viewmodels/menu/menu_run_reads.dart`), lever så länge körningen: veckorna och skafferiet
   den läst. Följer `WeeklyMenuPlanService.revisions` och `weekWrites`, så en sparad vecka ersätter den lästa och en vecka som
   skrivits någon annanstans läses om. En misslyckad läsning sparas inte.
2. **Veckorna.** Vecka 2 och förra veckan läses samtidigt i början. Vecka 2:s tur, vägen tillbaka till vecka 1 och
   "senast ätet" (`recent_plan_reader.dart`) använder det som redan är läst.
3. **Kvittot** kommer när vecka 2 ligger i kalendern, som för en vecka. Vecka 1:s sparning väntas fortfarande in, så en
   nekad vecka 1 stoppar körningen.
4. **Nekas vecka 2 efteråt** sägs det (`_tellOfLateRefusal`), paret upphör, och brickan och veckans önskan går tillbaka.
   Hann en annan enhet spara veckan först kommer "Behåll min" efter det rättade kvittot, med den första veckan kvar
   på skärmen, men inte efter Ångra.
   Ångra väntar in vecka 2:s sparning, högst två sekunder, innan den läser veckan.
5. **Skafferiet** läses en gång per körning. Statistiken väntas inte in i en körning över två veckor.

## Villkor från intressenterna

- Product Manager: en vecka fungerar som på main, med flaggan av eller på. Inget sägs vara klart som sedan nekas i tysthet.
- Security Architect: hushållets allergier, resor och önskans krav läses på nytt för varje vecka, aldrig ur minnet. En vecka
  sparas på den version den byggdes på, så en ändring från en annan enhet nekas som förut. Det lästa delas aldrig
  mellan konton eller körningar.

Rörs inte: allergifiltret, `firestore.rules`, `functions/`, sparningens innehåll.

## Prov

- [x] Rött före: `veckomeny_two_weeks_flow_test` räknar läsningar och väntan med 1 s per läsning och sparning
- [x] `menu_run_reads_test`, `two_week_run_test`, `two_week_rewind_test`, `recent_plan_reader_test`, vymodellens prov
- [x] `flutter analyze` på ändrade filer, `node tools/check_loften.mjs`

## För Malin

Två veckor ska gå ungefär dubbelt så långsamt som en, inte flera gånger så långsamt. Rätterna väljs på samma sätt och
allergikollen görs för varje vecka som förut. Kvittot kommer lite tidigare än i dag: när båda veckorna syns i kalendern.
Går den andra veckan sedan inte att spara byts kvittot mot ett som säger det. Störst risk är just de sekunderna mellan
kvittot och sparningen, så Ångra och ett nekat svar provas särskilt där.

---

# BUT-2858: hushållets allergier utan märkt grupp (2027-01-02)

Menyn läste hushållets allergier bara när telefonen hade en grupp märkt som hushåll. Raderar gruppens ägare sitt konto och
ingen vuxen kan ta över finns hushållet och delningarna kvar utan grupp. Då fick de andra rätter som en i hushållet inte tål.
Routern på de ändrade filerna: tier single (Product Manager, Security Architect).

## Ändringar

1. `HouseholdService.checkHousehold` frågar efter hushållet när ingen grupp är märkt. Svaret är ja, nej eller "går inte att veta".
   Menyns urval, "Vilka äter?" när läsningen misslyckas, delade recept och raden "Allergier i hushållet" frågar den.
2. Barnprofiler räknas som på main: utan märkt grupp också när "hushållets allergier" står som avstängt.
3. `groupsKnown` skiljer "inga grupper" från "grupperna gick inte att läsa". Gick de inte att läsa försöker appen en gång till,
   och annars räknas de vanliga allergenerna med och rätter med okänt innehåll lämnas bort.
4. Den egna listan läggs alltid till hushållets svar, så den finns kvar när uppslaget av det egna kontot misslyckas.
5. Allergier per måltid vilar så länge grupperna inte gått att läsa (`MealAllergenScope.isOn`).

## Villkor från intressenterna

- Product Manager: den som är ensam och vars grupper är lästa får samma meny som förut.
- Security Architect: en misslyckad läsning blir aldrig "inga allergier". Inget filter blir svagare än på main. Delade
  allergier läses som förut bara med giltigt samtycke, och inget nytt sparas eller delas.

Rörs inte: `firestore.rules`, `functions/`, samtycken, delningens innehåll.

## Prov

- [x] Rött före: `menu_pool_prefs_unmarked_household_test`, `friends_state_manager_test` ("groupsKnown")
- [x] Webbversionen mot lokal emulator för punkt 1: 2, 2 och 3 nöträtter före, 0, 0 och 0 efter
- [ ] Punkt 2 till 5 är provade i kodprov, inte i webbversionen

## För Malin

Om den som skapade hushållsgruppen raderade sitt konto kunde menyn föreslå rätter som någon i hushållet är allergisk mot. Nu
räknas allas delade allergier så länge hushållet finns, och barnens räknas alltid med då. Kan appen inte läsa grupperna är den
försiktig och undviker de vanligaste allergenerna, så menyn kan bli mindre tills läsningen fungerar igen.

---

# BUT-2857: fråga innan en rätt från brickan läggs där någon inte tål den (2027-01-02)

Malin 2027-01-02, beslutskort: "Ja, fråga först". Gäller när allergier per måltid är påslaget, för en vecka och för två.
Routern på de ändrade filerna: tier single (Product Manager), inga högriskträffar.

## Ändringar

1. `weekly_allergen_marks.dart`: märkena kan räknas för en vecka som inte är sparad än, med samma kod som kalenderns märken.
   Inga egna läsningar. Pågår märkenas läsning väntar frågan på den en kort stund, och saknas svaret heter det "Ej bedömd".
2. `weekly_menu_plan_tray_dishes.dart`: `trayWarnings` bygger veckan som den blir och säger vilka måltider rätten inte passar på,
   också matlådor på en bjudningsdag (V-292). Andra matlådor som följer med märks efteråt, som Malin valt (V-63).
3. `tray_dish_confirm.dart` (ny): en fråga för brickans vägar: tryck på en plats, dra, och "Ersätt".
4. Med valet av gör de tre vägarna som förut.

## Villkor från intressenterna

- Product Manager: rätten går alltid att lägga ändå, Avbryt ändrar varken veckan eller brickan, och en rätt som passar ger ingen fråga.

Rörs inte: allergifiltret, `firestore.rules`, `functions/`, sparningens innehåll, andra vägar att lägga en rätt för hand.

## Prov

- [x] Rött före: `veckomeny_two_weeks_allergies_flow_test`, dra. Tryck, ersätt, andra veckan, ej bedömd och läsningar provas i samma fil
- [x] `flutter analyze` på ändrade filer, `node tools/check_loften.mjs`
- [ ] Inte provat i körande app

## För Malin

Lägger du en rätt från brickan på en måltid där någon som äter inte tål den frågar appen först, till exempel "Innehåller
nötter för de som äter tisdag middag." med knapparna "Lägg ändå" och "Avbryt". Har appen inte kunnat bedöma rätten säger den det.
Frågan och märket i kalendern räknas på samma sätt, så de säger samma sak. Största risken är att frågan kommer ofta för den som
har många recept som inte är bedömda.
