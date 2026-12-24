# Plan (2026-12-24): besked när en butik inte sparas, notisval mellan enheter (uppföljning till BUT-2664)

Beställt av koordinatorn på Malins "fortsätt jobba under natten". Router: single (Security Architect,
Software Architect, Performance Engineer).

## Fel
1. **Butiker.** `_saveStores` loggar ett misslyckat sparande och går vidare: butiken syns, men är
   borta nästa gång. Utan nät väntar sparandet på servern och butiksrutan stängs aldrig.
2. **Notisval.** Sidan sparar alla val på en gång. Är sidans kopia gammal (läst utan nät, eller öppen
   sedan länge) skrivs ett nyare val från en annan enhet över.

## Ändringar
1. Modulen svarar om sparandet gick bra och går annars tillbaka till det som var sparat.
   Ny butik, val av butik, borttagning och ordning säger till. Utan nät räknas ändringen som köad
   efter 2 sekunder (Firestore skickar den när nätet är tillbaka). Ny butik och valet av den blir en skrivning.
2. Sidan skickar med vad den utgick från, och bara skillnaden skrivs. Tysta timmars start och slut
   skrivs ihop. Finns inget sparat dokument skrivs allt, eftersom en saknad kategori läses som avslagen.
3. Mätningen av raderade konton räknar även filer i Storage (bara läsning) och hoppar över kodord.

## Villkor
- Inga regler, index eller fält ändras. En extra dokumentläsning per ändrat notisval.
- Ett kontobyte under ett sparande lägger aldrig tillbaka förra kontots data.

## Verifiering
Rött test först per fel, tester för ändrade filer, analyze, granskarna. Mätningen körs efter merge.

## Kort för Malin
Kan en butik inte sparas får man veta det, och listan visar bara det som verkligen är sparat.
Ändrar man ett notisval på en telefon ligger de val man gjort på en annan telefon kvar.
