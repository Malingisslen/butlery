# BUT-2685: bråk och spann blir en mängd vid import

Fel (mätt med prov): tolken lämnar "1/2", "1 1/2", "2-3", "1/2-1", "1-1,5", "1½-2" som text och
`RecipeIngredient._parseAmount` svarar null. En importerad rad sparas utan mängd, en skriven med.

## Vägval
- **A. Ett spann sparas som sin låga ände**, som en skriven rad redan gör. Inget nytt kort till Malin:
  inköp tar toppen (Malin 2026-10-30), portionsbytet räknar båda ändar, näringen tar mitten, allt ur
  radens text. Alternativ: spara mitten. Då skulle skriven och importerad rad skilja sig.
- **B. En gemensam läsare i `QuantityParser`**, i stället för samma mönster i flera filer.
  `ingredient_parser.dart` ligger dessutom vid radgränsen.
- **C. Filer utöver uppdraget:** `quantity_parser.dart` (B) och `ingredient_quantity.dart`.
  Den senare delar spann bara vid - och –, så "2—3 dl" skulle annars köpas som 2.
- **Svagast:** när mängden finns byggs den skalade raden av mängd, enhet och namn i stället för av
  texten. Ett spann som steg 4 missar visar då bara sin låga ände. Därför levereras allt i samma PR.

## Ändring
1. `lib/utils/text/quantity_parser.dart`: mönster för en mängd (heltal, decimal, "1/2", "1 1/2", "½",
   "1 ½", "1½"), spanntecknen - – — ‒, valfritt ca/ev före en ände, och en läsare som ger låg och hög
   ände eller null. Aldrig `parse()`:s 1,0 för oläsbart; "1/0" och "1-2-3" ger null.
2. `lib/models/recipe/recipe_ingredient.dart`: `_parseAmount` använder läsaren och tar låga änden.
   "1/2" blir 0,5. Kommentaren om att "1/2" och spann förblir null tas bort.
3. `lib/utils/text/ingredient_parser.dart` och `ingredient_quantity.dart`: — och ‒ är spanntecken, och
   båda ändar får vara blandade tal. "1 1/2-2 dl" och "1 ½ - 2 msk" behåller enhet och mängd;
   "1-1 ½ dl" får låg 1 och hög 1,5. `ingredient_parser.dart` håller sig inom radgränsen.
4. `lib/widgets/common/input/portion_scaler_logic.dart`: `_leadingRange` tar bråk, blandade tal och ca.
   Dubbelt av "1 ½ - 2 msk" blir "3-4 msk" (i dag "3 - 2 msk"), av "1 1/2-2 dl" "3-4 dl", av "½-1 tsk"
   "1-2 tsk", av "ca 2-3 msk" "ca 4-6 msk". Kommentaren om att spann har `amount == null` tas bort.
5. `lib/services/nutrition/nutrition_line_reader.dart`: `_needsReading` och `_range` tar även spann med
   tecken ("½–1", "1½-2"), — och ‒, och blandad övre ände ("1–1 ½"), så att näringen tar mitten.

## Utanför
Sparade recept (inga användare före testgruppen), "2 till 3", matlagningslägets egen uppdelning och
`lib/services/tagging`, där `IngredientLineWeigher` läser mängden och får fler rader med vikt.

## Acceptanskriterier (stakeholder router: single, inga high-stakes-träffar, 2026-12-24)
- Software Architect: en läsare för mängd och spann, inget nytt mönster per fil, ingen ny klass eller
  tjänst; modellen beror bara på `QuantityParser`, som i dag.
- Product Manager: skriven och importerad rad ger samma mängd; inköp köper fortfarande toppen; ingen
  rad som läses rätt i dag ändras; en mängd appen inte förstår blir tom, aldrig 1.

## Verifiering
- Enhetstester, ett fall per skrivsätt: `quantity_parser_test`, `ingredient_parser_test`,
  `ingredient_quantity_test` (— köper toppen), `recipe_ingredient_test`, `portion_scaler_logic_test`
  (exemplen i steg 4), och näringens radläsare (½–1 ger 0,75).
- `recipe_ingredient_test.dart` kräver i dag null för "1/2" och spann. De testen skrivs om enligt A.
- Befintliga tester i `test/unit/services/{nutrition,shopping}` och skalarens widgettester.
- Länkimportens mätning (testet i PR 1966, sidorna ligger utanför repot) före och efter, jämförd rad
  för rad i `resultat-lankar.tsv`: ingen rad som är rätt före får ändras. Går den inte att köra sägs det.
- `flutter analyze --fatal-infos`, `node tools/check_loften.mjs`. Ingen vy eller layout ändras.

## What this means in plain language
- Importerar du ett recept med "1/2 dl" eller "2-3 msk" förstår appen nu mängden. I dag blir den tom.
- Ändrar du antalet portioner räknas båda siffrorna om. I dag kan "1 ½ - 2 msk" bli "3 - 2 msk".
- Inköpslistan köper den högre siffran, som du har bestämt, och näringen räknar på mitten.
- Recept som redan är sparade ändras inte. De behöver importeras igen för att få mängden.
- Risken är att en ovanligt skriven rad läses fel. Därför jämför vi riktiga receptsidor före och efter.
  Ändringen går att backa, men recept som importerats under tiden behåller sina mängder.
