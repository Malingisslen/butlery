# Löftesliggare: Utseende

> Facit för hur appen ser ut (CLAUDE.md regel 12). Här ligger regeln, det som gäller i alla vyer och tekniska byten av testbilder. Det som bara gäller en vy ligger under "Utseende" i vyns egen lista. En vy mäts mot de här raderna, aldrig mot appen, goldens eller labbet.

## A. Regeln

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| U-01 | Besluten är målet. Appen, goldens och labbet mäts mot dem och är aldrig själva källan till ett beslut. | Malin 2026-12-22, kort "Ja, besluten är målet"; ersätter "goldens är målet" (31 okt) | BYGGT | `.claude/rules/design-system.md`, "What a view is measured against" |
| U-02 | En ändrad golden stoppas om ändringen inte pekar på en rad i facit | Malin 2026-12-22, samma kort | BYGGT | `tools/check_golden_decisions.mjs`, körs i `build-validation.yml` |
| U-03 | Varje vy får ett facit där varje synlig detalj pekar på ett val; det som saknar val frågas med bilder | Malin 2026-12-22, samma kort | DELVIS | Hem är skrivet (`hem.md`, "Utseende"); övriga vyer återstår |

## B. Gäller i alla vyer

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| U-04 | Sidmarginalen är 16 | Malin 2026-12-16 | EJ BEVISAT | Inte kontrollerat vy för vy |
| U-05 | Chips är gröntonade med tunn kant | Malin 2026-12-08 22.27, kort "Som nu" | EJ BEVISAT | Stämmer på Hem; övriga vyer inte kontrollerade |
| U-06 | Mer, Socialt och inställningarna har vita rundade kort med mjuk skugga, som Hem | Malin 2026-12-22 23.09, genomgången vy för vy ("Vita kort, som Hem") | BYGGT | `ButleryListSection` ritar raderna i vitt kort (`lib/widgets/common/list/card_row.dart`); Mer, inställningar, konto, Socialt och aviseringar. Ark och dialoger får inget kort. `golden:mer` `golden:notiser` `golden:mina_recept*` `golden:egna_taggar` |
| U-07 | Sökfältet är ljusgrönt i alla vyer | Malin 2026-12-22 23.09, genomgången vy för vy ("Ljusgrönt, som Hem") | BYGGT | `lib/widgets/common/butlery_search_box.dart` fylld ljusgrön utan kant; test `butlery_search_box_test.dart`. `golden:inkopslista` `golden:mina_recept*` |
| U-08 | Små rubriker är grå i alla vyer | Malin 2026-12-22 23.09, genomgången vy för vy ("Grå överallt") | BYGGT | `lib/widgets/common/section_heading.dart` och `section_band.dart` grå; test `section_heading_test.dart`. `golden:mer` `golden:inkopslista` |
| U-09 | Undersidor har bara rubriken, utan streck och linje under | Malin 2026-12-22 23.09, genomgången vy för vy ("Bara rubriken") | BYGGT | Strecket borttaget ur `butlery_top_bar.dart` och `butlery_page.dart`; test `butlery_page_test.dart`. `golden:faq` `golden:fran_sociala_medier` `golden:importera*` `golden:skriv_sjalv_recept` `golden:tala_in_recept` `golden:taggdetalj` `golden:recepteditor*` `golden:vantar_pa_synk*` |
| U-10 | Den ovalda fliken har mindre text än den valda, i alla flikar | Malin 2026-12-22 23.09, genomgången vy för vy ("Som nu: den ovalda mindre") | BYGGT | `lib/theme/components/navigation_themes.dart` ovald flik `labelMedium`; `UnderlineTabs` hade redan mindre ovald text |
| U-11 | Rutor man bockar i är runda i hela appen, tomma med tunn kant tills de bockas i. Gäller även Inköp och Allergener och kost | Malin 2026-12-22 23.15, kort "Ska rutorna man bockar i vara runda i hela appen?" ("A. Runda överallt"), bild designglidning/svar-rutor-inkop.png | BYGGT | `lib/widgets/common/input/butlery_checkbox.dart` alltid rund och tom; `design/tokens.json`; test `butlery_checkbox_test.dart`. `golden:receptdetalj*` `golden:recipe_timer_chips` `golden:inkopslista` `golden:recepteditor*` |
| U-12 | Frågor mitt på skärmen är ett vitt kort med rundare hörn, mjuk skugga och ingen kant | Malin 2026-12-23 09.04, genomgången vy för vy ("Vitt kort, rundare") | EJ BYGGT | Appen har tunn kant och mindre hörn (`lib/theme/components/navigation_themes.dart`) |
| U-13 | Ark nerifrån är vita, rundare och utan kant, med rader delade av tunna linjer och utan kryss | Malin 2026-12-23 09.04, genomgången vy för vy ("Vitt, rundare och utan kant") | EJ BYGGT | Appen har papper, tunn kant och kryss (`navigation_themes.dart`) |
| U-14 | Menyn bakom de tre prickarna öppnas som ett ark nerifrån överallt | Malin 2026-12-23 09.04, genomgången vy för vy ("Ark nerifrån överallt") | EJ BYGGT | Appen har en liten ruta med kant (`lib/widgets/common/menus/butlery_menu.dart`); Hem har redan ark (HM-34) |
| U-15 | Välja ur en lista är en riktig rullgardinsmeny: en vit ruta direkt under fältet | Malin 2026-12-23 09.04, genomgången vy för vy ("Vit ruta under fältet", med kommentaren "Men en riktig dropdown-meny"), bild designglidning/smadelar-kommentarer.png | EJ BYGGT | Appens lista ser ut som en meny med kant (`butlery_menu.dart`) |
| U-16 | Fält man skriver i är vita med mjuk skugga och utan kant. Ett fel visas med röd kant och text under | Malin 2026-12-23 09.04, genomgången vy för vy ("Vitt med skugga"); den röda kanten syns i bilden Malin valde | EJ BYGGT | Appen har papper med tunn kant (`lib/theme/components/input_themes.dart`). Hur fält ser ut inne i vita ark är ställt till Malin 2026-12-23, bild designglidning/falt-i-ark.png |
| U-17 | Välja en av flera är en ring med prick; flera val är rund ruta med bock (U-11) | Malin 2026-12-23 09.04, genomgången vy för vy ("Ring med prick") | EJ BEVISAT | Utseendet inte kontrollerat mot koden |
| U-18 | Knappar är 46 höga med samma hörn som på receptsidan, i alla vyer. Färgerna är som förut | Malin 2026-12-23 09.04, genomgången vy för vy ("Som på receptsidan") | EJ BYGGT | Byggt på receptsidan (R-56); övriga vyer återstår |
| U-19 | Korta besked längst ner är mörkgröna med rundare hörn | Malin 2026-12-23 09.04, genomgången vy för vy ("Mörkgrönt, rundare") | DELVIS | Mörkgrönt finns; hörnen är mindre (`lib/theme/components/feedback_themes.dart`) |
| U-20 | Välja datum är ett ark nerifrån med kalender, och knappen säger vilken dag man väljer | Malin 2026-12-23 09.04, genomgången vy för vy ("Ark med kalender") | EJ BYGGT | Appen har systemets datumruta |
| U-21 | Välja tid är en urtavla i en vit ruta med samma hörn, skugga och knappar som andra rutor | Malin 2026-12-23 09.04, genomgången vy för vy ("Som nu, urtavla", med kommentaren "Men med samma design som övriga (alltså vit bakgrund osv)"), bild designglidning/smadelar-kommentarer.png | EJ BYGGT | Appen har systemets urtavla utan appens utseende |
| U-22 | Växlare med ifyllda rutor finns inte; det är textflikar med streck | Malin 2026-12-23 09.04, genomgången vy för vy, felet i listan om Dialoger, menyer och smådelar; Malin svarade "Nästan, se kommentar" och kommenterade inte felet | EJ BYGGT | `lib/widgets/common/butlery_segment_switch.dart` ritar ifyllda rutor |
| U-23 | Minus och plus ser ut som portionsväljaren överallt, även för matlådor och Vilka äter | Malin 2026-12-23 09.04, genomgången vy för vy ("Ja, så ska det se ut" om De mindre vyerna, med felen i listan rättade); samma fel stod i listan om smådelarna | EJ BYGGT | `lib/widgets/pantry/meal_boxes/meal_box_stepper.dart` är fyrkantig med kant |
| U-24 | Raderna ligger i vita kort även i Meny någon delat, Lägg till i grupp, Förslag till ändring och Två versioner | Malin 2026-12-23 09.04, genomgången vy för vy ("Ja, så ska det se ut" om De mindre vyerna, med felen i listan rättade), bild designglidning/m-jamfor.png | EJ BYGGT | Raderna ligger direkt på bakgrunden |
