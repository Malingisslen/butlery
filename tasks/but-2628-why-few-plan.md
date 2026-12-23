# BUT-2628 säg varför få rätter passar

## Fel
När veckans önskemål, allergierna eller veckans egna rätter lämnar få kandidater säger appen inget om orsaken:
- "Byt mot" visar en rubrik utan rader under.
- "Fyll i resten" och "Få förslag" säger att färre hittades, aldrig varför. I Kalender syns det bara i kvittot.
- Önskemålet står kvar i fältet efter ett förslag. Nästa tryck på knappen läser samma text som en ändring och
  svarar "Skriv en ändring i taget" i stället för att fylla veckan.

## Ändring
1. `lib/services/menu/dish_shortfall.dart` (ny, ren): räknar per måltid hur många recept som föll bort på
   allergier och kost, på önskemålet och för att de redan finns i veckan, i den ordningen, varje recept en gång.
   Finns det ändå rätter kvar som passar har bristen en annan orsak, och då sägs inget om varför.
2. `menu_pool_models.dart`, `menu_generator.dart`, `strict_safe_pool.dart`: poolen talar om vilka egna recept den tog bort.
3. `meal_actions.dart` + `dish_sheet.dart`: under "Byt mot" en rad när färre än tre rätter visas.
4. `menu_viewmodel.dart`: ett förslag med för få eller inga rätter bär orsaken; `veckomeny_notices.dart` (Lista) och
   kvittona i Kalender (`veckomeny_placement_flow.dart`, `veckomeny_rewind_flow.dart`) skriver ut den.
5. `veckomeny_wish_flow.dart`: text som är oförändrad sedan förslaget är ett önskemål, inte en ändring.
6. `lib/widgets/menu/dish_shortfall_text.dart` (ny): meningen, på svenska och engelska.

```
Byt mot
 [bild] Linsgryta            25 min
 Varför inte fler? 15 passar inte säkert allergier och kost, 6 följer inte
 önskemålet och 2 finns redan i veckan.
 Sök bland alla recept
```

## Villkor (router: tier single, produkt + säkerhet)
- Säkerhet: inget filter ändras. Samma rätter föreslås som förut; bara räkningen är ny.
- Säkerhet: raden nämner aldrig vilken allergi eller vems, och inga antal skickas till analys (BUT-2569).
- Produkt: en orsak skrivs bara när den är räknad, aldrig en gissning.
- Produkt: ett fel vid läsning av poolen säger inte att recept saknas.
- Kostnad: inga nya läsningar.

## Test
Räkningen (ordning, en gång per recept, kvar som passar ger ingen orsak), meningen på svenska, arket med 0, 1 och 3
förslag och vid läsfel, förslag med för få och inga rätter, och oförändrad text i fältet på en halvfull och en full vecka.

## Till Malin
När appen har få rätter att föreslå står det varför: hur många som stoppas av allergier och kost, hur många som inte
följer önskemålet och hur många som redan finns i veckan. Och "Fyll i resten" fastnar inte längre på att önskemålet
står kvar i fältet.
