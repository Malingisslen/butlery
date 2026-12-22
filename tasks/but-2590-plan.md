# BUT-2590: lösenordskontroll på ett obekräftat konto

Malin 2026-12-21 (kort): "Släpp igenom den som redan är inloggad".

## Orsak
`reauthenticateWithCredential` är för Firebase en vanlig lösenordsinloggning och kör
`beforeSignInAllowlist`. Den nekar varje obekräftad inloggning när kontot är äldre än två minuter
och händelsen säger inte om personen redan är inloggad. Därför stoppas byta e-post, byta lösenord
och radera konto. Staging-loggen från telefonprovet: `refused_unverified`.

## Lösning
En inloggad app hämtar ett kort engångspass precis före lösenordskontrollen. Spärren förbrukar passet.

1. `functions/src/account/sign-in-pass.ts` (ny): callable `issueSignInPass`.
   - Kräver App Check, inloggning med leverantören `password`, att kontot inte är avstängt och att
     sessionen inte är återkallad (`auth_time` >= `tokensValidAfterTime`).
   - Redan bekräftat konto: svarar utan att skriva.
   - Gränser: 10 per timme, 30 per dygn. Nyckeln heter `issueSignInPass` och får aldrig heta
     `signInPass`, som är passets eget dokument. Kontot läses före all skrivning.
   - Skriver `system_rate_limits/{uid}_signInPass` = `{expiresAt, updatedAt}`, giltigt 60 s.
     Samlingen är redan serverns egen, raderas med kontot (prefixet `{uid}_`), är undantagen i
     exporten (BUT-2138) och städas på `updatedAt`. Ingen ny samling, inga ändrade regler.
2. `functions/src/account/signup-allowlist.ts`: obekräftad inloggning efter fönstret, spärren på:
   `consumeSignInPass(uid)` i en transaktion (läs, ta bort, giltigt om `expiresAt` > nu).
   Giltigt: släpp och logga `allowed_pass`. Saknas, för gammalt eller läsfel: neka som i dag.
   Bara för lösenordsinloggning (leverantören i händelsen), högst två transaktionsförsök så att
   spärrens tidsgräns hålls.
   Ångra radering: ett konto med raderingsspärrens markör (`DELETION_CLAIM`) släpps igenom, annars
   kan den som raderat ett obekräftat konto aldrig logga in och ångra (kort till Malin 2026-12-21).
3. Appen: `requestSignInPass` anropas av `FirebaseAuthRepository.reauthenticateWithPassword`, bara när
   kontot är obekräftat. Ett fel där loggas och lösenordskontrollen görs ändå, spärren avgör. Högst 10 s väntan.
   Loggraden i `FirebaseAuthRepository` som skriver ut e-posten rättas.
4. Text när lösenordskontrollen ändå nekas av spärren: försök igen senare (sv + en, egen flagga för omkontroll), i stället
   för "bekräfta din e-post", som är fel råd för den som skrev fel adress.
5. `functions/scripts/staging-journeys.js`: resa `unverified-reauth` mot den driftsatta spärren.

## Acceptanskrav
- Utan pass nekas en obekräftad inloggning precis som förut.
- Ett pass gäller ett uid, en gång, i 60 s. Lösenordet krävs fortfarande.
- Ett läsfel öppnar aldrig spärren.
- Bekräftade konton får inget extra anrop. Inget uid eller e-post i loggar.
- Kontoraderingens kod rörs inte.
- ADR-0034 och de två avvikelsefilerna får daterade tillägg; löftesrad i `docs/loften/inloggning.md`.

## Panelens villkor
Passet gäller kontot, inte sessionen: den som kan lösenordet kan använda det under 60 s, och en
levande obekräftad session kan släppa in fler enheter. Ägaren avslutar det med Glömt lösenord.
Skrivs in i ADR-0034 och avvikelserna. Ett pass som skrivs medan kontot raderas, eller aldrig
används, ligger kvar tills städningen efter 90 dagar (två tidsstämplar).
Registreras i: index.ts, app-check-enforcement, rate-limiter-daily-cap, package.json, workflow-map.

## Verifiering
Enhetstester (callable, spärr, app), transaktionen mot Firestore-emulatorn, analyze, granskare.
Efter merge: stagingresan. Därefter Malins klick för produktion.
Ordning i produktion: funktionerna före nästa appversion. Omvänd ordning ger dagens beteende.

## I klartext
Den som skrev fel e-postadress när kontot skapades kan rätta den, byta lösenord eller radera
kontot med sitt lösenord. Utomstående stoppas som i dag.
