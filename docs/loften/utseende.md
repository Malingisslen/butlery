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
