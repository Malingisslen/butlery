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
| U-06 | Mer, Socialt och inställningarna har vita rundade kort med mjuk skugga, som Hem | Malin 2026-12-22 23.09, genomgången vy för vy ("Vita kort, som Hem") | EJ BYGGT | Appen har linjer på papper |
| U-07 | Sökfältet är ljusgrönt i alla vyer | Malin 2026-12-22 23.09, genomgången vy för vy ("Ljusgrönt, som Hem") | EJ BYGGT | Appens har mörk kant |
| U-08 | Små rubriker är grå i alla vyer | Malin 2026-12-22 23.09, genomgången vy för vy ("Grå överallt") | EJ BYGGT | Gröna i Mer |
| U-09 | Undersidor har bara rubriken, utan streck och linje under | Malin 2026-12-22 23.09, genomgången vy för vy ("Bara rubriken") | EJ BYGGT | Alla undersidor har streck och linje |
| U-10 | Den ovalda fliken har mindre text än den valda, i alla flikar | Malin 2026-12-22 23.09, genomgången vy för vy ("Som nu: den ovalda mindre") | EJ BEVISAT | Inte kontrollerat mot koden |
| U-11 | Rutor man bockar i är runda i hela appen, tomma med tunn kant tills de bockas i. Gäller även Inköp och Allergener och kost | Malin 2026-12-22 23.15, kort "Ska rutorna man bockar i vara runda i hela appen?" ("A. Runda överallt"), bild designglidning/svar-rutor-inkop.png | EJ BYGGT | Appen har fyrkantiga utanför receptsidan |
