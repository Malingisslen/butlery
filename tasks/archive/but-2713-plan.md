# BUT-2713: veckan visar att en rätt har fler än ett val

Beställt av koordinatorn 2026-12-26 (inte Malins beslut).

## Fel
- Har en rätt flera rader med val ("smör eller margarin", "grädde eller havregrädde") visar veckans lista
  och kalendern bara det första, så det ser ut som om det räcker. Det andra kan gälla en allergi.
- En måltid där alla rätter togs med efter byte blir en tom rubrik i en sparad eller delad meny.

## Ändring
- [x] `EntryChoiceNote.more`: antalet andra val som receptet säger åt den som lagar att följa
      (`EntryChoices.picksToCook`), även ett som ingen hemma förklarar. Det räknas bara, utan namn.
- [x] Veckans lista: "Margarin i stället för smör · +1" (befintlig text `adaptListMore`).
- [x] Kalendern: "+1" står utanför texten som kan klippas. Skärmläsaren säger "ett val till".
- [x] `_menuWithout` släpper måltider som blir tomma, och `saveMenuWithNameAndComment` gör det en
      gång till sedan delade och inbjudna rätter tagits bort.
- [x] Kalenderns rad får en tryckåtgärd för skärmläsare (granskningsfynd).
- [x] Löftesraden och tester.

Ingen ny läsning, inget nytt sparat. Allergidomarna ändras inte.

## Kontroll
analyze, berörda tester, mutationsprov, `check_loften`, prov i appen, tre grindagenter.

## För Malin
Kräver en rätt två val, till exempel margarin och havregrädde, så står det nu "+1" efter det första i
veckan. Alla valen står på receptet och på inköpslistan, precis som förut.
