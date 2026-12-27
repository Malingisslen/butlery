# BUT-2723: småfel från provet av 0.10.0

Routern: nivå `single`, Security Architect. Inga Firestore-regler, inget nytt i veckodokumentet
(en annan tråd äger dem just nu).

## Säkerhetsvillkor

- Åldersspärren är orörd: samma svar från servern krävs för att gå vidare, och ett nej från
  servern går samma väg som förut. Den nya utloggningen raderar aldrig kontot.
- En gäst får inte erbjudandet: utloggning överger gästkontot.
- Sökningen visar ingen fler än förut och läser inte fler profiler. Felet säger inte om adressen finns.
- "Hur gick veckan" skriver samma sak till Firestore som förut. Det nya minnet ligger på telefonen,
  utan person, och rensas vid utloggning.

## Delar

- [ ] (1) Nyheter: raden om webbsökning syns inte där webbsökning inte finns. (lead)
- [ ] (2) Hem läser om när en vecka sparats, via strömmarna i `WeeklyMenuPlanService`. (lead)
- [ ] (3) Meny: raden med den sparade veckan nås också i en hushållsvecka som har rätter. (lead)
- [ ] (4) `WhatsNewService._parse` klarar "0.10.0-staging". (lead)
- [ ] (5) Tunna linjer i de vallistor som saknar dem. (lead)
- [x] (6) Vänsökningen: hittades ingen och någon del av sökningen inte fick svar (nekad, eller svar
  bara ur telefonens minne) visas "Sökningen är inte tillgänglig just nu". En halvskriven adress
  räknas inte som fel. `firebase_user_repository.dart`.
- [x] (7) Introduktionen: efter ett fel i åldersfrågan eller avslutet finns "Logga ut" uppe till
  höger tills man lämnar steget. `onboarding_view.dart`.
- [x] (8) Bandet säger att varor drogs av bara när det stämmer, annars "Förra veckans middagar är
  avstämda"; Ångra finns kvar. `week_review_service.dart`, `week_review_store.dart`,
  `week_review_band.dart`, `hem_week_review.dart`.

## Kontroll

- Testerna för varje del, en gång. Ändrade vyer jämförs med sina rader i `docs/loften/`.
- `node tools/check_loften.mjs` och `bash tools/check_before_push.sh` före push.

## För Malin

Åtta småfel från provet rättas. Går vänsökningen inte att nå säger appen det, i stället för att
påstå att ingen matchade. Fastnar ett nytt konto på födelseåret går det att logga ut. Drogs inga
varor av säger Hem inte att de gjorde det. Dessutom: Hem uppdateras när en vecka sparas, den
sparade veckan går att nå i en hushållsvecka, nyheterna stämmer med vad appen kan och listorna att
välja ur får sina tunna linjer.
