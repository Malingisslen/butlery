# Plan (2026-12-24): nya konton får inte frågan om uppdaterade villkor (BUT-2680)

**Orsak.** Godkännandet vid kontoskapandet sparas som `termsAcceptedAt`/`termsVersion` på `users/{uid}`.
`needsConsentRenewal` läser bara `users/{uid}/consent/current`, som ingen kontoskapning skriver, och
svarar ja när det saknas. Alla nya konton berörs, inte bara gäster, vid varje start.

1. `FirebaseConsentRepository.fetchAcceptedTermsVersion`: läser versionen på eget konto, efter samma
   behörighetskontroll som samtycket. Null bara när posten saknar godkännande; ett läsfel kastas.
2. `ConsentService.needsConsentRenewal`: finns ett samtycke gäller versionsjämförelsen som förut. Saknas
   det ställs frågan om godkänd villkorsversion inte är `UserService.currentTermsVersion`. Går den inte
   att läsa väntar frågan till nästa start, som för samtycket.
3. `_initializeConsentRenewalCheck`: begär en bildruta efter `addPostFrameCallback`. Den extra läsningen
   gör att svaret ofta kommer när startskärmen står still, och då väntade frågan tills något rörde sig.
4. Tester: gällande villkor → ingen fråga; inget godkännande, tidsstämpel saknas eller äldre version →
   fråga; läsfel → ingen fråga; annans konto → nekas.

**Villkor (integritet, juridik, säkerhet).** Inget samtycke skrivs eller antas: analys, AI, utskick och
notiser är fortsatt av tills personen själv säger ja. Inga befintliga data skrivs om, inga regler eller
juridiska texter ändras. Kostnad: en läsning av det egna kontot per start, bara utan sparat samtycke.

**Kontroll.** Enhetstester, analyze, och webbappen mot emulator: ny gäst laddar om (ingen ruta), sedan
samma gäst med borttaget godkännande (ruta).

**För Malin.** Den som just godkänt villkoren slipper rutan "Vi har uppdaterat våra användarvillkor".
Den som saknar ett godkännande, eller godkände en äldre version, får den fortfarande.
