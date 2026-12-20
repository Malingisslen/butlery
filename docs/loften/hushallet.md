# Löftesliggare: Hushållets vecka

> Löftesliggare, inventerad 2026-12-19 (CLAUDE.md regel 12). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut. Räkna status med `grep -c "| EJ BYGGT |" docs/loften/hushallet.md`. EJ BEVISAT = inventeringen hittade inget bevis, inte att det saknas: verifiera innan du bygger om. Inventeringen gjordes med kodsökning, inte körning.


Kontrollerad mot origin/main 6f09655dd (git grep, inte arbetskopian). Källor: plan.md, del1-plan.md, del2-plan.md, del3-plan.md, del4-plan.md, matlador-plan.md, crit13-plan.md, del1-panel.md (alla i /mnt/project-files/hushallet/). Status: BYGGT, DELVIS, EJ BYGGT, EJ BEVISAT, SKIPPAD. Sökvägar under lib/, functions/src/, firestore.rules, assets/legal. <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 1. Hushållets vecka (data och regler)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-01 | Hushållet har en gemensam vecka, samma för alla, en per hushåll | plan.md Vägval 1 | BYGGT | firebase_household_week_plan_repository.dart (aktiv hushållsvecka) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-02 | Bara vuxna ändrar veckan, tonåringar ser den | plan.md Malins beslut 6 dec | BYGGT | firestore.rules (householdWeekWriteValid, isAccountAdult); calendar_cells.dart (readOnly) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-03 | Vuxen = årsregeln (födelseår, 18 år) | del1 vägval 1 | BYGGT | firestore.rules isAccountAdult | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-04 | Födelseåret kan inte skrivas om i efterhand (åldersfix 1-pre) | del1 1-pre | BYGGT | verify-signup-age.ts (write-once i transaktion); tester ej verifierade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-05 | Ändring kräver revId och baseRevId (sist sparade gäller för orörda rader) | del1 1a; del2 | DELVIS | firestore.rules (revId/baseRevId); att sist sparade vinner utan krock finns inte som separat kod | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-06 | Krock: samma rätt gäller senast sparade, andra ändringar läggs ihop | del2 vägval 4, Malin 8 dec (1) | DELVIS | lib/repositories/household_week_base_copies.dart, household_week_live.dart; sammanslagningen (household_week_merge.dart, mergeWeekRevisions, week_conflict_manager) saknas i main | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-07 | Krocknotis: "Båda era ändringar finns kvar." | del2 texter | BYGGT | app_sv.arb; household_week_notices.dart (men utlösas utan sammanslagning, se H-06) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-08 | Ångra för egen ändring, "Lägg tillbaka" om någon ändrat | del2 vägval 5 | BYGGT | app_sv.arb; undo_or_offer.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-09 | Rensa hela veckan för hushållet bekräftas först | del2 vägval 5 | BYGGT | meal_actions.dart (householdClearWeekConfirm) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-10 | Hushållsveckan gäller bara hushåll kopplat till grupp med minst två medlemmar | del1 vägval 6 | BYGGT | firebase_household_week_plan_repository.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-11 | Veckan fungerar som hushållets vecka i topprad: "Hushållets vecka · namn" | del2 vägval 7 | BYGGT | household_week_line.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-12 | Tonåringens topprad: "Hushållets vecka · bara vuxna ändrar" | del2 Malins beslut 3 | BYGGT | app_sv.arb; household_week_line.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-13 | Ändrad av per rätt, bara annans osedda ändring, "i dag/i går" | del2 vägval 1, 8 | BYGGT | change_stamp.dart; calendar_household_cells.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-14 | "Ändrad av" försvinner när veckan visats, senast dagen efter | del2 Malins beslut 2 | BYGGT | seen_changes_store.dart (maxAge 2 d, sett per enhet); local_user_data_registry.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-15 | Stämplar rensas efter 2 dagar; tas bort när någon lämnar eller raderas | del2 vägval 1 | BYGGT | 2-dagarsgräns: household_week_attribution.dart (dishStampLifetime); skrubb vid avgång: on-household-written.ts (changedBy/lastChangedBy), test on-household-written.test.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-16 | Hushållets vecka: bara den som lämnat tas bort ur rollfält, namn kvar på rätter | del1 vägval 4 | BYGGT | functions/src/family/on-household-written.ts + on-household-written.test.ts (fil och test finns; rensningslogiken inte läst i detalj) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-17 | Sista medlem lämnar: hushållet och alla undersamlingar raderas | del1 vägval 3; del4 Server | BYGGT | functions/src/family/household-subcollections.ts; on-household-written.ts (HOUSEHOLD_SUBCOLLECTIONS) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-18 | Kontoradering tar bort ens id ur hushållets veckor, lista, skafferi | plan.md Export och radering | DELVIS | functions/src/account/cascade/household-weeks.ts; household-shared-rows.ts; test account-deletion-cascade-household-rows.test.ts; önskningar saknas (H-45) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-19 | Hushållet lever vidare när skaparen raderar kontot | crit13 Malin 7 dec 13:04 | BYGGT | functions/src/account/cascade/group-handover.ts (handOverErasedOwnersHouseholdGroups); request-account-deletion.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-20 | Ny ägare är äldsta vuxna medlemmen ("varit med längst") | crit13 Malin 7 dec 19:10 | DELVIS | ageCompliant-kontroll: group-handover.ts; urvalet på addedAt hittades inte i group-handover.ts eller group-handover-candidates.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-21 | Finns ingen vuxen blir hushållet kvar utan grupp | crit13 Malin 7 dec 19:11 | BYGGT | group-handover.ts (settleChatAfterFailedHandover), :289 (unlinkHousehold) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-22 | Hushållets chatt kopplas till hushållet (en länk, en chatt per grupp) | del1 vägval 5 | BYGGT | functions/src/family/household-chat-link.ts (fil finns; detalj ej läst) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-23 | Omröstning om veckans mat i hushållschatt skriver hushållets vecka; bara vuxna startar | del1 1c | EJ BEVISAT | ingen vuxen-kontroll hittad i poll_resolution_operations.dart eller messaging-viewmodels | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-24 | Hushållets vecka kopierar gruppens kommande veckor vid start | del1 1c; del2 | BYGGT | functions/src/family/start-household-week.ts (fil och tester) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-25 | Reglaget enable_household_week styr hela hushållsveckan | plan.md ordning | BYGGT | feature_flag_service.dart (default false), :519 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-26 | Hushållsveckan är PÅ i prod från 16 dec | seed; del4 kodläge | EJ BEVISAT | Remote Config finns inte i repot | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 2. Matlådor i hushållet

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-27 | Matlådor i kyl och frys delas i hushållet, även med tonåringar | matlador-plan Malins beslut 16 dec | DELVIS | firestore.rules (household_meal_boxes); firebase_meal_box_repository.dart (household-variant); tonåringsregeln och skrivgränsen ej verifierade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-28 | Ihopläggning: egna lådor flyttas till hushållet i ett tryck med skafferiet | matlador-plan avv. ③ | DELVIS | firebase_household_repository.dart (mergeOwnMealBoxesIntoHousehold); functions/src/family/merge-own-meal-boxes.ts (fil); arb pantryMergeRowBothText (app_sv.arb) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-29 | Veckans matlåde-uttag landar i samma låd-samling som lådväljaren visar | matlador-plan avv. ⑤ | EJ BEVISAT | ej verifierad i firebase_household_week_plan_repository.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-30 | Hushållets lådor: lägga till, flytta, stegare +/- med increment, Ångra i transaktion | matlador-plan avv. ⑥ | EJ BEVISAT | ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-31 | Lämnar man stannar matlådorna hos hushållet | matlador-plan avv. ⑧ | BYGGT | lämna = lämna gruppen (reconcileGroupHousehold); lådorna ligger i households/{hid}/household_meal_boxes och följer inte med; kopian tar bara rätter (COPIED_ENTRY_KEYS i household-week-handover.ts); lämna-dialogen säger det (householdLeaveWeekCopyNote) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-32 | Policytext för matlådor i hushållet (version 1.52) | matlador-plan H; del4 4c | EJ BYGGT | assets/legal/privacy_policy_sv.md är version 1.51; matlådorna nämns bara personligt (sv:43) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 3. Hushållslista och skafferi

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-33 | En gemensam hushållslista som alla medlemmar ser och bockar av, tonåringar inkl. | del4 vägval 1; Malins beslut 4 | DELVIS | firestore.rules (household_list_items, inget isAccountAdult); household_shopping_repository.dart; bakom enable_household_list som är av (feature_flag_service.dart) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-34 | Veckans varor går automatiskt till hushållslistan | del4 vägval 1-2; plan.md | EJ BEVISAT | ej verifierad i menu_shopping_list_writer.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-35 | "Köpt av X" sist i den grå raden | plan.md; del4 acc. 11 | BYGGT | shopping_row_extras.dart (shoppingBoughtBy sist i line) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-36 | Den egna listan heter "Egna saker" | del4 vägval 2 | BYGGT | shopping_list_display_name.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-37 | Bockning av hushållslistan fyller hushållets skafferi, bara den telefon som bockade | del4 vägval 4 | DELVIS | bockning i transaktion: household_shopping_repository.dart; checkOffWasMine (vägval) finns inte i lib | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-38 | Skafferiet delas: alla medlemmar ser samma | del4; plan.md | DELVIS | firestore.rules (household_pantry); bakom enable_household_list (av) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-39 | Skafferi-avbockning fyller automatiskt för alla "på från start" | del4 vägval 7 (flyttad till del 8) | EJ BYGGT | pantryAutoAddPromptTitle app_sv.arb är bara en fråga; ingen automatisk från-start-regel | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-40 | Gå med: eget skafferi läggs ihop med hushållets | plan.md Malins beslut 6 dec | DELVIS | firebase_household_repository.dart (mergeOwnPantryIntoHousehold); functions/src/family/merge-own-pantry.ts; bakom flagga | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-41 | Dialogen säger att ihopläggningen inte går att ångra | del4 vägval 6 | BYGGT | householdJoinPantrySentence/householdJoinPantryBoxesSentence ("det går inte att ångra") i group_household_join_tile.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-42 | Ångra i skafferiet nekas om någon annan ändrat: "Någon har redan ändrat skafferiet" | del4 App | EJ BYGGT | ingen träff i app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-43 | Köpta varor på hushållslistan raderas efter 30 dagar | del4 (PR 3); seed | EJ BYGGT | ingen 30-dagarsregel; boughtWindow = 14 d är läsfönster (household_shopping_repository.dart) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-44 | Lämnar man stannar listan och skafferiet hos hushållet | del4 vägval 8; Malins kort 7 | BYGGT | som H-31: listan och skafferiet ligger under households/{hid} och stannar; lämna-dialogen säger det (householdLeaveWeekCopyNote) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-45 | Offline-reservväg för bockningen (köad skrivning) | del4 vägval 4; seed | DELVIS | kod: household_shopping_repository.dart; ingen offline-test i household_shopping_repository_test.dart (tappat test) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-46 | Läsmätning för hushållslistan (1 läsning per rad vid öppning) | del4 Läsningar | EJ BYGGT | ingen läsräknartest för hushållslistan hittad i test/ | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-47 | Export: hushållets lista och skafferi med andras namn kvar | del4 Export | DELVIS | family_export_manager.dart (veckor); lista och skafferi i export ej verifierade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-48 | Före detta hushåll exporteras inte | del4 vägval 9 (kort till Malin) | EJ BEVISAT | family_export_manager.dart visar bara memberUserIds; ingen uttrycklig regel hittad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 4. Recept i veckan och delade recept

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-49 | Var och en väljer att dela sina recept med hushållet (reglage, av från start) | plan.md Malins beslut 6 dec | BYGGT | reglage: household_recipe_share_section.dart, visas i min_familj_view.dart; server: set-household-recipe-share.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-50 | Delade recept ingår i allas förslag | del3 Malins beslut; del3 D | DELVIS | household-recipe-index-store.ts (fil); lib/viewmodels/menu/menu_generator/shared_household_pool.dart (fil); koppling i menu_generator ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-51 | Recept i veckan kan öppnas av alla medlemmar, även tonåringar | del3 Malins beslut 6 dec och 9 dec | BYGGT | functions/src/family/household-recipe-access.ts (readersFor); lib/viewmodels/menu/household_recipe_opener.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-52 | Bara ägaren ändrar sitt delade recept | del3 Malins beslut 6 dec | EJ BEVISAT | inte verifierat i firestore.rules för recipes | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-53 | Tonåring delar inte sin samling | Malins beslut 6 dec | EJ BEVISAT | set-household-recipe-share.ts: adultkontroll ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-54 | Tonåring ber inte om förslag | Malins beslut 6 dec | EJ BEVISAT | ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-55 | Recept i veckan stängs när rätten lämnar veckan (until) | del3 B | BYGGT | functions/src/family/on-household-week-written.ts; household-recipe-access.integration.test.ts (fil och test) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-56 | Allergibyte med namn i hushållets vecka ("Havremjölk åt Elsa") för barnens matprofiler och den som delar under v3 | Malin 6 dec (kort, JA med namn); skiss godkänd 19 dec (Elsa = barnprofil) | DELVIS | reglerna: firestore.rules householdWeekVariantsOk/_householdVariantRowOk tar emot variants utan personId (household-weeks-rules.test.ts, 45/45 i emulatorn); appen (skrivare, namn på raden) ej byggd: firebase_household_week_plan_repository.dart tar fortfarande bort variants | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-57 | Allergibyte utan namn ("åt en i hushållet") när delningen saknar namnsamtycke (v1/v2) | Malin 6 dec; skiss 19 dec | DELVIS | som H-56: reglerna klara, appen ej byggd | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 5. Önskningar, vem lagar, hur gick veckan, resa, gå med och lämna

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-58 | Familjens önskningar (rätter som föreslås och röstas) | del2 (plan 2541) | EJ BYGGT | ingen households/{hid}/wishes-samling i lib eller functions/src | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-59 | Barn utan konto önskas av en vuxen ("Elsa önskar") | plan 2541 | EJ BYGGT | samma som H-58 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-60 | Tonåring önskar och röstar | plan.md Malins beslut 6 dec | EJ BYGGT | samma som H-58 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-61 | Vem lagar (cookId) syns på rätten och i Ikväll | plan 2547 | EJ BYGGT | cookId: 0 träffar i lib och functions/src | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-62 | Hur gick veckan: en medlem svarar för alla, Ångra, auto-svar efter kortets sista dag | del2 / plan 2538 | EJ BYGGT | review-fält: 0 träffar i lib/models/menu; "drogs av" ingen träff i arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-63 | Skafferiavdrag när veckan besvaras eller auto-besvaras | plan del 8 | EJ BYGGT | samma som H-62 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-64 | Resevecka (från och till) i egen vecka; hemma räknas som borta | plan.md vägval; del2 | EJ BYGGT | awayBySlot finns (weekly_menu_plan.dart), men inget resintervall | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-65 | Gå med i hushållet | del5 | BYGGT | callable joinGroupHousehold; group_household_join_tile.dart (householdJoinOwnWeeksSentence före skafferimeningen när hushållsveckan är på); test group_household_join_tile_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-66 | Lämna hushållet | del5 | DELVIS | lämnas genom att lämna gruppen (group_detail_view.dart, householdLeaveWeekCopyNote; reconcileGroupHousehold). Egen "Lämna hushållet"-rad i Mitt hushåll finns inte | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 6. Lagring, export, policy, flaggor

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-67 | Hushållets veckor sparas i två år, sedan raderas de | plan.md vägval; del1 | BYGGT | functions/src/family/purge-old-household-weeks.ts (WEEK_RETENTION_DAYS=730); anropas från purge-dormant-family-data.ts; TTL-fält saknas (H-68) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-68 | TTL på veckodokument (expireAt) | del1 (crit13 DBA) | EJ BYGGT | ingen expireAt-kod i household-weeks-skrivare | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-69 | Export av hushållets veckor, sidindelad, avböjer aldrig | plan.md Export; del1 panel | BYGGT | family_export_manager.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-70 | Policytext: hushållets gemensamma veckomeny, två år | del2 (policy sv ); plan tabell | BYGGT | assets/legal/privacy_policy_sv.md | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-71 | Policy 1.52 och DPIA-tillägg för lista, skafferi och matlådor | del4 4c; matlador H | EJ BYGGT | assets/legal/privacy_policy_sv.md och _en.md är version 1.51; ingen lista/skafferi-text i docs/legal/dpia-household-*.md | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-72 | Ny policymening: ändrad-av är ingen bevisning | del2 avvikelser | EJ BEVISAT | ej verifierad i privacy_policy_sv.md | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-73 | Flagga enable_household_list, av tills policy/PR 3 | del4 ordning | BYGGT | feature_flag_service.dart (default false) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 7. Tester och kostnad

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-74 | Läsräknare för hushållsveckan (högst 4 läsningar) | del2 Kostnad mätt 14 dec | BYGGT | test/views/flows/household_week_tap_count_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-75 | Tabelltest för krocksammanslagning (household_week_merge_test) | del2 D2b | EJ BYGGT | ingen testfil hittad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-76 | Regeltester för hushållsveckan (tonåring, icke-medlem, före detta medlem) | del1 1a | DELVIS | functions/src/__tests__/household-week-dart-payload-rules.test.ts (fil finns, innehåll ej läst i detalj) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 8. Övrigt

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| H-77 | "Mitt hem": man väljer vilket hushåll som gäller när man är med i flera | plan.md vägval 1 ("Flera hushåll"); seed; del5c-plan | BYGGT | servern: setHomeHousehold (set-home-household.ts) sparar users/{uid}/settings/preferences.homeHouseholdId; pickActiveHousehold och Household.pickActive väljer hemmet först (set-home-household.test.ts, household_active_test.dart). Appen: fetchProfile läser fältet, hushållsrepona väljer hemmet via homeHouseholdFor (household_home_pick_test.dart, home_household_wiring_test.dart); raden "Mitt hem" (bara med två eller fler hushåll) och arket med Ångra i Mitt hushåll (home_household_section.dart, min_familj_home_row_test.dart) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-78 | Export visar andra medlemmar som i appen (namn på rätter kvar) | plan.md Export och radering; del1 1a | EJ BEVISAT | family_export_manager.dart (veckor), namnfälten ej verifierade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-79 | Lämnar man, eller slutar hushållets vecka gälla, får man veckans och kommande veckors rätter som egen vecka; hushållets rätter går före en äldre egen plan för samma vecka | del5 plan 5a; Malins kort 19 dec ("Hushållets rätter gäller") | BYGGT | household-week-handover.ts (handOverHouseholdWeek, mayWriteOver), anropas från on-household-written.ts; test household-week-handover.test.ts | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-80 | Egna veckor från innan man gick med ligger kvar och syns under Mallar och sparade menyer | plan.md ("ligger kvar, visas under Sparade veckor"); del5 plan 5a-ii | BYGGT | "Dina egna veckor" (own_weeks_section.dart, own_weeks_viewmodel.dart): bara vuxen med hushållsvecka, upp till 12 veckor framåt läses dokument för dokument (fetchOwnUpcomingWeeks; regeltest weekly-menu-plans-rules.test.ts), tryck lägger rätterna via mallförhandsvisningen; tester own_weeks_viewmodel_test.dart, menu_load_dialog_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-81 | Byter man bort ett hem med gemensam vecka till ett utan, får man veckans och kommande veckors rätter som egen vecka; ingen kopia när det nya hemmet har egen gemensam vecka; en egen vecka skriven efter att man gick med behålls | del5c-plan vägval 4 (följer Malins kort 19 dec "Hushållets rätter gäller") | BYGGT | set-home-household.ts (copyHouseholdWeeksInTx i samma transaktion som valet); set-home-household.test.ts. Appen anropar callablen (firebase_user_repository_home_test.dart) och arket säger att man får en kopia vid byte från delad vecka till ingen (Household.weekCanApplyFor, min_familj_home_row_test.dart) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| H-82 | Bara barnens matprofiler och delade allergier ger ett byte i hushållets vecka; golvet, veckans önskemål och reservunionen aldrig | plan allergibyte vägval 1; Malin kort 20 dec "Nej, bara delade allergier" | EJ BYGGT | appen ej byggd | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| H-83 | Policy 1.54: byten i hushållets vecka, vem som syns med namn, inget namn sparas | plan allergibyte; Malin kort 20 dec "Ja, som den står" | DELVIS | assets/legal/privacy_policy_sv.md och _en.md är 1.54; webbsidan ej publicerad | <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
