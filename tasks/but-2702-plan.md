# BUT-2702: engelska "asparagus" är inte fisken asp

Malin 2026-12-26 06:50 UTC: "Ta bort varning om asparagus". Bara det ordet; liknande engelska ord listas i eget ärende.

- [x] `CompoundSplitter._scoreSplit`: "asp" + "aragus…" är ingen delning.
- [x] `kTagGeneratorVersion` 2.4.25, så att sparade recept räknas om.
- [x] Test: asparagus i flera skrivsätt varnar inte för fisk; asp, aspfilé, "asp med asparagus" och "asparagus and salmon" gör det.
- [x] Jämför före och efter på alla engelska namn i registret: bara asparagus-raderna ändras.

För Malin: "asparagus" läses som sparris och varnar inte längre för fisk. Fisken asp varnar som förut.
