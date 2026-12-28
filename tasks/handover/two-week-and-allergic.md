# Överlämning: två veckor på inköpslistan (BUT-2548), 27 dec 2026

## Klart i main
PR 2093, 2104, 2111, 2114 (två veckor), 2158, 2162, 2167, 2184. Ordläsningen (`readsWeeks`) är avstängd.

## Ordläsningen: two-week-word-reader.patch
Lägg på med `git apply --3way tasks/handover/two-week-word-reader.patch` (gjord mot main efter PR 2184).
- `two_week_reader_test.dart` och `two_week_wish_facit_test.dart`: gröna.
- Blint prov: 93,3 % rätt, målet är 95 %. Slå inte på flaggan.
- Kodgranskning gjord (utan blockerande fynd). Testgranskning och integrationsgranskning saknas.
- Kvar: "Vecka 40 och 41" läses som en vecka med 41 middagar. "planera varje vecka, fixa 5",
  "don't make a two week menu", "14 middagar förra månaden var pasta" och "12 d vitamin" ger två veckor.

## "ingen kiwi, jag är allergisk"
Appen svarar "Vi förstod inte ”allergisk”". Ingen kod sparad. Ordet bör knytas till maten före,
eller ge en tydlig fråga. Befintliga allergikrav får inte försvinna.

## Senare
BUT-2708, BUT-2747, BUT-2734, BUT-2735, BUT-2741.
