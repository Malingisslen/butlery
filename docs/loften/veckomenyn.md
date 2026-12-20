# Löftesliggare: Veckomenyn + inköpslistan

> Löftesliggare, inventerad 2026-12-19 (CLAUDE.md regel 12). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut. Räkna status med `grep -c "| EJ BYGGT |" docs/loften/veckomenyn.md`. EJ BEVISAT = inventeringen hittade inget bevis, inte att det saknas: verifiera innan du bygger om. Inventeringen gjordes med kodsökning, inte körning.


Mätt mot origin/main 91e73087c (fetch 2026-12-19). Klonen är grund (52 commits), så PR-bevis via git log finns inte; bevis är kodrader, arb-nycklar och tester på origin/main. <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

Källor (förkortningar): M = meny-inkop-genomgang/plan.md, S3 = steg3-plan.md, S3D = steg3d-plan.md, S5 = steg5-plan.md, MAT = matlada-alla-mal-plan.md, VM = veckomenyn-yta/plan.md, VMD = svar-designprojektet.md, IR = inkopsraden/plan.md, B25 = but-2522 (veckomall-plan.md, tomlage-plan.md, bygg-del1/2-plan.md), B98 = but-2498/plan.md, U = underlag.md i resp. but-mapp (2530, 2533, 2543, 2545, 2485). <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 1. Grundflöde och flikar

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-01 | Appen föreslår varje vecka en veckomeny från veckans önskemål | M grundprincip, VM  | BYGGT | app_sv.arb "Föreslå veckomeny"; veckomeny_placement_flow.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-02 | Tom vecka till inköpslista på 4 tryck, på varje väg | M E, S3 Mål | DELVIS | test/views/flows/veckomeny_to_list_tap_count_test.dart pinnar 5 tryck (A, D) och 3 (C). Mål 4 är inte spärr. Tryck på promptfältet räknas  | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-03 | Veckan sparas alltid när den går till listan | M , S3 | BYGGT | tap-test:246-263 expectSavedOnce (1 sparning) på A, C, D | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-04 | Läsningar oförändrade: 4 veckoläsningar, 1 skafferiläsning | S3 Läsningar, M E | BYGGT | tap-test:257-261 (fetches 4, pantry 1) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-05 | Kalender är förvald flik, en gång (ny nyckel) | S3 avgörande 1, M B2 | BYGGT | persistence_service.dart 'veckomeny_view_mode_v2'; veckomeny_view.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-06 | Lista och Kalender båda kvar | VMD , M A2 | BYGGT | veckomeny_selection_widgets.dart enum {kalender, lista} | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-07 | Kontrollrutan "Till inköpslistan" kvar som eget steg | M A1, U 2533 | BYGGT | veckomeny_shopping_flow.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-08 | Kvitto med Ångra efter listan | U 2533 | BYGGT | app_sv.arb (kvitto med Ångra) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-09 | Efter ett nytt förslag: ingen fråga om veckan redan har rätter, bara ett nej som ändrar inget | S3 Ändring 2 | DELVIS | Ingen fråga när veckan har rätter: veckomeny_placement_flow.dart:95-97 gör förslaget till fyll-i-resten och :279 frågar bara när åtgärden inte är fyll i resten. Saknas: ett "nej" som ändrar inget finns inte, och inget test | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-10 | Ett förslag läggs alltid i veckan, i båda flikarna | S3 Ändring 2 | DELVIS | Förslaget placeras i veckan från båda flikarna (veckomeny_placement_flow.dart:95,208-214; offline väntar det i Lista); tester flow_01_transitions_test.dart:203,297,353. Ingen test fäster "båda flikarna" som en sats | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 2. Kundvagn och bottenfält (2533)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-11 | Liten rund grön kundvagn nere till höger, samma plats, även tom vecka | U 2533 Malins svar, VM Del 1, VMD §1 | BYGGT | veckomeny_cart.dart; lib/widgets/common/buttons/butlery_cart_fab.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-12 | Plus när veckan har rätter som inte är på listan, bock när veckan finns på listan | U 2533, VMD §1 | BYGGT | veckomeny_cart.dart (CartMark.plus / CartMark.check); app_sv.arb "veckan finns redan på listan" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-13 | Vagnen tom/inaktiv under planering och dold när tangentbordet är uppe | VMD §1, VM Del 1 | DELVIS | veckomeny_cart.dart: onPressed null när isShoppingFlowRunning. Dold vid tangentbord ej kontrollerat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-14 | Bottenfältet: huvudknapp och vagn på en rad, 10 px mellanrum | VMD §2 | BYGGT | Mellanrummet är 8 (space8, veckomeny_footer_row.dart:85); 10 finns inte i designsystemets skala (tokens.json space.scale), koordinatorn 2026-12-19 valde tokens; testet fäster ordningen knapp-vagn | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-15 | Huvudknappen: "Föreslå veckomeny" tom vecka, "Fyll i resten av veckan" delvis fylld, ingen full vecka | VM Del 1, U 2530 | BYGGT | veckomeny_footer_row.dart; app_sv.arb. "Full vecka ingen huvudknapp" ej kontrollerat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-16 | Vagnen visas bara på veckomenyn | U 2533 (Malins svar) | SKIPPAD | Malin 2026-12-20 (kort): behåll vagnen på receptsidan (recipe_action_bar.dart:64-72), den får finnas på båda ställena | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 3. Feedbackknapp och snackbar (VMD §3)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-17 | Feedbackknappen ligger 154 px upp, ovanför vagnen | VMD §3, VM Del 1 | EJ BYGGT | app_dimensions.dart feedbackFabBottomOffset = 208.0 oförändrat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-18 | Feedbackknappen glider upp när snackbar visas | VMD §3 | DELVIS | feedback_fab.dart räknar öppna snackbars (_openSnackBars); koppling till höjden ej kontrollerad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-19 | Snackbar 8 px ovanför knappraden; lång snackbar på 320 px testad | VMD §3, VM Del 1 | BYGGT | VeckomenySnackBarInset (lib/widgets/menu/veckomeny_snackbar_inset.dart) sätter 8 px (AppDimensions.space8) under snackbaren; test/views/flows/veckomeny_snackbar_clearance_test.dart mäter 8 px över footern och ingen överlappning med lång snackbar på 320 px (2026-12-20) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->

## 4. Fyll i resten och Börja planera om (2530)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-20 | "Fyll i resten av veckan" fyller bara tomma rutor från i dag | VM Del 2, U 2530 | BYGGT | lib/viewmodels/menu/week_fill_rest.dart; veckomeny_footer_row.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-21 | Antal nya rätter = tomma dagar; text "Bara N dagar kvar" | U 2530 tolkning, VM Del 2 | DELVIS | week_fill_rest.dart finns; app_sv.arb har menuFillRest*-kvitton. Exakta texten "Bara N dagar kvar" hittades inte | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-22 | Fyll i resten: inga dubbletter, rätter som står kommer inte igen, fasta dagar respekteras | VM Del 2, U 2530 | DELVIS | Rätter som redan står tas ut ur förslaget och bara öppna dagar fylls (week_fill_rest.dart:74-81, menu_week_scope.dart:41-45; test week_fill_rest_test.dart:163-185). Ej kontrollerat: dubbletter inom förslaget och att fasta dagar respekteras | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-23 | Fyll i resten: snackbar "Hittade N rätter som passar" | VM Del 2 | DELVIS | app_sv.arb menuFillRestShort (texten ej verifierad) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-24 | Ångra efter Fyll i resten tar bort bara det som lades till | VM Del 2, U 2530 | BYGGT | app_sv.arb "carries Ångra"; veckomeny_rewind_flow.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-25 | "Börja planera om" som textknapp under veckan, ingen fråga, Ångra | U 2530 Malins svar, VM Del 2 | BYGGT | veckomeny_body.dart menuReplanButton; week_fill_rest.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-26 | Börja planera om: dagar som varit står kvar | VM Del 2 | BYGGT | week_fill_rest.dart "replaces the dishes from the anchor day on" (kod, ej testad här) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-27 | Ångra efter Börja planera om återställer även inköpslistan | VM , Del 2 | DELVIS | Ångra sparar den återställda veckan (rewindWeek, weekly_menu_plan_viewmodel.dart:747-759) och listan följer veckan självmant ~2 s senare (week_list_follower.dart, menu_shopping_list_generator.dart:220-245) så orörda planrader hämtas tillbaka; ändrade/bockade rader behålls. Ingen exakt återställning av listan och inget test som kopplar rewind till listan | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-28 | Ny meny mitt i veckan tömmer inte passerade dagar (fel BUT-2532) | U 2530 fynd, VM  | BYGGT | withoutEntriesFromToday (weekly_menu_plan.dart:309-322) behåller passerade dagar i innevarande vecka; används i week_fill_rest.dart:61 och weekly_menu_plan_viewmodel.dart:993,1176; test weekly_menu_plan_test.dart:280-299 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-29 | Färdiga önskemål även i delvis fylld vecka (svepbar rad) | U 2530 Malins svar, VMD §4 | BYGGT | Färdiga önskemål visas i tom och delvis fylld vecka (veckomeny_body.dart:111-116 _showsWishes) som svepbar rad (veckomeny_quick_picks.dart:141-143); testfil veckomeny_quick_picks_test.dart finns, att den fäster delvis-läget ej bekräftat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 5. Tomläge, ⋮ och startskärm (M C, S5 5a)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-30 | Kortet "Ingen planering än" tas bort (upprepar fältet) | M C  | EJ BYGGT | app_sv.arb "Ingen planering än" finns; test/views/flows/veckomeny_to_list_tap_count_test.dart D och D2 kräver findsOneWidget | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-31 | "Börja från en sparad vecka" direkt under Färdiga önskemål | M C , S5 5a | BYGGT | veckomeny_body.dart menuSavedWeeksRow (ordningen ej kontrollerad) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-32 | "Matlåda till lunch"-knapparna borta från startskärmen (flyttade till Fasta dagar) | S3D, M C  | BYGGT | VeckomenyLunchboxDays används bara i usual_week_section.dart, inte i veckomeny_body.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-33 | ⋮ innehåller Fasta dagar, Dela veckan, Dela som bild, Rensa veckan, Spara veckan | M C , VMD §8 | BYGGT | veckomeny_root_actions.dart (recurringRulesTitle, weekTemplateSaveWeekButton, menuSave, menuShareAsImage, menuClear) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-34 | Kalenderns ikonrad (välj flera, kopiera, rensa) under ⋮, inte två ställen | M C  | DELVIS | weeklyMenuSelectAction (app_sv.arb) finns i ⋮; kvarvarande ikonrad ej kontrollerad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-35 | "Ändra placering" och "Jag placerar själv" som vägval utgår | M C , S5 5a | EJ BYGGT | menu_placement_footer.dart menuPlaceManualButton och :87 menuPlaceAutoButton finns kvar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-36 | Placera automatiskt/själv visas bara när ett förslag inte ligger i veckan | S3 Ändring 4 | BYGGT | menu_placement_footer.dart; veckomeny_footer_row.dart unplaced-gren | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-37 | "Vilka äter?" ersätter "Vem är hemma?" (en ruta per måltid) | M C  | DELVIS | app_sv.arb menuEatersTitle; eaters_sheet.dart och eater_chip_row.dart i widgets/menu/calendar. "Vem är hemma?" borta ej kontrollerat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-38 | "Använd för hela dagen" i rutan Vilka äter? | M C  | BYGGT | app_sv.arb menuEatersWholeDay | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 6. Kalender och Lista (S5)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-39 | Lista "En måltid i taget": Middag/Lunch/Övrigt, sju rader, "Lägg till middag" | M C , S5 5c | BYGGT | lib/widgets/menu/week_list/week_meal_list.dart; test/widget/menu/week_meal_list_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-40 | Dra i handtaget flyttar måltid i Lista, behåller måltidstyp | S5 5c | DELVIS | Drag i Kalender finns (calendar_cells.dart dragPayload). Drag i Lista ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-41 | Flytta-ruta med sju dagknappar och Lunch/Middag/Övrigt | M C , S5 5d | DELVIS | app_sv.arb boxMoveBlocked finns. Etikett "Flytta" saknas i app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-42 | Ångra efter varje flytt | M C  | DELVIS | app_sv.arb boxMovedUndo (lådor). Måltidsflytt ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-43 | Rättens ruta: rader Visa receptet, Byt rätt, Flytta, Ta bort | M C  | DELVIS | dish_sheet.dart:100-119 har Visa receptet, Flytta, Ta bort (och Vilka äter?); "Byt rätt" är en rubrik (:128), inte en rad; testet fäster inte radurvalet | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-44 | Kalenderrutan visar antal ("4 äter", "4 + 2 lådor", "2 st, kylen") | M C , S5 5b | DELVIS | calendar_markers.dart finns. Antalstexten ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-45 | Kalenderrutan har bytesmärke swap-horizontal nere till höger | VMD §6 | BYGGT | calendar_markers.dart (ButleryIcons.swapHorizontal). Storlek 12 px ej kontrollerad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-46 | Matlådekant till vänster (grå kyl/frys, färgad rester) | M C  | DELVIS | Matlådekant till vänster finns (calendar_slot_cells.dart:269, grå regel calendar_cells.dart:235); färgen för rester och ett test ej bekräftade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-47 | Lista: dag med datum ("Ons 9"), "I DAG", hårlinje | VMD Lista A | BYGGT | Dag med datum och I DAG (week_meal_list.dart, test week_meal_list_test.dart) och hårlinje på alla sju rader (hairline: true i week_meal_list.dart, test "each of the seven day rows is ruled off with a hairline", mutationsprovat rött utan flaggan) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-48 | Passerade dagar utan opacitet, text.secondary | VMD §7 | DELVIS | Bara Lista gråar passerade dagar (week_meal_list.dart:128,148) med onSurfaceVariant; kalendern gör det inte; inget test | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-49 | Raden under rätten: säkerhet · byte · Ny · N äter · matlåda, med "· +N" | VM Del 4, VMD §5 | DELVIS | app_sv.arb a11yWeeklyMenuSwapBack; :20502 a11yWeeklyMenuChoiceSwitchBack. Radens text och "+N" ej verifierade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-50 | Ett tryck byter tillbaka ett val, med Ångra | VM Del 4 | BYGGT | app_sv.arb "BUT-2483: snackbar after the person took a chosen alternative back, with Ångra" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-51 | Säkerhetsrad utan namn ("som någon hemma undviker"), står först | VM Del 4, VMD §5 | DELVIS | Texten utan namn finns (app_sv.arb menuAllergenUnsafeAtMeal "Innehåller något som någon hemma inte tål"); att raden står först ej kontrollerat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-52 | Säkerhetsraden visas direkt när ett val byts tillbaka och rätten innehåller det någon undviker | VM Del 4 | BYGGT | useOriginalLine räknar om allergimärkningen synkront; test/unit/viewmodels/menu/weekly_menu_plan_entry_choices_test.dart "marks the dish unsafe at once when the original line carries what the household avoids (V-52)". Raden är utan namn (menuAllergenUnsafeAtMeal) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| V-53 | "Vad vill du ändra?" byter EN rätt (eller sätter antal) med Ångra | M C , U 2530, S5 5e | BYGGT | Fältet är ett sökfält överst i Kalender: lib/widgets/menu/week_edit/week_edit_composer.dart (ButlerySearchBox), lib/viewmodels/menu/week_edit_viewmodel.dart (apply/undo: replaceEntryRecipe, removeEntry, setEaterCount i lib/viewmodels/menu/weekly_menu_plan_week_edit.dart). Tester körda 19 dec: test/widget/menu/week_edit/week_edit_apply_test.dart (Byt, Ändra antal, Ta bort, Ångra), week_edit_composer_test.dart, test/unit/services/menu/parser/week_edit_reader_facit_test.dart, test/unit/viewmodels/menu/week_edit_viewmodel_test.dart, weekly_menu_plan_eater_count_test.dart (157 gröna) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-54 | Kalender: matlåda från middag visas som "N + M lådor" i rutan (riktiga tal, aldrig "dubbelt") | M C  | BYGGT | Malin valde den korta texten 2026-12-20 (kort "Ja, kort text") i stället för "ger 6 matlådor fre"; calendar_cells.dart _eatersMeta visar "N + M lådor", inget "dubbelt" i app_sv.arb <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->

## 7. Matlådor (3c och matlada-alla-mal)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-55 | Matlåda kan flyttas till middag och övrigt (BoxSlot, 21 nycklar) | MAT §1-3, villkor 3 | BYGGT | lunchbox_plan.dart typedef BoxSlot; :198 parseAll; firestore.rules (dag_middag, dag_ovrigt) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-56 | Flytt av låda: withBoxMoved och moveBox | MAT §2 | BYGGT | lunchbox_plan.dart withBoxMoved; weekly_menu_plan_service.dart moveBox | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-57 | Låda av veckans middag får bara ligga senare än middagen; annars blockeras flytt | MAT §2, M C  | DELVIS | app_sv.arb "Lådan kan bara ligga efter {day}". Logiken ej läst | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-58 | Låda vid middag får ny källa när middagen flyttas eller tas bort (närmaste märkta middag 3 dagar före, annars dagen före) | M C , S3c | BYGGT | lunchbox_follow.dart:39-69 (maxDaysBefore = 3, sourceFor, apply); test lunchbox_follow_test.dart:162-168,193,269 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-59 | Förslaget lägger matlådor ur lager och extra portioner av middag | S3c B2 | DELVIS | StockLunchPlanner och LeftoverLunchPlanner finns och testas (stock_lunch_planner_test.dart, leftover_lunch_planner_test.dart, stock_lunch_fill_test.dart); anropas från stock_lunch_fill.dart och leftover_lunch_fill.dart. Ingen test visar att hela förslaget anropar båda | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-60 | Märkta rätter "Passar som matlåda" prioriteras för dubbel tillagning | M C  | DELVIS | app_sv.arb lunchboxSuitsSubtitle. Prioritetslogiken ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-61 | Kyl/frys-uttag per datum, summerat över måltider | MAT §4, villkor 5 | BYGGT | takes är en nyckel per datum och summeras (meal_box.dart:26-28,66; firebase_meal_box_repository.dart:390); tester meal_box_test.dart och firebase_meal_box_repository_test.dart finns, summeringsraden ej öppnad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-62 | Kalendern ritar låda vid middag och övrigt | MAT §8 | BYGGT | calendar_cells.dart _boxCell ritar låda vid middag och övrigt; test/widget/menu/calendar_box_slots_test.dart (middag, övrigt, övrigt utan rätter) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| V-63 | Allergikoll per dag och måltid för lådor | MAT §3, villkor 6 | DELVIS | Kalendern märker osäkra lådor per dag och måltid (weekly_allergen_marks.dart:77, calendar_cells.dart:380); vid placering kontrolleras bara lunch (stock_lunch_fill.dart:126-148) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-64 | Skärmläsare: "Ändra matlådan till {måltid} på {dag}" | MAT §17 | BYGGT | app_sv.arb a11yBoxOpenAt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-65 | Gamla veckor med "mon" läses som lunch (bakåtkompatibelt) | MAT §1, villkor 3 | BYGGT | lunchbox_plan.dart; functions/src/__tests__/household-weeks-rules.test.ts (wed_middag) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-66 | Avvikelserad om matlåda-nycklar i båda avvikelsefilerna | MAT §16, S3D | BYGGT | .claude/rules/accepted-deviations.md; docs/architecture/ACCEPTED_DEVIATIONS.md | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 8. Vanlig vecka under Fasta dagar (3d)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-67 | Middagsdagar och matlådedagar som dagknappar överst i Fasta dagar | S3D, M C  | BYGGT | usual_week_section.dart (dinner-day, lunchbox); usual_week_days.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-68 | Middagsdagar sparas på telefonen (menu_dinner_days_v1_<uid>), inga nya läsningar | S3D beslut 1 | BYGGT | lunchbox_days_store.dart dinnerKeyPrefix 'menu_dinner_days_v1_' | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-69 | Kontobyte töms (dagar från förra kontot visas aldrig) | S3D villkor | BYGGT | usual_week_days.dart _sameUser() | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-70 | Önskemål som "ingen middag på fredag", "matlåda bara måndag" tolkas med fasta regler | S3D beslut 4 | BYGGT | lib/services/menu/parser/usual_week_extractor.dart (fil finns); menu_constraint_parser.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-71 | Antalet middagar kapas till kvarvarande middagsdagar | S3D beslut 5 | BYGGT | Förslaget kapas till kvarvarande middagsdagar (week_fill_rest.dart:37,63-76); test week_fill_rest_test.dart finns, raden ej öppnad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-72 | Fast dag på dag utan middag lagas inte den veckan; regeln finns kvar | S3D beslut 5 | BYGGT | Malin 20 dec: behåll den fasta dagen och hoppa över (recurring_rule_pins.dart:68-70); test recurring_day_rules_test.dart "a fixed day on a day without middag this week is skipped" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-73 | Gruppens Fasta dagar får inga dagknappar | S3D beslut 7 | BYGGT | recurring_day_rules_view.dart döljer UsualWeekSection för gruppscope; test/widget/views/recurring_day_rules/recurring_day_rules_views_test.dart V-73 (admin och medlem) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| V-74 | Sammanfattning på raden Fasta dagar på startskärmen | S3D, S5 | EJ BYGGT | Startskärmen (lib/views/hem, hem_viewmodel.dart) nämner inte fasta dagar; "Fasta dagar" finns bara i recurring_day_rules_view.dart och group_fixed_day_widgets.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 9. Önskemål, färdiga önskemål, sparade veckor (B25, B98)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-75 | Färdiga önskemål: Snabb vecka, Använd det jag har hemma, egna | M C, B25 tomlage | BYGGT | veckomeny_quick_picks.dart dinnersLeftThisWeek, :139 menuQuickPicksTitle; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-76 | Ett tryck på ett färdigt önskemål fyller fältet, genererar inte | B25 tomlage punkt 2 | BYGGT | tap-test:275-276 (chip, sedan Föreslå) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-77 | "Som förra veckan" (lastMenuWish i molnet, skrivs bara vid ändring) | B25 tomlage, Malins beslut 24 nov | DELVIS | firestore.rules; app_sv.arb menuWishLastTitle. Ingen lib-läsare för lastMenuWish hittad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-78 | Sparade önskemål, max 12, "Mina önskemål" med Döp om och Ta bort | B25 tomlage PR2 | BYGGT | lib/models/menu/menu_wish.dart; lib/viewmodels/menu_wishes_viewmodel.dart; lib/widgets/menu/menu_wishes_sheet.dart; firestore.rules | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-79 | Snackbar "Spara önskemålet till nästa vecka?" | B25 tomlage punkt 6 | EJ BYGGT | ingen träff i app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-80 | Integritetspolicyrad för sparade önskemål (godkänns av Malin före merge) | B25 tomlage punkt 1 | BYGGT | policyraden "Sparade önskemål i veckomenyn" står i privacy_policy_sv.md och _en.md (v1.55) samt i lagringstabellen; Malin godkände texten oförändrad 2026-12-20 (kort "Ja, behåll") <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| V-81 | Mall: spara vecka som mall, döp om, lägg på vecka | B25 veckomall del 1 | DELVIS | week_template_viewmodel.dart; week_template_apply.dart; menu_storage.dart saveWeekTemplate, :104 renameMenu. Dialogen Fyll tomma / Ersätt allt ej verifierad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-82 | Mallar delas inte i första versionen | B25 | BYGGT | Ingen kod delar mallar: delningskod finns bara för rätter/veckor (menu_share_writes.dart), inte för mallar (week_template_*.dart). Frånvaron är inte pinnad av test | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-83 | Snabbval: "En panna" | B98 | EJ BYGGT | ingen träff för "En panna" i app_sv.arb. Planen väntar på Malins beslut | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-84 | Snabbval: "X av Y matchade" och skafferiprioritering | B98 | BYGGT | Skafferiprioritering (menu_generator.dart:356-360, veckomeny_quick_picks.dart:105-131; test menu_scoring_pantry_focus_test.dart). Raden "Hittade X av Y middagar" (Malin 20 dec "ja", bara när färre hittas) är kvittot efter förslaget: showAutoPlacedToast med partialOutcome, menuAutoPlacedPartialToast; test veckomeny_auto_placed_toast_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 10. Ord (A4)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-85 | "Föreslå veckomeny" (ersätter Generera meny) | M A4 | BYGGT | app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-86 | "Generera meny" borta | M A4 | DELVIS | app_sv.arb stateGenerateMenu "Generera meny" finns kvar. Användning ej kontrollerad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-87 | "Rensa veckan" (ersätter Rensa meny) | M A4 | BYGGT | app_sv.arb menuClear; ingen träff för "Rensa meny" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-88 | "Dela veckan" (ersätter Spara meny) | M A4 | BYGGT | app_sv.arb menuSave; veckomeny_root_actions.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-89 | "Sparade veckor" (ersätter Sparade menyer/mall) | M A4 | BYGGT | app_sv.arb weekTemplateSectionSavedMenus "Sparade veckor", läses i menu_load_dialog.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-90 | "Ta bort köpta varor" (ersätter Rensa köpta) | M A4 | BYGGT | app_sv.arb shoppingClearBought, :4337 collaborativeClearCompleted | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-91 | "Bocka ur alla" (ersätter Avmarkera alla) | M A4 | BYGGT | app_sv.arb; shopping_app_bar.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-92 | "vara" i skafferiet (ersätter ingrediens) | M A4 | BYGGT | källan (meny-inkop-genomgang/plan.md A4) är ett ordbyte "ingrediens" -> "vara", inte en ersättning: app_sv.arb pantryAddIngredient = "Lägg till vara". Raden var felläst; fältetiketten pantryIngredientLabel "Ingrediens" kvar (läst 2026-12-20) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| V-93 | "Samarbetslista" ersatt av "delad lista" | M A4 | BYGGT | ingen träff för "samarbetslista" i lib eller app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-94 | "Vilka äter?" och "Dela som bild" använder de nya orden | M A4, VMD | BYGGT | app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-95 | Nya ord registrerade i design/ordlista.json | M E | DELVIS | design/ordlista.json finns och test/architecture/ordlista_test.dart upprätthåller den; vilka ord som är nya enligt planen ej avstämt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 11. Inköpslistan och rader (2485, 2483, 2531, 2545, 2491)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-96 | Varje vara minns vilka rätter den kommer från, med dag och mängd | U 2485, IR §2 | DELVIS | lib/models/unified/shopping_item_origin.dart ShoppingItemOrigin; lib/services/shopping/shopping_origin_parts.dart; menu_shopping_aggregator.dart; firestore.rules. Visning saknas (se V-97) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-97 | Grå rad under varan: "600 g · Kycklinggryta, Tacos + 2 till" | U 2485, IR §1 | BYGGT | shopping_row_extras.dart shoppingDishLine ({names} + {count} till, app_sv.arb shoppingRowDishesMore); test/widget/shopping/shopping_row_origins_test.dart "3 dl · Kycklinggryta, Tacos + 1 till". Grå färg ej mätt | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-98 | Tryck på grå raden öppnar arket "Till de här rätterna" | U 2485, IR §2 | BYGGT | lib/widgets/shopping/shopping_origins_sheet.dart, titel "Till de här rätterna"; test shopping_row_origins_test.dart "row 2 opens the sheet and never ticks off" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-99 | Anteckningen slutar bära "N recept" och "+ 2 dl" | U 2485, IR §2 | BYGGT | ingen "N recept"/"+ N dl" skrivs i anteckningen i menu_shopping_*.dart eller shopping_origin_parts.dart (sökt 19 dec) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-100 | Skafferimärket som eget fält (pantryMark): "Kanske hemma", "Kolla datum" | IR §2 | BYGGT | unified_shopping_item.dart ShoppingRowPantryMark; shopping_item_origin.dart; app_sv.arb; firestore.rules | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-101 | Tak 8 ursprung per vara | IR §2 | BYGGT | shopping_item_origin.dart maxEntries = 8, .take(maxEntries); test "dishes left out by the cap count in till" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-102 | Flytt av rätt: högst en skrivning per vara | IR §2 | DELVIS | en flytt ger ett save av veckodokumentet (weekly_menu_plan_viewmodel.dart:1323 -> firebase_weekly_menu_plan_repository.dart:170, ett set; i samma batch bara låd-uttag). Inköpslistans rader per vara ej kontrollerade (läst 2026-12-20) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
| V-103 | Listan följer veckan av sig själv efter ca 2 s; rader ändrade av användaren rörs inte | U 2533, U 2545 | BYGGT | lib/services/shopping/week_list_follower.dart; week_list_follow_notice.dart (filer finns); test/unit/services/shopping/week_list_follower_test.dart "a burst of saves to one week is one sync" (grön 19 dec). Fältet "Vad vill du ändra?" sparar via samma veckosparning och visar bandet "Inköpslistan räknar om" när veckan ligger på en lista (week_edit_apply_test.dart "the list band shows while the snackbar does") | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-104 | Märket "I stället för" på raden (valt alternativ i veckan) | IR §1, §5 | EJ BYGGT | lib/widgets/shopping/shopping_row_extras.dart nämner det bara i en kommentar | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-105 | Veckans val (EntryVariant) lagras på rätten | IR §5, VM Del 4 | BYGGT | lib/models/menu/entry_variant.dart; weekly_menu_plan_entry.dart; firestore.rules | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-106 | Märket "Har du hemma?" (i dag "Kanske hemma") | IR §1 | EJ BYGGT | ingen arb-nyckel "Har du hemma". Bara "Kanske hemma" (app_sv.arb) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-107 | "Köp senare, till lördagens lax" på raden | U 2545, IR §5 | EJ BYGGT | ingen arb-nyckel. Enda träff är kommentar shopping_row_extras.dart. Mätspärr mot Livsmedelsverket ej gjord (ej kontrollerat) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-108 | Receptknappen "Lägg i inköpslistan" ger rad med receptnamn utan dag | U 2485, IR §2 | DELVIS | app_sv.arb recipeAddToShoppingList finns. Receptnamn på raden ej verifierat | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-109 | BUT-2531: receptets vara slås inte ihop med veckans rad | IR §3, U 2485 | BYGGT | En rad veckan skrivit summeras inte med receptets mängd (shopping_item_management_module.dart:246-250); test shopping_item_management_module_test.dart:582-586 (BUT-2531) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-110 | Delad lista visar rätterna för alla medlemmar | U 2485 | BYGGT | origins följer med raden in i delad lista och visas för alla medlemmar (collaborative_item_card.dart, shopping_origins_sheet.dart; test collaborative_item_card_origins_test.dart) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-111 | Export och radering av origins | U 2485, IR §2 | DELVIS | Export: shared-residue.ts:90,391, test shared-residue.test.ts:344-345. Radering: origins på rader andra behåller sparas medvetet (ACCEPTED_DEVIATIONS BUT-2485); inget test fäster raderingen | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-112 | BUT-2535: "Från veckomenyn" på tom lista öppnar kontrollrutan när veckan har rätter | VM , U 2533 | BYGGT | veckomeny_shopping_flow.dart (öppnar bara om dishes > 0) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 12. Dela som bild (2543)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-113 | "Dela som bild" i ⋮ med undertext "Till familjechatten eller för utskrift" | VM Del 3, U 2543 | BYGGT | veckomeny_root_actions.dart; app_sv.arb | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-114 | "Dela veckan" med undertext "Med vänner i Butlery" | VM Del 3 | BYGGT | app_sv.arb menuShareWithFriendsHint | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-115 | Bild i A4-format med rubrik, dag och rätt, "Butlery" nere till höger | VMD §9, U 2543 | BYGGT | lib/widgets/menu/week_share_image.dart (400x566, _wordmark 'Butlery') | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-116 | Bilden visar inga namn, "N äter" eller byten per person | VMD §9, VM Del 3 | BYGGT | week_share_image.dart:24-25,202-241 har bara dag, lunch och övrigt, inget namn, antal eller allergi; tester week_share_image_test.dart och golden finns, påståendena ej öppnade | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-117 | Delning via telefonens delningsmeny som PNG, ingen PDF | U 2543 Malins svar, VM Del 3 | BYGGT | veckomeny_share_image_sheet.dart (import share_plus) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-118 | Döda textexporten (shareWeekMenuFromCategories, formatWeekMenu) borttagen | VM Del 3 | BYGGT | ingen träff för shareWeekMenuFromCategories eller formatWeekMenu i lib, test eller functions | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 13. Utanför denna yta eller senare steg

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-119 | Gruppens vecka: förslag och "Till inköpslista" | M A3 | EJ BYGGT | Planerat som egen tråd (steg 4). Ingen förslagsknapp i grupp-filer kontrollerad | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-120 | Delad lista för hushållet som mål för veckans varor | M A3 | EJ BYGGT | Planerat som steg 4 | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-121 | Steg 6 Inköp: Byt namn, gör om till delad lista, radera flyttas till ⋮ | M D | DELVIS | ⋮-menyn har byt namn, gör om till delad lista och radera (shopping_app_bar.dart:136-157, dolda för hushållslistan); inget test | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-122 | Inga nya Firestore-läsningar och ingen AI i flödena | M E, VM  | DELVIS | Befintliga flöden: tap-test:257-261 (4 veckoläsningar, 1 skafferi). Fältet "Vad vill du ändra?": ingen AI (WeekEditReader är fasta regler, week_edit_reader.dart) och lexikonet kommer från MenuService.loadLexicon (samma sessionscache som önskemålsfältet, lib/services/menu_service.dart). Saknas: läsräknartest för fältets flöde (ingen sådan fil finns, planens test 13) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-123 | Ingen nyhetstext i appen | VM, M B2 | BYGGT | Nyhetskatalogen är tom (whats_new_catalog.dart:22); tester whats_new_service_test.dart och whats_new_sheet_test.dart | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-124 | "Veckan kunde inte sparas." vid sparfel | M C  | BYGGT | app_sv.arb weeklyMenuSaveFailed | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-125 | "Börja planera om" och "Fyll i resten" visar samma sparfel | M C  | DELVIS | Båda knapparna går genom WeekFillRest (week_fill_rest.dart:16) och sparfelet är weeklyMenuSaveFailed (weekly_menu_plan_viewmodel.dart:758,1145); testet weekly_menu_fill_rest_viewmodel_test.dart:406-411 visar felet men inte båda knapparna sida vid sida | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## 14. Vad vill du ändra? (veckans ändringsfält)

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| V-126 | Fältet "Vad vill du ändra?" är ETT sökfält överst i veckan (Kalender) | Malin 19 dec 2026, beslutskort | BYGGT | week_edit_composer.dart ritas överst i veckomeny-kroppen (lib/views/veckomeny_view/veckomeny_body.dart) som ButlerySearchBox; week_edit_composer_test.dart "when the field shows" och "the input" (ett TextField, finns bara när veckan har rätter) | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-127 | Ångra finns bara i snackbaren, inget bestående Ångra | Malin 19 dec 2026, beslutskort | BYGGT | week_edit_apply_test.dart: Ångra efter Byt, Ändra och Ta bort, och "a refused save shows no snackbar and no Ångra"; ingen Ångra-knapp i week_edit_preview_card.dart utom steget i en "utan X"-kö. Att inget bestående Ångra finns är mätt som frånvaro i den filen, inte i ett eget test | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-128 | Ingen egen rätt matchar: fältet säger det och föreslår tre rätter, inget ändras | Malin 19 dec 2026, beslutskort | BYGGT | test/unit/viewmodels/menu/week_edit_preview_test.dart group "no own recipe matches" ("says so with the dish as typed and suggests at most three") | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-129 | "Ja" på "Menade du utan nötter?" listar rätter med nötter och, separat, orättade rätter; byts en i taget med Ångra | Malin 19 dec 2026, beslutskort | BYGGT | week_edit_preview_test.dart group "utan nötter" ("lists the dishes that contain it and, apart, those not read as"); week_edit_viewmodel_test.dart "asks first; Ja swaps the dish with nuts, then the unchecked"; week_edit_apply_test.dart "Ja, then Byt swaps the dish with nuts, shows Ångra and goes on to the next dish" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-130 | Dubbel negation som "utan nötfritt" frågar "Menade du utan nötter?", även i önskemålsfältet | Malin 19 dec 2026, beslutskort | BYGGT | test/fixtures/menu_wish_facit.dart rad "utan nötfritt" ask nötter (menu_wish_facit_test.dart grön 19 dec); test/fixtures/week_edit_facit.dart (week_edit_reader_facit_test.dart); allergy_wish_parser_test.dart "utan nötfritt"; week_edit_composer_test.dart "utan nötfritt asks first; Nej says it did not understand" | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
| V-131 | Okänt allergiord stoppar och frågar, gissar inte | Malin 4 dec 2026 (bekräftat i beslutskortet 19 dec) | DELVIS | Läsningen är bevisad: week_edit_facit.dart "utan räkfritt" EditKind.ask, menu_wish_facit.dart "räkfritt" ask och week_edit_viewmodel.dart answerQuestion (Nej eller okänd allergen ger NotUnderstood, inget skrivs). Saknas: widgettest av kortets text för ett okänt ord utan förslag | <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->

## Summering

- Antal rader: 131 (V-01 till V-131) <!-- claim-lint:ok ögonblicksbild 2026-12-19, raden skrivs om när koden ändras -->
- BYGGT: 83 <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
- DELVIS: 36 <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
- EJ BYGGT: 11 <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
- EJ BEVISAT: 0 <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->
- SKIPPAD: 1 (V-16, Malin 2026-12-20) <!-- claim-lint:ok ögonblicksbild 2026-12-20, raden skrivs om när koden ändras -->

EJ BEVISAT betyder att sökningen inte hittade bevis, inte att funktionen saknas. Flera av dessa går att kontrollera med en fortsatt läsning av respektive fil.
