# BUT-2719: engelska ord som läses som fria från något de innehåller

Koordinatorns val 2026-12-26, inte Malins: bara strängare, aldrig friare.

- [x] Läs alla namn i registret och en egen lista med engelska varor, leta efter "fri" där varan kan innehålla ämnet.
- [x] Ett namn som två varor delar bevisar inget fritt om den andra varan innehåller mer (`RivalName`).
- [x] "breaded", "battered", "coated", "stuffed", "monterey jack", "gingersnaps": raden är inte läst (`MatchCertainty`).
- [x] Rom som kan vara fiskrom, färsk pasta (ägg), bone broth och patties (kött): öppet (`UnsaidAnimal`).
- [x] Varor där många tillverkare har mer i: ägghalvor, tartarsås, speculoos, wontondeg, fiskfrikadeller (`UnknownMake`).
- [x] "meatballs" är köttbullar, "deviled egg" är ägghalvor (ingredienslistan).
- [x] `kTagGeneratorVersion` 2.4.26, tester, avvikelsefilerna.
- [x] Jämför före och efter på alla namn: inget blir friare och ingen varning försvinner.

För Malin: ord som "Indonesian soy" och "monterey jack" visas som ej kontrollerade i stället för fria från gluten och mjölk.
