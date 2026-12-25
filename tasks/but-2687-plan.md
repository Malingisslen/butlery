# BUT-2687: tom vy efter första inköpslistan

Orsak: `createPersonalList` lägger in listan men öppnar den inte. Vyns tomläge är
`activeList == null`, och bara starten (`_restoreActiveList`) valde en lista.
Samma lucka: delad lista som skapas eller kommer via strömmen när inget är öppet.

Ändring: `ShoppingListManagementModule.openListIfNoneOpen`, anropad efter de två
skapandena och från strömmen i `UnifiedShoppingService`. En redan öppen lista byts aldrig.

Test: modulen (skapa öppnar, byter inte), tjänsten (ny gäst, strömmen).
Verifiering: testerna, sedan appen mot emulatorn som ny gäst.

## Till Malin
En ny användare ser sin första inköpslista direkt. Inget annat ändras.
