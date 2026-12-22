# Plan: notiser och kontobyte på samma telefon (BUT-2644, BUT-2645, BUT-2646)

Källa: Linear BUT-2644/2645/2646 och uppdraget i tråden 2026-12-22. Läget avläst i koden på main `c52ae1b`.

## Vad som är fel (läst i koden)

1. **Inkorgen (2644).** `NotificationService.sendImmediateNotification` skriver raden i
   `notification_history` med avsändarens uid. Mottagaren får ingen rad. Raden saknar titel och text.
   Avsändarens app läser dessutom mottagarens inställningar, reglerna nekar, och standardvärdena gäller i stället:
   mottagarens avstängda kategorier har alltså ingen verkan på notiser från andra.
2. **Kommentarer.** Den enda levande batchade notisen (`recipeComment`) går via `notification_batches`. Första <!-- claim-lint:ok plan text describing the code before the change -->
   `update()` på ett dokument som inte finns nekas av reglerna (ingen `userId` i det), koden väntar sig `not-found`, så
   inget sparas. Hade det sparats hade notisen gått till avsändaren (`batch.userId`). Bevisas i emulatorn först.
3. **Push efter utloggning (2646).** Vid vanlig utloggning med nät raderas telefonens token hos Google före
   utloggningen, så förra kontots notiser ska sluta. Felet i loggen kommer av att `markDeviceInactive` körs även när
   ingen rad finns. Verkliga luckor: (a) utan nät misslyckas raderingen, raden står kvar som aktiv, och nästa konto ärver
   samma token; säger det kontot nej till push raderas den aldrig; (b) utan nät saknar skrivningarna tidsgräns;
   (c) `onTokenRefresh` lyssnar kvar medan token raderas och kan skriva en ny aktiv rad; (d) redan visade notiser
   ligger kvar i telefonens notisfält.
4. **Sparat på telefonen utan konto (2645).** Sökhistorik, receptlistans filter (allergener, kost, egna taggar,
   favoriter, tid, måltid, betyg), scrollläge, valen vid sammanslagning av inköpslista, säkerhetsnotisen om utloggade
   enheter och två välkomstbanderoller.

## Beslut som redan finns och styr

- Appens egen text (`notifCategoriesFootnote`): "Avstängda kategorier syns fortfarande i notisinkorgen – de skickas
  bara inte som push." Alltså: raden skrivs oavsett kategori, huvudreglage, tysta timmar, dagstak och saknad token.
- PQ-12 = A: ofärdiga utkast får ligga kvar vid automatisk utloggning, bara för samma person.
- BUT-1450/BUT-1957: motpartens id och namn i notisrader exporteras. BUT-2616/2623: `mayNotify` avgör vem som får skicka.
- Inga användare före testgruppen: ingen flytt av gamla rader, ingen notis om ändringen.

## Del A – telefonen (2645, 2646), bara appen

A1. Varje personligt värde sparas under en nyckel med kontots uid (`<nyckel>_<uid>`): sökhistoriken, de sju filterlistorna,
    favoriter, scrolläge, `menu_shopping_last_options` och de två banderollerna. Uid läses ur `PermissionService.currentUserId`
    vid varje läsning och skrivning; utan uid läses och skrivs inget. Ingen rensning behöver då hinna före en vy, vilket
    en rensning vid inloggning inte kan lova (`AuthWrapper` bygger på auth-strömmen innan `pushUserScope` är klar).
    De gamla nycklarna utan uid läses inte och tas bort vid nästa utloggning (inga användare före testgruppen).
A2. `LocalUserDataRegistry._clearPrefs` tar bort dem vid egen utloggning och kontoradering; vid automatisk utloggning ligger
    de kvar för samma person (PQ-12 = A).
A3. `SessionsRevokedNotice` får uid och nycklar per uid, så konto B får sin egen säkerhetsnotis.
A4. `lib/services/notifications/push_token_ownership.dart` (ny): `mark(uid)` före `getToken`, `release()` = `deleteToken` med
    tidsgräns 5 s, märket tas bort bara när raderingen lyckades. `settleFor(uid)`: står märket på någon annan (eller
    `uid` är null) raderas token.
A5. `FCMTokenManager.cleanup()`: avsluta lyssnaren först; `release()`; en enda raduppdatering, bara om en token <!-- claim-lint:ok an instruction, not a count -->
    registrerats i sessionen, via `awaitOrLeaveQueued`; ingen topic-avanmälan (servern skickar aldrig till topics, och
    raderad token tar bort dem). `markDeviceInactive` utan rad försvinner därmed.
A6. `NotificationService.onInitialize` kör `settleFor(uid)` före `fcmService.initialize`, oavsett samtycke. Misslyckas den
    startas inte push för det nya kontot förrän nästa start: hellre inga notiser än förra kontots.
    `resetForLogout` tömmer notisfältet (`cancelAll`).
A7. Kallstart utan inloggad: `LocalReminderBootstrap` kör `settleFor(null)`.
A8. `FCMService.bindUserContext` nollar `_currentToken` när kontot byts.
A9. Spärrtest: varje SharedPreferences-nyckel i `lib/` måste vara per uid, i en rensningslista eller i testets lista över
    telefoninställningar.

## Del B – inkorgen (2644), server, regler och app

B1. `functions/src/notifications/recipient-inbox.ts` (ny): `writeInboxRow({userId, senderId, title, body, data, category})`.
    Fält: `userId` (mottagaren), `senderId` (ur `request.auth`, aldrig ur klientens data), `notificationId`, `category`
    (ur en sluten lista, annars `system`), `type: "immediate"`, `data {title ≤ 200, body ≤ 500, route, targetId,
    notificationType}` och inget annat ur klientens data, `sentAt`, `delivered/opened: false`, `expireAt` 90 dagar.
    Id = klientens `notificationId` om det passar `^[A-Za-z0-9_-]{1,200}$`, skrivet med `create()`; finns id:t tas ett nytt
    id. Radens id läggs i pushens `data.notificationId`, så "läst" träffar rätt rad.
    Ingen rad för `new_message` och `ping`: de har egna ytor och egen gallring, och texten ska inte sparas på nytt.
B2. `dispatchNotification`: text → grind. `type_disabled` ger ingen rad. Annars skrivs raden, även när pushen släpps eller
    köas. Misslyckas raden loggas det och pushen går ändå. Köad push bär radens id. Tyst push: ingen rad.
B3. Kategorin avgör pushen på servern: `sendPushToUserRespectingPreferences` tar även appens sju kategorier, läser
    `categorySettings["NotificationCategory.<namn>"]`, med appens standard (inköpslistor och socialt flöde av, övriga på).
    `deliver-scheduled-notifications` använder samma kategori ur `payload.data.category`, annars `reEngagement` som förut.
B4. Appen slutar skriva rader, slutar läsa andras inställningar och tar bort `recordNotification`, `wasNotificationSent`,
    `filterUsersForNotification`, `checkQuietHoursForUser`. `sendBatchableNotification` går den direkta vägen.
B5. `firestore.rules`, `notification_history`: `create: if false`; `update` bara egen rad och bara `delivered`,
    `deliveredAt`, `opened`, `openedAt`. Läs och radera som i dag.
B6. Radering: `notification_history where senderId == uid` tas med i `deleteNotificationAnalytics` och får ett eget ben i
    sonden (`residual-probe-owner-keyed.ts`, `pairProbes`), som `notification_delivery`. Rader avsändaren lämnat hos andra försvinner alltså med kontot.
B7. Export: raderna exporteras som i dag, nu med det mottagaren sett. `senderId` följer med (BUT-1450).
B8. Fotnoten i notisinställningarna får "Meddelanden hittar du i chatten."
B9. Avvikelse i båda filerna: inga rader för chatt och ping; avsändarens text sparas 90 dagar hos mottagaren utan egen
    anmälningsväg (profilen har en).

## Prov

- Regler (emulator): saknad `user_fcm_tokens`-rad nekas vid `update`; saknad batchrad nekas; create i historiken nekas; egen
  öppnad-markering tillåts; ändring av `data`/`userId`/`senderId` nekas; annans rad nekas.
- Funktioner: rad hos mottagaren för varje utfall (skickad, köad, släppt, avstängd kategori, huvudreglage av, taknådd, ingen
  token); ingen rad för tyst, chatt, ping, avstängd typ; `senderId` kan inte skrivas av klienten; id-krock skriver inte över;
  kategori av ger ingen push; radering och sond i båda riktningarna.
- Appen: A→B på samma telefon med och utan nät, samma person tillbaka, B utan samtycke, utloggning utan nät blir klar inom
  tidsgränsen, sökhistorik och filter.
- Riktiga appen på emulator: konto A och B, med notiser på. Går det inte att köra sägs det.

## Ordning och utläggning

Allergifixen i veckomenyn går in först. En PR, två commits (A, B). Efter merge: staging, sedan `sendNotification`, <!-- claim-lint:ok a plan step -->
`sendNotificationBatch`, schemaläggarens körning och kontoraderingen som namngivna funktioner, sist reglerna. En äldre app
nekas skriva sin rad, vilket bara loggas. Koordinatorn får veta före produktion.

## Villkor från panelen (router: full-panel, 2026-12-22)

Säten: Privacy/DPO, Security Architect (bär även Trust & Safety), Codebase Archaeologist, var för sig och blinda, ett i
taget (Malins regel om en hjälpagent åt gången). Bortvalda: Finance, Product, Performance, Data Analyst, Support, Vendor,
DBA, Legal, Software Architect: ingen egen fråga utöver de tre. Alla tre: ja med villkor. Ingen konflikt, så ingen ADR.
Där ett villkor skiljer sig från A/B ovan gäller villkoret.

- V1 **Sluten typtabell på servern** (`client-notification-types.ts`): varje typ appen får skicka har fast kategori, tillåtna
  rutter och `inbox: ja/nej`. Okänd typ, moderering, sammanfattning, winback eller fel rutt ger `invalid-argument`.
  Kategorin läses aldrig ur klientens data; servern skriver över `data.category` före köning. Ett test håller tabellen lika med
  appens strategier. `ping` och `new_message` är bundna till sina rutter.
- V2 **Radens id sätts av servern** och returneras till avsändaren (`notificationId`), som använder det i sin statistik.
- V3 **Högst 20 rader per avsändare och mottagare och dygn** (`count()`, eget index). Över taket: varken rad eller push. <!-- claim-lint:ok a limit in the design -->
- V4 Längdgränser på titel, text, rutt, mål och typ även i det enkla anropet. Ingen titel eller text i loggar.
- V5 `callerUid` förs in i både enkla och batchade anropet.
- V6 **Blockering** tar bort den blockerades rader ur blockerarens inkorg. `syncBlockMirror` gör det när en blockering skapas. Köad push bär
  `senderId`; leveransen frågar `mayNotify` igen, och raderingen (`cleanupNotificationQueues`) tar även köade pushar från
  avsändaren.
- V7 Reglernas `update` kontrollerar också typ på de fyra fälten. Uppdatera `rules_writer_keys.dart`, drift-testerna och
  `writer-payload-rules.test.ts` i samma commit, och kommentaren i `stageNotice`.
- V8 Token: märket och `release()` täcker även `FCMService` och `PushAccessRevoker`. En misslyckad radering försöks igen när
  appen kommer tillbaka i förgrunden och när nätet kommer tillbaka.
- V9 Uid vid kallstart hämtas ur `AuthRepository.currentUserId`, aldrig `AuthService.currentUser` (null tills strömmen
  svarat, vilket annars raderar en inloggads token). Anropet ligger i `start()`.
- V10 Ingen inloggning får vänta på eller fällas av lagringen; prövas med ett direkt byte A→B i receptlistan.
- V11 Policyn (sv, en och kopiorna): en mening om att avisering med avsändarens namn och text sparas hos mottagaren i cirka
  90 dagar, och en rad i lagringstabellen. Registret `notification-analytics-retention.md` uppdateras, med undantaget att
  avsändarens export inte visar raden hos mottagaren.
- V12 Rader finns nu även för push som inte gick ut; `correlate-notifications` mäter alltså inkorg, inte push. Skrivs i dess huvud.

## Rättelser efter plangranskningen (gäller före det ovan)

- **Avvägningar jag tagit som standard:** ingen rad för chatt och ping (alternativ: rad utan text); 20 rader per par och dygn <!-- claim-lint:ok a limit in the design -->
  (svagast: talet är valt, inte mätt); blockering raderar rader (alternativ: dölja); 90 dagar (som i dag).
- **Allergen- och kostfiltren** tas bort vid varje utloggning, även automatisk, som annat hälsonära (BUT-2494). Övriga nycklar
  vid egen utloggning. Alla uid:s nycklar tas (prefix), som lagren bredvid gör.
- **Utläggning:** `firestore.indexes.json` först och vänta tills indexet är byggt; sedan `sendNotification`,
  `sendNotificationBatch`, `syncBlockMirror`, funktionen som kör leveransen av köade pushar, och raderingsfunktionerna; sist
  reglerna. Misslyckas `count()` släpps notisen igenom och felet loggas.
- **Prov utöver listan:** typtabellen mot Dart-strategierna, `invalid-argument` för moderationstyp och fel rutt, tak vid 20,
  blockering tar rader, leverans efter blockering skickar inte, köad push utan `senderId` skickas som förut, ny token-radering
  vid nät och förgrund, uid null i strömmen men inloggad i `AuthRepository`, direkt byte A→B. Före push:
  `flutter analyze`, `verify` och `tools/check_before_push.sh`.
- **Avvikelser:** även taket, `senderId`-exporten (registret `article-15-4-balancing-register.md`) och SUPERSEDES för
  BUT-2616-radens skäl att avsändarens telefon går på standardvärden.
- **Texter:** fotnoten i både `app_sv.arb` och `app_en.arb`. **Löfteslista:** `docs/loften/startskarmen.md` S-49 läses och
  uppdateras.
- **Filstorlek:** tabell, tak och radskrivning i egna moduler; `notification_service.dart` ska minska.
- **`PushTokenOwnership`** är en liten klass utan `BaseService` (lokal lagring och ett SDK-anrop), registrerad i
  `MessagingModule` och given till de som behöver den genom konstruktorn; listas i `lib/services/CLAUDE.md`.
- **Risk och återställning:** går något fel i servern går koden att lägga tillbaka; rader som hunnit skrivas ligger kvar till
  90 dagar. Reglerna läggs ut sist, så en återgång av appen kräver bara att regeln läggs tillbaka.

## Utanför, blir egna ärenden

- Dagstaket för push (5 per dygn) räknar även chatt och vänförfrågningar.
- Två telefoner av samma modell på samma konto delar tokenrad på Android (`Build.ID`).
- `notification_batches` och `NotificationBatchManager` har ingen skrivare kvar och kan tas bort.

## Kort för Malin

När någon skickar en vänförfrågan, delar ett recept eller kommenterar hamnar det i mottagarens notislista, med namn och text.
I dag hamnar det hos den som skickade. Kategorier man stängt av slutar plinga men syns i listan, precis som inställningarna
säger. Blockerar man någon försvinner personens notiser ur listan. När man loggar ut tystnar förra kontots notiser; saknar
telefonen nät just då tystnar de så snart appen är öppen med nät igen. Sökhistorik och filter följer inte med till nästa konto.
