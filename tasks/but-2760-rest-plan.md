# Resten av fritt-från-märkena (BUT-2760, efter #2149)

## Läget på 0b4f687bb (kört genom radtolken, `ProductMarks` och registrets matchning)
| Rad | Läses i dag som | Skada |
|---|---|---|
| `2 dl Lgrädde` | omärkt, matchas mot `cream-double` | vanlig dubbelgrädde hemma täcker raden |
| `Lyoghurt`, `Lsmör` | omärkt, matchas mot `yogurt-natural`, `almond-butter` | samma sak, och fel vara |
| `glass M ekologisk` | omärkt, matchas mot `glass` | vanlig glass täcker mjölkfri |
| `400 g pasta (MG)` | nyckeln `pasta` | läggs ihop med vanlig pasta |

`(GM)`, `(M,G)` och `L-grädde` läses redan rätt.

## A. Val att granska

### 1. "Lgrädde": bokstav ihop med en känd vara
**Regel.** `l`, `g` eller `m` först i ett ord är ett märke när resten av ordet börjar med en vara i en
sluten lista: mjölk (även mellan-, lätt-, standard-, fil-), grädd (även visp-, matlagnings-), kefir,
kvarg, keso, yoghurt, smör, margarin, glass, creme/crème/créme, pasta, spaghetti, makaron, nudl, mjöl,
vetemjöl, majsmjöl, rismjöl, bröd, knäckebröd, ströbröd, kex, müsli, pizza, tortilla, soja, havre, buljong, korv, ketchup,
senap, majonnäs, choklad, sås. Tecknet före får inte vara bokstav, siffra, apostrof eller bindestreck.

**Eget märke, inte "laktosfri".** Ordet blir `lmärkt grädde` (`gmärkt`, `mmärkt`), på samma sätt som
`V` och `VG` fick egna märken i #2149. Skäl: `1 lmjölk` är oftast "1 l mjölk" med tappat mellanslag, och
radtolken lämnar namnet `lmjölk` utan spår av mängden. Läst som laktosfri skulle vanlig mjölk hemma
täcka ett recept med laktosfri mjölk. Med eget märke täcker raden varken den vanliga eller den laktosfria.
- *Alternativ:* läs som `laktosfri`. Då läggs `Lgrädde` ihop med `laktosfri grädde`, men `1 lmjölk`
  blir en falsk laktosfri vara. Avråds.
- *Kostnad:* `Lgrädde` och `laktosfri grädde` får var sin rad, som i dag.
- Mängd före ordet ändrar inget, eftersom det egna märket är säkert åt båda hållen.

Vanliga ord rörs inte: `glass`, `gris`, `grädde`, `lättgrädde`, `margarin`, `makaroner`, `lost`, `most`,
`lchf bröd`, `mlgrädde`, `mskgrädde`, `dlgrädde` (provkört mot mönstret). Sökning i `docs`, `test`,
`lib`, `assets` och `functions/src` gav inget ord som mönstret träffar.

### 2. "glass M ekologisk"
**Regel.** Ett fristående `M` är `mjölkfri` också när resten av ledet är ord ur en sluten lista
(ekologisk/-t/-a, eko, krav, kravmärkt/-a, svensk/-t/-a, naturell/-t/-a) eller tillagningsord
(`PreparationWords`), och ledet slutar med namnets slut, `;`, `)` eller `]`. Komma och `och` räknas inte
som slut: `glass m ekologisk, mörk choklad` och `yoghurt m naturell, rostad müsli` är "med".

**Rättat på köpet.** `glass m mörk choklad` lästes på main som mjölkfri, så vanlig glass med samma
register-id kunde täcka mjölkfri glass. När ett tillagningsord följs av något annat kan `M` vara
båda delarna (`ost M riven, lagrad`), så namnet får det egna märket `mmärkt`: varken vanlig eller mjölkfri.

### 3. "(MG)"
**Regel.** `mg` är mjölkfri och glutenfri när det står direkt efter `(` eller `[` och följs av slutet på
parentesen, namnets slut, komma eller semikolon (en punkt emellan går bra), och ingen mängd står före. Det ger samma
märken som `(GM)`. Annars är `mg` milligram: `salt (200 mg)`, `koffein 200 (mg)`, `(mg/100 g)`,
`(mg per dag)`. `mg` ligger kvar i `_notLetterCodes`; undantaget hoppar över den listan och
inget annat: mängd, storlek och "innehåller" prövas som för andra bokstäver.
- *Kostnad:* `magnesium (mg)` får en egen rad. Registret har inget namn med `mg`, `magnesium` eller
  `vitamin`.

### 4. "(L)" och "(G)" försvann på vägen till listan (R2 i granskningen)
Radtolken skriver namn med gemener, och `ShoppingLineCleaner` tog bort `(l)` och `(g)` som rester av en
mängd. Därför täckte vanlig grädde hemma `2 dl grädde (L)`, trots #2149. **Regel:** `(l)` och `(g)` står
kvar när ett ord står före och ingen siffra står närmast före. *Kostnad:* en rest som `mjöl (g)` får en
egen rad. Testfallen `grädde (l)` och `mjöl (g)` i `shopping_line_cleaner_test.dart` väntade sig det
gamla valet och är ändrade.

### 5. Det egna märket visas inte
Sökningen på ingredienser visar det som saknas med namn. Där står `grädde (L)`, inte `lmärkt grädde`.
Uppslaget görs utan bokstaven, annars lästes `Lsmör` som mandelsmör.

**Svagaste punkten:** varulistan i 1. En vara som saknas där läses som i dag.

## Fortfarande inte täckt
- 1: `lmjölk` och `Lgrädde` räknas inte som laktosfria, så laktosfri vara hemma täcker dem inte;
  varor utanför listan; varor på vokal eller som ger ett riktigt ord (`Lost`, `Lägg`, `Gris`); två
  bokstäver ihop med varan (`LGpasta`, `VLgrädde`).
- 2: andra ord efter `M` (`glass M vanilj`, `glass M 10%`), och `glass M ekologisk, fryst`, som läses som
  "med" för att komma inte räknas som slut. `lax m stekt lök` får en rad för mycket, som i dag.
- 3: `pasta, MG` och `MG` utan parentes.
- 4: `2 dl (L) grädde`, med bokstaven före varan. Där går den inte att skilja från `(g) mozzarella`.
- Hittat vid mätningen, utanför uppdraget, bör få eget ärende: `Lfri mjölk` matchas mot vanlig mjölk.
  Radtolken läser `L grädde`, `MG pasta` och `pasta MG` som måttenheter, så märket är borta innan
  regeln körs, och `pasta MG` får ett tomt namn.

## B. Ordning
1. Flytta märkesdelen oförändrad till `functions/src/family/free-from-marks.ts` (ja från huvudtråden)
   och kör vektorerna före regeländringen.
2. Reglerna i `lib/services/ingredients/free_from_marks.dart` och i `free-from-marks.ts`. Mönstren byggs
   ur namngivna listor på båda sidor, och paritetstestet jämför listorna.
3. `lib/services/shopping/shopping_line_cleaner.dart` (4) och `lib/services/ingredient_match_service.dart` (5).
4. Tester, och nya par i `pantry-identity-vectors.json` tagna ur Dart-koden, namn utan märke inräknade.

## Tester
- **Hålls isär, med och utan samma register-id:** `Lgrädde`/`grädde`, `Lgrädde`/`laktosfri grädde`,
  `lmjölk`/`mjölk`, `lmjölk`/`laktosfri mjölk`, `Gpasta`/`pasta`, `Mglass`/`glass`,
  `Lfilmjölk`/`filmjölk`, `glass M ekologisk`/`ekologisk glass`, `glass (M eko)`/`glass`,
  `pasta (MG)`/`pasta`, `pasta (MG)`/`pasta (G)`, `pasta [MG]`/`pasta`, `pasta (MG, eko)`/`pasta`.
- **Är samma vara:** `Lgrädde`/`lgrädde`, `pasta (MG)`/`pasta (GM)`,
  `glass M ekologisk`/`mjölkfri glass ekologisk`.
- **Skriven rad hela vägen** (rad, radtolk, `ShoppingLineCleaner`, veckans lista, skafferi):
  `menu_shopping_free_from_test.dart`.
- **Får inget märke:** orden under "Vanliga ord rörs inte", `glass m ekologisk choklad`,
  `glass m ekologisk, mörk choklad`, `glass m ekologisk och mörk choklad`,
  `yoghurt m svensk, flytande honung`, `yoghurt m naturell, rostad müsli`, `lax m skinn`, `salt (200 mg)`, `koffein 200 (mg)`, `1 M ägg`, `ägg (M)`,
  `räkor strl M`.
- **Hemma täcker inte:** vanlig grädde hemma mot `Lgrädde`, `lmjölk` hemma mot `laktosfri mjölk`,
  vanlig pasta hemma mot `pasta (MG)`, genom veckans lista och registrets matchning.
- **Ingen ny delning:** nyckel och märken för registrets namn, alias och testreceptens rader jämförs
  före och efter; en skillnad på en omärkt vara stoppar bygget.
- **Kommandon:** `flutter analyze`; `flutter test` på testfilerna ovan samt
  `pantry_identity_vectors_test.dart` och `product_marks_test.dart`; i `functions`:
  `npm run test:pantry-identity` och `npm run build`.

## Router, avvikelser, data
`python tools/stakeholder_router.py --json lib/services/ingredients/free_from_marks.dart
lib/services/ingredient_match_service.dart lib/services/shopping/shopping_line_cleaner.dart
functions/src/family/pantry-identity.ts functions/src/family/free-from-marks.ts
functions/src/__tests__/pantry-identity.test.ts`: tier `single`,
`high_stakes_hits` tom, panel DPO, QA, Security Architect, Vendor. Villkor: inga nya personuppgifter,
läsningar, skrivningar eller leverantörer, och inget varunamn i loggar. Huvudtråden kör panelen.

`accepted-deviations.md` söktes på ärendet och på märkena; inget beslut där krockar. Nyckeln sparas inte
i skafferiet, så ingen flytt behövs. `mergeOwnPantryIntoHousehold` driftsätts om.

## Fråga till Malin
Ingen. Valet under 1 är ett säkerhetsval och redovisas i sammanfattningen.

## För Malin
- Tre skrivsätt till känns igen: "Lgrädde", "glass M ekologisk" och "pasta (MG)". De får egna rader på
  inköpslistan, och den vanliga varan hemma räknas inte som att du har dem.
- "Lgrädde" och "laktosfri grädde" får var sin rad. "1 lmjölk" kan vara en liter vanlig mjölk
  med ett tappat mellanslag, och då vill vi inte att den räknas som laktosfri.
- "Grädde (L)" i ett recept räknas nu som laktosfri hela vägen till listan. Förut tappades bokstaven på
  vägen, så vanlig grädde hemma kunde räknas som att du hade den laktosfria.
- Vanliga ord som "glass", "gris" och "lättgrädde" påverkas inte.
- Ovanliga skrivsätt kan fortfarande missas, till exempel "glass M vanilj" och "LGpasta". Läs
  förpackningen.
- Det som kan bli fel är en rad för mycket på listan. Ändringen går att backa och rör inget du sparat.
