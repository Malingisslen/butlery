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
