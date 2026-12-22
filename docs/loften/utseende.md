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
