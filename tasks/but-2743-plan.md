# BUT-2743: torkade lasagneplattor räknas inte som kött

Malins ja 2026-12-27, kort "Får jag ta bort köttvarningen på torkade lasagneplattor?", svar "Ja, ta bort den".
Kortet sa att mjölkvarningen står kvar.

## Orsak (mätt)
`IngredientNormalizer` gör "torkade lasagneplattor" till "lasagne", och uppslaget ger då den färdiga rätten
`lasagne-ready` (kött, mjölk, gluten). "9 lasagneplattor" utan "torkade" träffar rätt vara och varnar inte.
Att rätta normaliseringen skulle också ta bort mjölkvarningen, och det är inte godkänt.

## Ändring
- [x] `dried_lasagne_sheets.dart` (ny, ren funktion): säger raden bara torkade lasagneplattor, med mängd och sort,
      tas `meat` bort från träffen `lasagne-ready`. Allt annat i träffen är kvar.
- [x] `certified_lookup.dart` använder den innan djurslaget bedöms.
- [x] `kTagGeneratorVersion` 2.4.30, avvikelsefilerna, `lib/services/CLAUDE.md`.

## Klart när
- [x] Test som faller före ändringen: kött och kostråden som följer av köttet borta; mjölk, laktos, gluten och ägg som förut.
- [x] Test att färdig lasagne, "torkad lasagne", färska plattor och rader som nämner annan mat är oförändrade.
- [x] Alla registrets namn och testreceptens rader lästa före och efter: bara raderna ovan ändras.

Router: tier single (Data/ML). Villkor: inget annat besked ändras, ingen ny FRI för mjölk, gluten eller ägg.

För Malin: "9 torkade lasagneplattor" varnar inte längre för kött. Varningen för mjölk är kvar, och färdig lasagne är
fortfarande kött och mjölk.
