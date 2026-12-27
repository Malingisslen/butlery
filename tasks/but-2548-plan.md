# BUT-2732: tre kända fel i inköpslistan för två veckor

Följer på BUT-2548 del 1 (PR 2088). Inget i appen skickar två veckor än (steg B3b).
Regel för alla tre: köp aldrig för lite, dubbelt är det mindre felet.
Allergier, schema och `firestore.rules` rörs inte.
Intressentroutern på de tre tjänstefilerna: tier single (Software Architect, Product Manager), inga högriskträffar.

## Ändringar

1. **Bock mellan skrivningarna.** `menu_shopping_list_writer.dart`, ny `other_week_lists.dart`
   - Skrivningen som tömmer den andra listan läser dess rader. Har en rad bockats eller ändrats för hand sedan
     den första skrivningen räknades, görs den första om en gång med den raden medräknad.
   - Annars ingen extra skrivning. Går omräkningen fel står maten på båda listorna till nästa synk, som i dag.
   - Omvänt: en rad som räknades som bockad och har bockats ur tas inte bort från den andra listan, annars
     står maten på ingen av dem.
   - Ångra-kvittot blir båda skrivningarna räknade ihop (`WeekListFollowNotice.merge`).
2. **"Slå samman dubbletter" av.** `week_buckets.dart`, `week_list_reconciler.dart`, `fresh_row_split.dart`
   - `SettledRow` bär rätterna i stället för bara receptens id.
   - En bockad rätt svarar för samma recept, vecka, dag, måltid och mängd. Finns den rätten inte kvar i menyn
     (flyttad eller ändrad) svarar den för samma recept om den köptes till minst lika mycket.
3. **Ordningen över veckor.** `fresh_row_split.dart`, `shopping_list_content.dart`
   - Samma vara ordnas på vecka och sedan köp. En rad utan vecka på egen lista räknas till listans vecka.

## Prov

- [x] Ett prov per fel som är rött före rättningen: `menu_shopping_list_writer_two_weeks_test.dart` (1 och 2),
  `fresh_row_split_test.dart` (3), och listvyn i `shopping_household_list_test.dart` (3).
- [x] `flutter analyze` på ändrade filer, `node tools/check_loften.mjs`.
- [x] Löftesraderna V-243 och V-262, avvikelsefilerna.

## Hittat men inte rättat

Nås i dag, med en vecka och "Slå samman dubbletter" av, på veckans egen lista. Mätt med tillfälligt prov 2026-12-26.
- Samma recept på två dagar med olika mängd: bocka 100 g av 300 + 100 g kyckling och nästa synk skriver ned den obockade
  raden till 100 g (`WeekListReconciler._duplicateRank` jämför bara recept).
- Två rätter med 300 g var: det köpta till tisdagen läggs i skafferiet, skafferiet drar av måndagens rad och bocken svarar
  för tisdagens. Inget kvar att köpa, 300 g för lite.

## För Malin

Inget syns i appen än. När två veckor kan skickas till samma lista ska den inte köpa för lite: en vara som
bockas av medan listorna skrivs hamnar inte på båda, och en bockad rätt räknas bara för sin egen dag. Det som
ska köpas först står först, även över två veckor.

Ärenden för de två äldre felen: BUT-2734 och BUT-2735.
