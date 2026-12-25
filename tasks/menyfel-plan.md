# Tre äldre fel i menyn (2026-12-25)

Skriven efter de första ändringarna, inte före: arbetet började som tre små rättningar och
visade sig röra fler än en fil.

- [x] `fish_wish.dart`: fraserna gärna, helst, varav, "minst N", "max N min", säkra kort och
      Storsparvecka får stå bredvid en önskad fisk. "Minst fisk" utan tal räknas inte.
- [x] `unread_refusal.dart`: ett nej i en egen del sist i önskemålet föreslår sin allergen
      även när en rätt står före det.
- [x] `calendar_slot_cells.dart`, `calendar_markers.dart`: hörnets verkliga bredd räknas, och
      siffran får en egen rad när rättens längsta ord inte får plats bredvid.
- [x] Intressentrouter: single. Security Architect stoppade ett första försök som gjorde
      "varav" till ett ofarligt ord överallt; det togs bort och provas nu i testerna.
- [x] Tester; granskning och PR återstår.

För Malin: önskemålet tappar inte längre fisken, allergifrågan föreslår rätt mat och långa
rättnamn krockar inte med siffran.
