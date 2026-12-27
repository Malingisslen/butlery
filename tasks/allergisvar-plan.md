# Minnas ett ja på allergifrågan i veckans önskemål

Malins ja 27 dec 2026 ("Ja bygg så") på koordinatorns förslag samma dag. Inget ärende: Linear tar inte emot nya.

## Ändring
1. `lib/widgets/consent/own_allergen_offer.dart` (ny): efter "Ja, utan nötter" frågar appen
   "Lägg till nötter i dina allergier?". Ja sparar via `AllergenPreferencesViewModel`, samma väg som
   Allergener & kost, med frågan om samtycke först om inget samtycke finns.
2. `veckomeny_placement_flow.dart`: anropar den direkt efter ett ja.
3. Texter på svenska och engelska.

4. Efter granskning: `updateAllergenPreferences` nekar en sparning när listan på servern inte är den som
   ändringen byggde på (tidigare jämfördes bara samtycket). Annars kunde en telefon som varit öppen länge
   skriva över en allergi som lagts till på en annan enhet. Gäller även Allergener & kost.

## Villkor
- Texten säger att det bara gäller en själv. För ett barn eller en gäst räcker veckans önskemål, och
  den pekar på Mitt hushåll för ett barn. Inget sparas i någon annans namn.
- Nej, "Inte nu" på samtycket och en stängd ruta sparar inget och stoppar inte menyn.
- Ett nej sparas ingenstans. Nästa önskemål med samma ord ger båda frågorna igen.
- Efter "Inte nu" på samtycket erbjuds inget mer i samma omgång.
- Ingen fråga när allergenen redan finns i listan, när listan inte kunnat läsas, för kost, eller för
  kött, fläsk, nötkött och alkohol.
- Misslyckas sparningen säger en ruta det, så att ingen tror sig skyddad.
- Radering och delning med hushållet är oförändrade: samma lista, samma skrivväg.

## Kontroll
Widgettest genom den riktiga frågeslingan: ja med och utan samtycke, nej, "Inte nu", redan i listan,
olästa inställningar, misslyckad sparning, andra allergier i listan kvar, frågan kommer igen efter nej.

## Mätning av svaren
Byggs inte här. Förslag och policytext går till Malin för sig.

## Sammanfattning för Malin
Svarar man ja på "Menade du utan nötter?" frågar appen om nötter ska läggas till i ens egna allergier.
Då gäller det varje vecka. Gäller det någon annan svarar man nej, och veckan planeras ändå utan nötter.
