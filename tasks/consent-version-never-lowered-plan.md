# En äldre app skriver inte över ett nyare samtycke (BUT-2684)

## Fel

1. `UserConsent.needsRenewal` frågar så fort versionerna skiljer sig. En app som är äldre än
   det sparade samtycket frågar därför igen, och svaret sparar den äldre versionen.
2. Varje sparning på Samtycken och "ta tillbaka alla" stämplar också appens egen version.
3. Ett ja till villkoren som gavs utan nät läses som saknat tills det skickats, så frågan kan
   komma igen efter en omstart utan nät.

## Bygge

- `needsRenewal`: fråga bara när det sparade är äldre än appens version. En version som är tom
  eller inte går att läsa räknas som 0 och ger frågan.
- `acceptVersion` (transaktion): sparar den nyare av den sparade versionen och appens.
- `ConsentService.saveConsent`: läser posten på nytt i stället för sessionens kopia och sparar den
  nyare av de två versionerna. Går den inte att läsa sparas ingenting, som i dag.
- `withdrawOptionalPurposes`: rör inte versionen alls. Att ta tillbaka är inget ja till en nyare
  text, och det ska fungera utan att något kan läsas.
- `fetchAcceptedTermsVersion`: läser med `ServerTimestampBehavior.estimate`, så ett ja som väntar
  på att skickas räknas. Nekar servern det sedan kommer frågan tillbaka.

- `FirebaseConsentRepository.saveConsent` skriver med merge, så svaret på ett ändamål som bara en
  nyare app känner till står kvar. "Ta tillbaka alla" tömmer även det.
- Loggraden för varje ändring bär även versionen vars text visades.
- Förnyelsefrågan skriver inte längre ut datumet för det gamla jaet: `updatedAt` flyttas av varje
  ändring, så datumet kunde vara dagen då samtycket togs tillbaka.

Inget sparat samtycke skrivs om, inga regler, ingen serverfunktion, ingen policytext.

Följd: den som tar tillbaka allt medan hen har ett äldre samtycke får förnyelsefrågan efter en
höjning, vid varje start tills hen svarar. I dag tystas den av att tillbakatagandet stämplar versionen.

Kvar: hinner en annan telefon godkänna en nyare version mellan läsningen och sparningen på
Samtycken vinner den äldre versionen. Då kommer frågan en gång till; inget samtycke uppstår.

## Krav att visa (rött före)

- Sparat 99.0.0, app 1.1.0: ingen fråga. Sparat 1.0.0, tomt eller skräp: fråga.
- Godkänn, spara och ta tillbaka i en äldre app lämnar 99.0.0 kvar.
- Sparning efter en ändring på en annan enhet utgår från det servern har.
- Villkorsläsningen begär uppskattad tid. Ett saknat godkännande ger fortfarande frågan.

## Sammanfattning för Malin

Har du godkänt samtycken i en ny app på en telefon slipper du frågan i en äldre app på en annan,
och den äldre appen kan inte backa det du godkänt. Den som saknar ett giltigt samtycke får frågan
som förut.
