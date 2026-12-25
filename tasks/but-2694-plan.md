# BUT-2694: "Laga igen" i Lagade recept registrerar lagningen

Källa: koordinatorns uppdrag 2026-12-25. Rollroutern: `single` (tillgänglighet, varumärke),
inga känsliga delar.

Orsak: `cook_history_view.dart` öppnar lagningsläget och läser aldrig vad det lämnar
tillbaka, så Klart gör ingenting. Hem gör rätt i en egen privat metod.

- [x] Hems väg blir gemensam: `CookedFinishFlow.cook(context, recipe)`. Hem och Lagade recept
      använder den. I en sidopanel öppnas lagningsläget i helskärm, som från receptsidan.
- [x] Listan läses om när lagningen är sparad och när Ångra tagit tillbaka den, utan att
      sidan blinkar eller tappar äldre rader.
- [x] Ett recept utan steg: "Skriv stegen" och "Till inköpslistan" gjorde inget från Hem och
      Lagade recept. De öppnar nu receptsidan, där båda finns.
- [x] Test: Klart registrerar och raden syns, Ångra tar bort den, Avsluta registrerar inget.

Kostnad: en listläsning per lagning från listan.

## Till Malin
"Laga igen" fungerar som att laga från receptet: lagningen sparas, du får frågan hur det blev,
och skafferiet kan dras.
