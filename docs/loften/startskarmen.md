# Löftesliggare: Startskärmen med notiser

> Löftesliggare, inventerad 2026-12-19 (CLAUDE.md regel 12). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut. Räkna status med `node tools/check_loften.mjs --count`. EJ BEVISAT = inventeringen hittade inget bevis, inte att det saknas: verifiera innan du bygger om. Inventeringen gjordes med kodsökning, inte körning.


Källa: plan `/mnt/project-files/startskarmen/plan.md` (utkast 2, 7 dec), underlag BUT-2536/2537/2538/2540/2541/2543/2544 i `/mnt/project-files/`. Kod mot `origin/main` = 91e73087 (fetch 19 dec). Vägval-nummer = plan § A, B = plan § B. <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## A. Hem (vägval 1–8)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-01 | Hem i ordning: hälsning, Ikväll, EN tillfällig plats, Dina recept | plan vägval 1 | DELVIS | "Dina recept · {count}" finns `lib/l10n/app_sv.arb`. Tillfällig plats finns inte (ingen träff i `lib/views/hem`). | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-02 | Ikväll-band med [Börja laga] | plan vägval 1, 6 | BYGGT | `lib/views/hem/hem_section.dart` (hemStartCooking) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-03 | Tillfällig plats: högst ett kort ELLER ett band | plan vägval 1 | EJ BYGGT | Ingen plats i `lib/views/hem/` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-04 | Prio 0/1/2 och ömsesidigt uteslutande | plan vägval 1 | EJ BYGGT | Ingen träff | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-05 | Kort "Hur gick veckan?" + "Vi räknar med att ni lagade alla 5 middagar" + [Stämmer][Ändra] + X | plan vägval 2, underlag 2538 | BYGGT | week_review_card.dart, hem_week_review.dart under Ikväll i hem_section.dart; N räknar veckans alla middagar; test test/widget/views/hem/week_review_test.dart. X döljer bara kortet (Malin P2 2026-12-21, hushallet.md H-106) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-06 | Ändra-ark med förbockade middagar; rättens namn öppnar familjebetyg | plan vägval 2 | BYGGT | week_review_sheet.dart (ButleryCheckboxTile, lagade rader låsta "Lagad tisdag", namnet öppnar showFamilyRatingEntry); test week_review_test.dart (widget) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-07 | Fönster söndag kväll till onsdag; söndag först när rätt markerad eller klockan 21 | plan vägval 3 | BYGGT | week_review_window.dart (kWeekReviewSundayHour 21, sundayDinnerCooked); test week_review_window_test.dart (söndag 20:59/21:00, onsdag 23:59, torsdag, sommartid) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-08 | Söndagsrätt skrivs med dagens datum; befintlig spärr hindrar dubbel "Lagat idag" | plan vägval 3 | BYGGT | weekReviewCooks: cookedAt = min(18:00 den dagen, nu); en lagad-händelse samma dag låser middagen (weekReviewDinners); hemSundayDinnerCooked läser receptets lastCookedAt; spärren i recipe_detail_viewmodel.dart kvar; test week_review_plan_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-09 | Tyst avdrag från torsdag + review{auto} + band "Förra veckans varor drogs av · Ångra" (högst 3 dagar) | plan vägval 4 | BYGGT | WeekReviewService.check (auto), week_review_band.dart, kWeekReviewBandFor; test week_review_test.dart "settles with auto: true" | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-10 | Tyst avdrag rör bara närmast föregående vecka | plan vägval 4 | BYGGT | weekReviewWindow ger bara förra ISO-veckan; test week_review_window_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-11 | Tyst väg skriver inga lagad-händelser | plan vägval 4 | BYGGT | _settle skickar inga cooks när auto; test week_review_test.dart "writes NO cook events" | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-12 | Inget dubbelt avdrag: läs händelser inom veckan (≤7), "Lagad tisdag" låst | plan vägval 5 | BYGGT | cookEventsBetween + weekReviewDinners (händelse eller hushållets markering låser); answer och tyst avdrag körs en gång per vecka; test week_review_test.dart, week_review_plan_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-13 | "Inte i kväll" ersätter "Byt rätt" på planerad rätt; "Byt förslag" kvar för biblioteksförslag | plan vägval 6 | SKIPPAD | Malin 2026-12-20: Byt rätt byter kvällens planerade rätt på plats med Ångra i stället för "Inte i kväll" (se HM-04 i hem.md) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-14 | Ny dag väljs: ledig middag senare, annars byte med ej-fast dag där tiden passar, annars ark | plan vägval 7 | EJ BYGGT | "pick_new_dinner_day"/"pickNewDinner" 0 träffar; testfil saknas | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-15 | Band "Flyttad till torsdag" + [Ändra][Ångra]; ark med Nästa vecka och Stryk | plan vägval 7 | EJ BYGGT | "Flyttad till" 0 träffar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-16 | Dagvalet som ren funktion i `lib/services/menu/`, anropad av HemViewModel | plan vägval 7 | EJ BYGGT | Ingen träff | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-17 | "Något snabbt i kväll?" [Laga den][Byt förslag], rangordnat efter skafferi | plan vägval 7, underlag 2544 | DELVIS | `hemSuggestionPool` i `lib/viewmodels/hem/hem_suggestion_pool.dart`, "Byt förslag" `app_sv.arb`. Rangordningen efter skafferiet är byggd som Malin bestämde 2026-12-20 (se S-20): varor som snart går ut först. Texten "Något snabbt i kväll?" och "Laga den" saknas | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-18 | Rester: band "Lunchen i morgon var rester av den – ändra i veckomenyn" | plan vägval 8 | EJ BYGGT | 0 träffar. Kopplingsmätning (fält eller meal_box.takes) ej gjord | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-19 | "Nästa vecka" i arket och på Inte i kväll, med märket från BUT-2541 | plan vägval 7, Utanför | EJ BYGGT | Beroende av 2541. "Ta med nästa vecka" 0 träffar. Plan säger både "byggs efter märket" (vägval 7) och "väntar på 2545/2541" (Utanför): samma sak, ej motsägelse | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-20 | "Färskast närmast" (underlag 2544: rätten med mest färskvaror närmast) | underlag 2544, plan vägval 7; Malin 2026-12-20 23.04, kort "Rangordna efter färskvaror" cmsg_01W2hTjjYtozRHb8qudqGNLJGPbi99DuEkYZdaYyGp1Tt9 | BYGGT | Byggt som kortet säger: Ikväll-förslag med varor som snart går ut i skafferiet först, det som går ut tidigast först (inte flest färskvaror). `hemExpiringSoon`, `hemRankByExpiry` och `HemExpiryRanking` i `lib/viewmodels/hem/hem_suggestion_pool.dart` (bara varor med status expiringSoon och ingrediens, utgångna räknas inte), `HemPantryRead` i `hem_pantry_read.dart` (skafferiraden och rangordningen delar en läsning), `HemViewModel._showSuggestion`. Rangordningen ordnar bara om den allergenfiltrerade poolen; utan träff roterar förslaget per dag som förut. Test `hem_expiry_ranking_test.dart`, `hem_viewmodel_expiry_test.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-21 | Morgonbesked varje dag | underlag 2544; Malin 2026-12-06 (intervju) | SKIPPAD | Malins beslut 2026-12-06: Tina-påminnelse bara när något ska tinas, inget dagligt besked (underlag 2544) | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-22 | Vem lagar på Ikväll | plan Utanför | SKIPPAD | Plan Utanför (hushållsytan) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-23 | Tonåring i hushållets vecka ser inte Inte i kväll | underlag 2544 | EJ BYGGT | Ingen träff för teen/tonåring i `lib/views/hem` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-24 | Ingen AI i någon del | plan Kostnad | EJ BEVISAT | Inte kontrollerad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## B. Notisgrund (del 0)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-25 | Tidszon: flutter_timezone + tz.setLocalLocation vid start | plan B.0, underlag 2536 | BYGGT | `lib/services/notifications/local_reminder_service.dart`, `pubspec.yaml:37`, start `lib/app/butlery_app.dart`. Android-only (service:112) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-26 | LocalReminderService delar plugin-init med timertjänsten | plan B.0 | EJ BEVISAT | Ej kontrollerat mot `local_timer_notification_service.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-27 | Kanal "Veckoplanering", standardviktighet, inexact, ingen exakt-larm-fråga | plan B.0 | BYGGT | `local_reminder_service.dart`, `:312` (inexactAllowWhileIdle) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-28 | Kanal "Påminnelser om mat" (för tina) | plan B.0 | EJ BYGGT | 0 träffar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-29 | Payload local:planning:<måndag> + gren i notisnavigeringen | plan B.0 | BYGGT | `lib/services/notifications/reminder_schedule.dart`, `notification_deep_link_router.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-30 | Kallstart via getNotificationAppLaunchDetails | plan B.0 | BYGGT | `local_reminder_service.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-31 | /veckomeny får ett veckoargument | plan B.0 | EJ BYGGT | Ingen weekOf-parameter i `lib/core/router/app_router.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-32 | Inställningar > Notiser får avsnittet Påminnelser | plan B.0, vägval 11 | BYGGT | `lib/views/settings/notification_preferences_view.dart`, "Påminnelser" `app_sv.arb` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-33 | Lokala val per användare (ej Firestore) | plan B.0 | DELVIS | Per-användare-store `local_reminder_service.dart`; SharedPreferences ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-34 | Boot-mottagare i manifest | plan B.0 | BYGGT | `android/app/src/main/AndroidManifest.xml` (RECEIVE_BOOT_COMPLETED) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-35 | Inga Firestore-läsningar eller serveranrop för lokala påminnelser | plan Kostnad, Data | BYGGT | Ingen träff för planning/tina i `functions/src` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-36 | Reglage enable_planning_reminder | plan B | BYGGT | `lib/services/feature_flags/feature_flag_service.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-37 | Reglage enable_thaw_reminder, enable_not_tonight, enable_week_review | plan B.2–B.4 | EJ BYGGT | 0 träffar i `lib` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## C. Påminnelse att planera (del 1, BUT-2536)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-38 | Enskilda notiser 4 veckor framåt, id per vecka | plan vägval 10, underlag 2536 | BYGGT | `lib/services/notifications/reminder_schedule.dart` (weeksAhead = 4) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-39 | Veckor med meny hoppas över och avbokas när menyn sparas | plan vägval 10, underlag 2536 | BYGGT | `local_reminder_service.dart` (followPlannedWeeks), wiring `lib/core/di/modules/content_module.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-40 | Annan enhet: vid appstart läses nästa veckas dokument (≤1/vecka) | plan vägval 10 | EJ BEVISAT | followPlannedWeeks finns, men läsning vid appstart ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-41 | Tystnar av sig efter 4 veckor utan appöppning | plan vägval 10 | EJ BEVISAT | Ej kontrollerat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-42 | Ingen påminnelse förrän man tackat ja | plan header, vägval 11 | BYGGT | `local_reminder_service.dart` (cancelAll om ej aktiverad) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-43 | Erbjudandeark efter första menyn med brytare, [Slå på][Inte nu] | plan vägval 11, underlag 2536 | BYGGT | `offerPlanningReminderIfDue` anropas i `lib/views/veckomeny_view/veckomeny_placement_flow.dart` (`_publishedHandler`, när något placerats); arket `lib/widgets/menu/planning_reminder_offer_sheet.dart`, visas en gång (`offerShown`), swipe räknas som Inte nu; tester `test/widget/widgets/menu/planning_reminder_offer_sheet_test.dart`. Kopiera veckan och mallvägen anropar det inte | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-44 | Erbjudandet: "Planera veckan · söndagar 18.00" med dag och timme från när man planerade | plan vägval 11, underlag 2536 | BYGGT | `PlanningReminderSchedule.offeredFor` tar dag och timme från när man planerade (klampat 8–20); test "shows the question and the weekday and hour the user planned" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-45 | Erbjudandet: brytare "Tina till morgondagen · kl. 20" | plan vägval 11 | EJ BYGGT | Ingen träff | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-46 | Android 13+ nekad: "Notiser är avstängda i telefonen" + [Öppna inställningar] | plan vägval 11 | DELVIS | Raden i Inställningar finns (`phoneBlocked` i `lib/views/settings/reminder_settings_section.dart`). Erbjudandearket visar inget och länkar inte till inställningar när telefonen nekar: det stängs och räknas som besvarat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-47 | Text "Dags att planera nästa vecka? Skriv vad ni är sugna på." | underlag 2536, plan B.1 | BYGGT | Titel och brödtext skickas till notisen i `local_reminder_service.dart` `_schedule`; inget test kontrollerar texten (matchar `any`) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-48 | Tryck öppnar /veckomeny för nästa vecka med önskemålsbladet uppe | plan B.1, underlag 2536 | DELVIS | Payload `local:planning:<måndag>` ger `WeeklyMenuLaunch(weekStart, openWishes: true)` (`local_notification_payload_parser.dart`); inget veckoargument i själva routen (S-31); öppningen av nästa vecka är inte provad i appen | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-49 | Avbokas vid utloggning och kontobyte | plan B.1, underlag 2536 | BYGGT | `lib/app/local_reminder_bootstrap.dart` | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-50 | Webben: inga påminnelser, inställningen dold | plan B.1, underlag 2536 | DELVIS | kIsWeb-vakt `local_reminder_service.dart`. Dold inställning ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-51 | Verifiering: test för schema, tidszon Stockholm, avbokning, utloggning | plan Verifiering | DELVIS | `test/unit/services/notifications/local_reminder_service_test.dart` (Stockholm `:137-139`). Plan anger fel sökväg (`test/unit/local_reminder_service_test.dart`). Avbokning och utloggning ej genomgångna | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-52 | Provat på Malins telefon | plan Verifiering | EJ BEVISAT | Kan inte kontrolleras här | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## D. Tina-påminnelse (del 3, BUT-2544 b)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-53 | Notis kvällen före kl. 20 bara när morgondagens middag har tinbart (kött, fågel, fisk, skaldjur, bröd, färdigrätt) eller fryst matlåda | plan vägval 9, underlag 2544 | EJ BYGGT | 0 träffar för thaw/tina/freezer i notifications, menu, pantry, hem | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-54 | Grönsaker och bär som används frysta räknas inte | plan vägval 9 | EJ BYGGT | Se S-53 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-55 | Mätspärr: 100 recept mot frys-skafferi före bygge; max 1 av 10 missad | plan vägval 9 | EJ BYGGT | Ingen mätning hittad. Ej sökt i tools/ eller docs | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-56 | Text "Ta fram färsen till morgondagens köttfärssås och lägg den i kylen." | underlag 2544, plan B.3 | EJ BYGGT | "Ta fram" 0 träffar i lib | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-57 | Tina-tid ändras i Inställningar | underlag 2544 | EJ BYGGT | Se S-53 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-58 | Tina ≤1 läsning/vecka (måndagens rätt på söndag) | plan Kostnad | EJ BYGGT | Ej byggt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-59 | Brytare "Tina till morgondagen" i erbjudandet och reglage enable_thaw_reminder | plan B.3 | EJ BYGGT | Se S-37, S-45 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## E. Hur gick veckan (del 4, BUT-2538)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-60 | weekly_menu_plan.dart ≤500 rader, serialisering ut | plan B.4 | BYGGT | `lib/models/menu/weekly_menu_plan.dart` 411 rader; `lib/models/menu/weekly_menu_plan_serialization.dart` 204 rader. PR #1439 finns ej i git log (grep 1439 tomt); filsplit finns ändå | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-61 | review {by, at, auto, undone} på WeeklyMenuPlan | plan B.4, Data; Malin P1 2026-12-21 (inget by) | BYGGT | week_review.dart (WeekReview at/auto/undone, inget by), fält på WeeklyMenuPlan; test weekly_menu_plan_week_review_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-62 | Lagad-händelse med veckans datum (markAsCooked får datum) | plan B.4 | BYGGT | weekReviewCooks och settle i firebase_week_review_repository.dart (händelse-id wr+vecka+rätt); test week_review_plan_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-63 | Skafferiavdrag för flera rätter i EN batch, tillsammans med review och händelser | plan B.4 | BYGGT | FirebaseWeekReviewRepository.settle (en batch, högst 7 händelser); test week-review-rules.test.ts K4 | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-64 | Ångra via undoTakeCooked-mönstret (relativ mängd) | plan B.4 | BYGGT | FirebaseWeekReviewRepository.undo (increment tillbaka, set merge återskapar tömd rad); test week_review_test.dart, week-review-rules.test.ts K4 | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-65 | "Senast lagad" = max(befintlig, cookedAt), aldrig bakåt | plan B.4 | BYGGT | settle skriver lastCookedAt bara när det är senare än receptets laddade värde; Ångra lämnar tillbaka det förra (week_review_test.dart). Inte prövat mot en samtidig lagning på en annan enhet | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-66 | Lokalt minne "vecka W klar", inga läsningar efter svar | plan B.4, Kostnad | BYGGT | WeekReviewStore.isDone/markDone; test week_review_test.dart (läsningar) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-67 | Hushållets vecka följer hushållsplanens regel | plan B.4 | BYGGT | check läser veckan via HouseholdWeekScope (weekHouseholdIdFor); regler i firestore.rules households/{hid}/weeks | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-68 | Firestore-regel: review sätts en gång, undone en gång, typkontroll, by == auth.uid | plan Data; Malin P1 2026-12-21 (inget by) | BYGGT | firestore.rules weekReviewLocked/weekReviewFresh/weekReviewUndone; test week-review-rules.test.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-69 | Två enheter: andra batchen nekas i sin helhet | plan Data | BYGGT | revId/baseRevId och weekReviewLocked; test week-review-rules.test.ts "concurrent answers" | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-70 | Lagad-händelser: klienten tillåter bara datum inom veckan; ingen regel på cookedAt | plan Data | BYGGT | weekReviewCooks sätter middagens dag i veckan; ingen regel på cookedAt | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-71 | Veckan (med review) raderas med kontot | plan Data, GDPR | BYGGT | functions/src/account/cascade/weekly-menu-plans.ts raderar veckodokumentet, review ligger i det | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-72 | Veckan följer med i dataexporten | plan Data, GDPR | BYGGT | family_export_manager.dart och content_export_manager.dart exporterar veckan som lagrad; test family_export_household_weeks_test.dart "the week's review and cooked marks are exported as stored" | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-73 | Ny review-test i weekly-menu-plans-rules.test.ts; emulatortest för batch | plan Verifiering | BYGGT | functions/src/__tests__/week-review-rules.test.ts (26 prov, egen vecka och hushållsvecka, hela batcher) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-74 | Reglage enable_week_review | plan B.4 | BYGGT | feature_flag_service.dart enable_week_review (av); check svarar inget när av; test week_review_test.dart "flag off" | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->

## F. Tvärgående och tillstånd

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-75 | Avvikelse: kortet syns till onsdag (plan) men till veckans slut (underlag 2538) | plan vägval 3 vs underlag 2538; Malin, koordinatorns brief 2026-12-21: söndag kväll till onsdag | BYGGT | week_review_window.dart: kort söndag kväll till onsdag, tyst avdrag torsdag till lördag | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-76 | Tillstånd: tom förra vecka = inget kort; offline köas; fel = felrad | plan "Tillstånd" | BYGGT | tom vecka markeras klar (week_review_test.dart); svaret köas (awaitOrLeaveQueued) och ett sent nej visar kortet igen med raden "Det gick inte att spara förra gången"; felrad i hem_week_review.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-77 | Notiser nekade = rad i Inställningar | plan "Tillstånd" | DELVIS | Se S-46 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-78 | Webben: kort och Inte i kväll finns, inga påminnelser | plan "Tillstånd" | DELVIS | Se S-50 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-79 | Ångra i alla fyra delar | plan "Tillstånd" | EJ BYGGT | Ångra finns bara på befintliga flyttar (meal_actions, ej verifierat) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-80 | Svenska och engelska texter för nya strängar | plan "Tillstånd" | DELVIS | Påminnelsetexter finns i sv och en (`app_en.arb`). Tina- och Hem-texter saknas | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-81 | Goldens för kort och band, ljust och mörkt | plan Verifiering | BYGGT | test/widget/golden/hem_week_review_golden_test.dart, PNG:er i test/widget/golden/goldens/hem_week_review_* från goldens-workflowen (Windows) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-82 | Testfiler pick_new_dinner_day_test, thaw_rule_test, week_review_test | plan Verifiering | DELVIS | test/unit/week_review_test.dart finns; pick_new_dinner_day_test och thaw_rule_test saknas (andra delar) | <!-- claim-lint:ok ögonblicksbild 2026-12-21, raden skrivs om när koden ändras -->
| S-83 | Filer nära 500 rader: hem_section.dart 393 (plan), pantry_service.dart 433 (plan) | plan Verifiering | DELVIS | Nu 463 och 446 rader. Plan anger hem_viewmodel.dart och notification_preference_manager.dart på andra sökvägar (ej fångade) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-84 | Remote Config-reglage per del | plan B | DELVIS | Se S-36, S-37 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-85 | Intressentgranskning (full-panel) på del 4 före bygge | plan Intressenter | EJ BEVISAT | Process, ingen kod | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| S-86 | Malins beslut 6 dec om "Färskast närmast" väntar på BUT-2545 | plan Utanför; Malin 2026-12-20 23.04, kort "Rangordna efter färskvaror" cmsg_01W2hTjjYtozRHb8qudqGNLJGPbi99DuEkYZdaYyGp1Tt9 | BYGGT | Beslutet är fattat och byggt, se S-20 | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->

## G. Tappat eller utanför planen (ej i Ingår)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| S-87 | BUT-2537: säkert kort = lagad minst en gång och ingen i familjen under 3; högst två nya rätter | Linear BUT-2537, Malins beslut (intervju 6 dec 2026) | EJ BYGGT | Status Backlog i Linear 2026-12-20; ej byggt. Tidigare SKIPPAD utan Malins beslut | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-88 | BUT-2540: restmiddagar "själv för alla" | Linear BUT-2540, Malins beslut (intervju 6 dec 2026) | EJ BYGGT | Status Backlog i Linear 2026-12-20; ej byggt. Tidigare SKIPPAD utan Malins beslut | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-89 | BUT-2541: familjens önskningar NU, "Vems meny: alla i hushållet" | Linear BUT-2541, Malins beslut (intervju 6 dec 2026) | EJ BYGGT | Status Backlog i Linear 2026-12-20; ej byggt. Tidigare SKIPPAD utan Malins beslut | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-90 | BUT-2543: bild av veckan via delningsmenyn | Linear BUT-2543, Malins beslut (intervju 6 dec 2026) | BYGGT | lib/widgets/menu/week_share_image.dart, lib/views/veckomeny_view/veckomeny_share_image_sheet.dart; Linear Done | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-91 | Push från servern, bara i mobilappen (inte på webben) | plan Utanför; Malin 2026-12-20, kort i tråden "Gör decemberplanen till löfteslista per vy" | BYGGT | Servern hoppar över tokens med platform web (functions/src/shared/fcm-tokens.ts, test functions/src/__tests__/fcm-tokens.test.ts); webbygget begär inget tillstånd och sparar ingen token (fcm_token_manager.dart, fcm_service.dart, tester i test/unit/services/notifications). Kräver deploy av functions. | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| S-92 | "Dela veckan" och textexport är död kod | underlag 2543 | EJ BEVISAT | Rör inte denna yta | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Summering

Antal per status (räknat i tabellen):
- BYGGT: 18 <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
- DELVIS: 14 <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
- EJ BYGGT: 39 <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
- EJ BEVISAT: 12 <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
- SKIPPAD: 9 <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
- Totalt: 92 <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
