# BUT-2727: vägen ut ur introduktionen, kortkommandon och dubbeltryck

## Vad koden gör i dag

1. **En gäst når sällan introduktionen, men kan göra det.** Gäststarten ("Prova utan konto") ställer frågan om födelseår
   innan något konto finns, och gästens profil skapas med introduktionen avklarad (`NewProfileDefaults`). Introduktionen
   visas för en gäst bara om `users/{uid}/settings` saknas eller saknar fältet `hasCompletedOnboarding`
   (`FirebaseUserRepository.fetchProfile`), eller inte gick att läsa. Gästen kan då redan ha recept, veckor, listor och
   allergier. Appen vet inte om hen har det, så den får inte utgå från att kontot är tomt.
2. **Utloggning som gäst går inte att ångra.** Det finns inget att logga in med igen. Den vanliga vägen i Mer frågar först och
   låter servern radera gästen (`GuestErasure`). Svarar servern inte är gästen kvar som inloggad, och anropet får ta nio
   minuter. När servern redan är tyst i åldersfrågan är den vägen alltså ingen väg ut.
3. **Gäststarten** tar själv bort gästen när ålderskontrollen fallerar, och loggar ut om raderingen inte gick. Men den
   väntar på samma nio minuter, bakom en väntesida utan knappar.
4. **Kortkommandona** (`app_actions.dart`) gäller hela appen: Ctrl/Cmd+K öppnar sökningen ovanpå introduktionen, villkoren för
   Google/Apple, e-postbekräftelsen och inloggningen. Ctrl/Cmd+1–4 stänger det som ligger ovanpå och byter flik i det tysta.
   Esc och backsteg gör detsamma som Androids tillbaka och hindras av samma spärr. Ctrl/Cmd+Enter kör bara fältkontrollen.
   Sidan för höjda villkor (`TermsGate`) ligger utanför kortkommandona.
5. **Nästa**: knappen stängs först när skärmen ritas om. Två tryck i samma bildruta startar två ålderskontroller, och båda går
   ett steg framåt. Ett andra tryck medan sidan glider hoppar också över ett steg.

## Routern

`stakeholder_router.py` på filerna nedan ger `full-panel`, med `account_deletion_service.dart` som högriskfil. Panelen har inte
kallats in som egna agenter; villkoren nedan är planförfattarens läsning av varje roll.

- **Dataskydd, juridik, säkerhet:** inget raderas och ingen loggas ut före ett tydligt ja. Servern raderar när den svarar. När
  den inte svarar sägs det, med att raderingen då sker efter 30 dagar utan användning (`GUEST_INACTIVE_DAYS`, står redan i
  policyn 3.4). Raderingen i Mer, för gäster och konton, är orörd. Åldersspärren är orörd.
- **Arkitektur:** en plats avgör om kortkommandona gäller, och utan huvudmenyn gäller de inte. En ny spärrsida behöver inte komma ihåg något.
- **UX-text, språk, tillgänglighet:** befintliga texter återanvänds. En ny text på svenska och engelska.
- **Kostnad:** inga nya läsningar eller skrivningar.
- **Produkt:** ingen fråga för en användare med konto ändras.

## Ändringar

1. `onboarding_view.dart`: "Logga ut" visas även för gäst när steget har fastnat. `AuthActionHandler.handleSignOutWithGuard` tar
   gästen genom samma fråga som i Mer ("Ditt gästkonto och allt du sparat raderas", "Det går inte att ångra"). Raderar servern
   är det klart. Annars kommer en andra fråga, ny text `guestLogoutAnywayBody`, och först efter ett ja loggas gästen ut.
   Avbryt på någon av frågorna lämnar gästen inloggad på steget.
2. `account_deletion_service.dart`: `deleteUserAccount` får en valfri `timeout`; nio minuter gäller som förut när ingen anges. Tiden
   sätts på själva anropet, så att ett sent svar inte loggar ut nästa person på telefonen. 30 sekunder på introduktionen
   (`guest_erasure.dart`) och vid gäststarten (`core_module.dart`).
3. `app_actions.dart` och `layout_scaffolds.dart`: sökningen och flikbytet är avstängda när huvudmenyn inte finns.
4. `onboarding_view.dart`: ett tryck på Nästa i taget, tills steget är bytt. Med minskad rörelse byts steget med ett hopp, eftersom
   Flutter inte tillåter en glidning på noll millisekunder i testläge och spärren annars inte gick att pröva där. Tillbaka gör
   likadant.
5. `auth_wrapper.dart`: sidan där profilen inte kunde laddas visar "Logga ut" även för gäst, med samma två frågor. Hinner
   profilen laddas medan frågan står uppe raderas inget. Att gästen saknade knappen var ett val i koden, inget beslut av Malin
   (tillägg 2026-12-26, samma kort).

## Tester (ska falla utan ändringen)

- `onboarding_sign_out_test.dart`: gästen frågas; Avbryt raderar inget; servern raderar; servern svarar inte, andra frågan, ja
  och nej.
- `account_deletion_service_test.dart`: tiden når anropet, och nio minuter gäller annars.
- `test/widget/core/keyboard/gate_screens_shortcuts_test.dart`: introduktionen, Google/Apple-villkoren, e-postbekräftelsen, och
  huvudmenyn som kontroll.
- `onboarding_double_next_test.dart`: två tryck i samma bildruta, och ett medan sidan glider.
- `test/widget/app/auth_wrapper_guest_test.dart`: profilsidan. Avbryt, ja, andra frågan, misslyckad utloggning, och att profilen
  laddas medan frågan står uppe. Ersätter testet som höll fast att gästen inte fick knappen.
- `onboarding_back_test.dart`: Tillbaka med minskad rörelse.
- Raden i `core_module.dart` har inget eget test.

## Utanför

- Databasregler och serverfunktioner rörs inte.
- Webbsidan med policyn publiceras inte här. Det görs för hand med arbetsflödet "Deploy Hosting (legal pages)".

## Sammanfattning för Malin

- En gäst som fastnar på frågan om födelseår, eller vars profil inte går att ladda, kan nu logga ut. Appen frågar först och säger att allt gästen sparat försvinner.
- Går det inte att radera gästkontot just då säger appen det och frågar en gång till. Kontot raderas i så fall av sig självt efter
  30 dagar utan användning.
- Kortkommandon på dator kan inte längre öppna sökningen eller byta flik förrän man är inne i appen.
- Två snabba tryck på Nästa hoppar inte längre över välkomstsidan.
- Ingen sparad data flyttas eller ändras. Ändringen är lätt att ta tillbaka.

## Efter panelen (en granskare som läste alla roller, inte separata blinda kritiker)
- Andra frågan säger nu att vi inte fick någon bekräftelse från servern, att raderingen ändå kan gå igenom och att osparat
  kan vara borta. "Ingen bekräftelse" stämmer både när servern inte svarar och när den säger nej.
- Malin svarade på beslutskortet 2026-12-26: "Ja, radera efter 30 dagar". En gäst får alltså logga ut även när servern inte
  bekräftar raderingen. Policyn 1.88 (3.4 och lagringstabellen, svenska och engelska) säger det, med test. Beslutet står
  som L-25 i `docs/loften/inloggning.md` och i båda listorna över godkända avsteg.
- Malin har godkänt beteendet, men inte sett policyns nya meningar.
