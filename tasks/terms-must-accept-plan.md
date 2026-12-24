# Höjda villkor måste godkännas för att fortsätta (BUT-2686, 2026-12-24)

Beslut: Malin 2026-12-24, kort "Får man välja "Senare" när villkoren har höjts?":
**"Nej, godkänn för att fortsätta"** ("Appen går inte att använda förrän man godkänt. Den
som inte vill kan logga ut eller radera sitt konto.").

## Skiss

```
            [loggan]
 Vi har uppdaterat våra användarvillkor

 Läs igenom villkoren. Du behöver
 godkänna dem för att fortsätta
 använda Butlery.

 Läs användarvillkoren
 [ Jag godkänner            ]
   Logga ut
   Radera konto permanent
```

## Bygge

1. `lib/app/auth/terms_gate.dart`: `TermsGate` i `MaterialApp.builder`. När den inloggade saknar
   de nya villkoren läggs sidan över hela appens navigator, som ligger kvar gömd. Länkar,
   notiser, delningar och urklipp öppnas därför under sidan och finns där efter ett ja.
   Egen navigator för sidan släpper bara igenom juridiska texter och inloggningen.
2. `TermsCheckpoint` runt huvudmenyn i `AuthWrapper` ber om kontrollen. Den ligger efter
   radering på väg, Googles villkorssida, e-postbekräftelse och introduktion, så ett nytt konto
   eller ett konto på väg att raderas inte får sidan. Gäller både start och ny inloggning.
3. `lib/widgets/consent/terms_renewal_page.dart` ersätter `TermsRenewalDialog`. Utloggning och
   radering går genom `AuthActionHandler`, samma väg som under Mer.
4. `startup_renewals.dart` frågar bara om samtycken; den rutan väntar under sidan.
5. Androids bakåtknapp backar inne i sidan, annars lämnar den appen, aldrig förbi sidan.
6. Rad L-24 i `docs/loften/inloggning.md`.

## Gränser

- Ingen sparad data skrivs om. Villkorens och policyns text ändras inte.
- Kan svaret inte läsas (t.ex. utan nät) öppnas appen, och frågan kommer vid nästa start.
- Ett ja sparas bara för den som fick frågan, även utan nät.

## Kontroll

Widgetprov för varje rad ovan med mutationsprov, kringliggande sviter, analyze, granskare,
prov i webbappen mot emulatorn: godkänna, läsa, logga ut, radera, länk under sidan, nytt konto.

## För Malin

När villkoren har ändrats möts man av en sida där man läser och godkänner dem. Man kommer inte
vidare utan att godkänna, men kan logga ut eller radera kontot. Nya konton ser aldrig sidan.
