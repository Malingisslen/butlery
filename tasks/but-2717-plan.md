# BUT-2717: säkra falska varningar på engelska ord tas bort

Malins ja 2026-12-26 (kort "Ja, ta bort de säkra"). Osäkra ord behåller sin varning.

- [x] `CompoundSplitter` delar inte inne i de engelska orden (ginger, mackerel, herring, portobello, ostrich med flera).
- [x] Jämförelse före och efter över namnen i registret: bara falska varningar försvann, det varan själv innehåller varnar kvar.
- [x] `kTagGeneratorVersion` 2.4.28, tester, avvikelsefilerna.

Kvar med varning: rennet, aspen ensamt, gingerbread, fillet ensamt. Fortfarande fel åt det stränga hållet: blood orange i ental, herring roe, yellowtail fillet, roman cauliflower.

För Malin: ingefära, makrill, sill, portobello och struts på engelska slutar varna för alkohol, gluten och mjölk.
