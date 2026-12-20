# Löftesliggare: Hem

> Löftesliggare (CLAUDE.md regel 12), 2026-12-20. Beslutskedjan är gjord av tråden "Kontrollera vyerna mot redesignplanen"; underlag i /mnt/project-files/receptvy-kontroll/kedja-hem-kokbocker.md (ej i repot). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut. Statusen bygger på kodläsning och tester, inte på körning på telefon.

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| HM-01 | Filter och Sortera står först i chipsraden, filterknappen visar antalet aktiva filter | Malin 2026-12-06 10.59, kort cmsg_01W2hTjjYtozRHb8qudqGNLJDsTHDWAWMzn8kvCj1bjPFi (Hem del 1 = B) | BYGGT | MinaReceptFilterChip och MinaReceptSortChip i filter_chip_helpers.dart, test filter_chip_test.dart |
| HM-02 | Filtren öppnas som ark nerifrån med "Visa N recept" och Rensa alla; panelen ovanför korten är borta | Malin 2026-12-20, kort i tråden "Kontrollera vyerna mot redesignplanen" (cmsg_01W2hTjjYtozRHb8qudqGNLJDeGAFk15bQq6ECY792uQod) | BYGGT | library_filter_sheet.dart (showMinaReceptFilterSheet), nyckel filterShowResults |
| HM-03 | Sortering är en lista i ark | Malin 2026-12-20, samma kort som HM-02 | BYGGT | showMinaReceptSortSheet i library_filter_sheet.dart; valet av samma sortering växlar riktning som förut |
| HM-04 | Byt rätt byter kvällens planerade rätt på plats med Ångra och bytesikon, skickar inte till Meny | Malin 2026-12-20, samma kort som HM-02 | BYGGT | swapPlannedDish och undoDishSwap i hem_viewmodel.dart, hem_swap_action.dart, test hem_section_test.dart. Ersättaren kommer bara ur hushållets allergenfiltrerade pool |
| HM-05 | Byt rätt på en planerad rätt tar hänsyn till att ett barn lagar (högst 30 min) | Plan del 7, kedja-hem-kokbocker.md | BYGGT | hemCookPool i hem_dish_swap.dart (barn som lagar: högst 30 min, ingen reserv till långsammare rätt; en misslyckad hushållsläsning räknas som "inget barn", som i kalendern), test i hem_viewmodel_test.dart |
| HM-06 | Säsongshuvudet har ingen vänsterkant | Malin 2026-12-06 12.09 (hylla B) och 2026-12-20 | BYGGT | Border borttagen i seasonal_hero_header.dart |
| HM-07 | Offline-raden är en mörk rad under klockan som öppnar arket "Väntar på synk" | Malin 2026-12-06 12.21 (offline = A) och 2026-12-20 | BYGGT | OfflineIndicator (primär yta), LayoutComponents.offlineIndicator öppnar showSyncQueueSheet; test status_indicators_simplified_test.dart. Raden är delad, så samma mörka rad gäller överallt där den används |
| HM-08 | Hushållsraden och dess ark har sidomarginal 16 | Malin 2026-12-16 (16 i alla ark) och 2026-12-20 | BYGGT | household_now.dart och household_now_sheet.dart använder layoutMargin |
| HM-09 | Välj flera: ruta nerifrån med N valda, Markera alla och fyra knappar | Malin 2026-12-06 11.11, kort cmsg_01W2hTjjYtozRHb8qudqGNLJ8h1eBuhndNngGPjzzXfsuE | BYGGT | MinaReceptSelectionBox i selection_box.dart (#1548) |
