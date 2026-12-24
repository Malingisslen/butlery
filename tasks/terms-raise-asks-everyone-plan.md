# Alla får frågan när villkoren höjs (BUT-2681)

Startar från main när PR 1958 (BUT-2680) är inne.

## Fel

1. Finns `users/{uid}/consent/current` jämförs bara samtyckesversionen. En höjd
   `UserService.currentTermsVersion` når därför inte den personen.
2. Inget svar i rutan skriver `termsAcceptedAt`/`termsVersion`. Den som får frågan får den
   igen vid nästa start, hur hen än svarar.

## Bygge

Villkor och samtycken blir två frågor, eftersom de sparas på var sitt ställe och ett ja till
villkoren inte får räknas som ett ja till ett samtycke.

- `ConsentService`: `needsTermsAcceptance()` läser det sparade godkännandet och jämför med den
  gällande versionen, oavsett samtyckespost. En läsning som misslyckas ger ingen fråga; den
  väntar till nästa start. `needsConsentRenewal()` gäller bara samtyckesposten: utan post finns
  inget att förnya.
- `FirebaseConsentRepository` får ingen ny skrivning. Svaret sparas med den befintliga
  `UserRepository.recordTermsAcceptance` (egen användare, serverns tid). Ett fel visas i rutan
  och ingenting räknas som godkänt.
- Ny ruta `TermsRenewalDialog` med samma `ButleryDialog` som i dag: en länk till villkoren,
  "Senare" och "Jag godkänner".
- `butlery_app.dart`: villkorsfrågan först, sedan samtyckesfrågan om även den gäller. Inloggad
  person kontrolleras igen före varje ruta och svaret sparas bara för den som fick frågan.

```
┌──────────────────────────────────┐
│ Vi har uppdaterat våra villkor   │
│ Läs igenom de nya villkoren …    │
│ Läs användarvillkoren            │
│ (fel: Det gick inte att spara)   │
│            [Senare][Jag godkänner]│
└──────────────────────────────────┘
```

Ingen sparad data skrivs om. Villkors- och policytext ändras inte. "Senare" står kvar om inte
Malin väljer annat på kortet.

## Krav att visa

- Samtyckespost med gällande version och äldre villkorsversion: frågan kommer (rött före).
- "Jag godkänner" sparar den gällande versionen, och nästa start frågar inte (rött före).
- "Jag godkänner" ändrar inget samtycke. "Senare" skriver ingenting.
- Gällande godkännande: ingen fråga. Misslyckad läsning: ingen fråga, inget sparat.
- Misslyckad sparning: rutan står kvar med felet.
- Kontobyte medan rutan är öppen: inget godkännande sparas på det nya kontot.
- Prov i webbappen mot emulatorn, med samtyckespost och äldre villkorsversion.

## Sammanfattning för Malin

Nästa gång villkoren höjs får alla frågan, även de som redan sparat samtycken. Ett ja sparas,
så frågan kommer en gång. Ja till villkoren slår inte på något samtycke.
