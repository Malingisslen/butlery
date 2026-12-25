# BUT-2484: tre fel från provet i hela appen (25 dec)

- [x] `recipe_web_search_viewmodel.dart`: kortets antal räknar inte rubriker (rader som
      `LineRoles` läser som rubrik, och poster som sidan själv visar som rubrik).
- [x] `recipe_text_normalizer.dart`: hela mängden tas bort även när den är skriven "½", "2½",
      "2 1/2" eller "1-2", så att samma ingrediens räknas lika i dubblettfrågan.
      `leadingNumbersRe` rörs inte: betygens gemensamma nycklar bygger på den.
- [x] `duplicate_merge_rows.dart`: etikettspalten rymmer "Ingredienser" och följer textstorleken.
- [x] FO-67: provat i hela appen, iPhone kvar.

Rörs inte: "Kladdkaka" som rad i receptet. En rubrik lämnar listan bara när en rad under den är
samma livsmedel (BUT-2621, allergiregeln).

Kontroll: tester som är röda på main, analyze, granskning enligt grindarna.

## På svenska
Kortet i sökningen säger rätt antal ingredienser, samma recept får rätt likhet i dubblettfrågan
och "Ingredienser" bryts inte mitt i ordet.
