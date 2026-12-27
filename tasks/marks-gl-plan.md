# En ensam bokstav betyder inte "fri från" (uppföljning till BUT-2760, #2170)

## Mätt med riktig kod (12fc48890, före #2170, och b16944431, efter)
| Yta | Före #2149 | Före #2170 | Nu |
|---|---|---|---|
| Allergenbedömning av receptet | läser inte bokstaven | samma | samma: `mjöl (g)` INNEHÅLLER gluten, `mjölk (l)` INNEHÅLLER laktos |
| Inköpslistan: `mjölk (l)` + `laktosfri mjölk` | två rader | två rader | **en rad** | <!-- claim-lint:ok mätt av opus-builder, radantal i en tabell -->
| Skafferiet: `mjölk (l)` hemma mot `laktosfri mjölk` i receptet | täcker inte | täcker inte | **täcker** |
| Avbockning av `mjölk (l)` | växer vanlig mjölk | samma | **växer laktosfri mjölk** |
| Sökning på det som finns hemma: `sojasås (g)` | sojasås | **tamari** | **tamari** |
| Serverns hopslagning av skafferier | vanlig vara | **laktosfri/glutenfri** | **laktosfri/glutenfri** |

Samma sak gäller `(mg)`, `(gm)`, `(m)`, `mjöl g` och `mjölk, l`. `(mg)` kom med #2170; `(m)`, `(gm)` och
bokstav utan parentes kom med #2149.

## Regel
En bokstav för sig (`L`, `G`, `M`, även `MG`, `L/G`, `glass M`) ger ett eget märke (`lbokstav` osv.):
varken den vanliga varan eller den fria, som `lmärkt` för `Lgrädde` i #2170. Märkena är två, så att
`1 lmjölk`, som kan vara en liter vanlig mjölk, fortfarande inte täcker `mjölk (L)`. `ej L` hålls isär från `L`.

**Även versaler.** Radtolken skriver namnet med gemener, så på listan går `(L)` och `(l)` inte att skilja
åt. `L` är också tecknet för liter och storlek Large (`tortillabröd (L)`), och `M` är Medium.

**Räknas som säkert fritt:** utskrivna ord (`laktosfri`, `utan gluten`, `gluten-free`), `l-fri`, `minus L`
och förkortningarna `LF`, `GF`, `DF`, `MF`, `EF`, `NF`. Står ordet i namnet säger bokstaven inget mer:
`laktosfri mjölk (L)` är `laktosfri mjölk`.

**Kostnad:** `grädde (L)` och `laktosfri grädde` får var sin rad, och laktosfri grädde hemma täcker inte
`grädde (L)`. Vanlig grädde täcker den inte heller, precis som i dag. Ingen varning tas bort.

## Ändringar
1. `lib/services/ingredients/free_from_marks.dart` och `functions/src/family/free-from-marks.ts`: regeln.
2. `lib/services/ingredient_match_service.dart`: det som saknas visas som `mjöl (g)` när raden har liten
   bokstav, inte `mjöl (G)`.
3. Vektorerna i `pantry-identity-vectors.json` tas om ur Dart-koden, med nya par.

## Tester
`ingredient_identity_test`, `product_marks_test`, `pantry_identity_vectors_test`,
`ingredient_match_registry_test`, `menu_shopping_free_from_test`, `shopping_line_cleaner_test`,
`recipe_pantry_check_test`, pantry-testerna, `npm run test:pantry-identity`, `flutter analyze`.
Nyckeln för registrets namn och alias jämförs före och efter.

## Router, avvikelser, data
`stakeholder_router.py`: tier `single`, `high_stakes_hits` tom. Ingen rad i `accepted-deviations.md` rör
märkena. Nyckeln sparas i veckoradens fingeravtryck (generatedAs), men ingen flytt behövs före testgruppen. `mergeOwnPantryIntoHousehold` driftsätts om.

## Kvar
- `2 dl (L) mjölk`, med bokstaven före varan, tappar bokstaven på listan (känt sedan #2170).
- `Lfri mjölk` ger ingen falsk laktosfri vara, men sökningen på det som finns hemma läser den som vanlig mjölk,
  så vanlig mjölk hemma räknas där som att raden täcks. Samma sak för `pasta MG` utan parentes.
- `mjölk (l)` och `mjölk (L)` är samma nyckel, eftersom radtolken tar bort skillnaden.
- `LF` och `NF` betyder "low fat" och "non-fat" i vissa engelska recept.

## För Malin
- "(g)" och "(l)" efter en vara kan betyda gram och liter. Appen kunde läsa dem som glutenfri och
  laktosfri, så att vanlig mjölk hemma räknades som laktosfri. Det rättas.
- Allergivarningarna på recepten läser inte bokstaven och visade rätt på de rader som mättes.
- En ensam bokstav, stor eller liten, räknas nu som osäker. "Grädde (L)" får en egen rad på listan, och
  varken vanlig eller laktosfri grädde hemma räknas som att du har den. Vid #2170 stod det att "(L)" räknas
  som laktosfri. Det gäller inte längre.
- Rader där "laktosfri" eller "glutenfri" står utskrivet läses som förut.
- Det som kan bli fel är en rad för mycket på listan.
