# BUT-2726: ålderssteget ska inte gå att svepa förbi

Introduktionen är en `PageView` utan egen rullspärr. Provat på den riktiga vyn i
`test/widget/views/onboarding/onboarding_age_gate_bypass_test.dart`: ett svep, webbens piltangenter
(som rullningsanrop), ett mushjul i sidled och skärmläsarens rullning lämnar steg 0 utan att
`verifyAgeGate()` körs. `setPage` sparar då också ålderssteget som klart, så nästa start hoppar
över det, och `completeOnboarding()` prövar ingen ålder när inget år är valt.

## Bedömningar
1. **Bara ålderssteget låses.** `physics` är `NeverScrollableScrollPhysics` när
   `viewModel.isAgeGatePage`, annars som i dag. Svep mellan de senare stegen och tillbaka till
   åldern fungerar som förut. Alternativet är att låsa svep i hela introduktionen: enklare regel,
   men svep bakåt försvinner, och det har Malin inte bestämt.
2. **Ingen extra spärr i återupptagning eller avslut.** När steget bara lämnas med Nästa efter
   serverns ja sparas det bara som klart då. Ett konto som redan svepte förbi i en äldre version
   släpps fortfarande förbi. Alternativet är att börja om på ålderssteget när profilen saknar
   födelseår: en produktionsfil till (`auth_wrapper.dart`), och en gammal lokal kopia av profilen
   kan då fråga någon som redan svarat.
3. **Ctrl/Cmd+K rörs inte.** Kortkommandot öppnar ingredienssökningen ovanpå introduktionen, även på
   ålderssteget. Introduktionen ligger kvar under och blir inte klar. Annan orsak och annan fil
   (`app_actions.dart`), så det blir ett eget ärende.
4. **Svagaste punkten:** en app-version från före ändringen kan fortfarande svepas förbi, och servern
   hindrar inte ett konto utan åldersgodkännande från att använda sina egna recept, listor och veckor.

## Ändringar
- `lib/views/onboarding/onboarding_view.dart`: `physics` på `PageView`, med en rad om varför.
- `test/widget/views/onboarding/onboarding_age_gate_bypass_test.dart`: ny, vakten.
- `docs/loften/inloggning.md`: beviset på L-06.
- Orört: databasregler, serverfunktioner, veckans dokument, vymodellen.

## Villkor (routern: nivå "single", Product Manager)
- Ålderssteget lämnas bara med Nästa, efter att servern sagt ja.
- Tillbaka-knappen, Androids tillbaka och svep bakåt fungerar som i dag.
- Inget nytt läses eller skrivs i databasen.

## Verifiering
- `flutter test` på testerna för introduktionen: `test/widget/views/onboarding/`,
  `onboarding_age_gate_page_test.dart`, `onboarding_allergen_page_test.dart`,
  `onboarding_landscape_overflow_test.dart`, `test/views/onboarding_journey_test.dart`,
  `onboarding_viewmodel_test.dart`, `onboarding_progress_service_test.dart`.
- `flutter analyze` på de ändrade filerna.
- `node tools/check_loften.mjs`.
- Ett svep i appen på en telefon eller i en mobil webbläsare innan testgruppen bjuds in.

## What this means in plain language
- I dag kan man svepa förbi frågan om födelseår utan att åldern kontrolleras. Det är ett riktigt fel.
- Efter ändringen kommer man bara vidare med Nästa, när kontrollen har sagt ja.
- Resten av introduktionen fungerar som förut. Du kan fortfarande svepa och gå tillbaka.
- Ett konto som redan har svept förbi får inte frågan igen. Testgruppen behöver den nya versionen.
- Risken är liten och ändringen är lätt att ta tillbaka. Ingen sparad data rörs.
