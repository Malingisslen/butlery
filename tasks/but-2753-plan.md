# BUT-2753: larm och omkörning när allergistädningen gett upp

Status: plan 2026-12-27, byggs i samma tråd. Läst i kod på `8f0e75f26`. Uppföljning till BUT-2740 och BUT-2748. GDPR art. 9, hindrar öppen lansering.

## A. Läget i dag (läst i koden)

- Sex ställen loggar `cascade.abandoned` och slutar efter en timme: fyra i `family/`, två i `ingredients/`. Ingen larmregel lyssnar på texten.
- Larm i repot byggs på ett sätt: en loggrad med fast text, och en regel i `infrastructure/alerting/setup-gcp-alerts.sh` som mejlar info@butlery.se. Så fungerar "Account erasure incomplete" (BUT-2512). Regeln finns först när någon kört skriptet mot projektet.
- **Ett hål till:** i `onHouseholdWritten` ligger städningen av egna veckor sist. Fallerar ett tidigare steg nås raden aldrig, och händelsen försvinner tyst när plattformen slutar försöka.
- **Kvittot.** Appens texter säger inget om andras veckor. Serverns rad i `deletion_audit_logs` säger däremot `gdprCompliant: true` och listar `others_weekly_menu_plans`. Det steget tar bort personens id, inte allergin som skäl, så den som läser raden kan tro att andras veckor är rena.

## B. Bygget

1. **En gemensam loggrad**, `shared/cascade-abandoned.ts`, som alla sex ställen använder. Texten är oförändrad. Ett test läser larmskriptet och faller om texterna skiljer sig, om någon loggar raden själv, eller om en ny trigger ger upp utan den.
   *Hittat under bygget:* `logger.error` lägger ett stackspår i meddelandet, så en regel som matchar texten exakt träffar aldrig. Raden skrivs därför med `logger.write`. Samma fel fanns i larmet för ofullständig kontoradering, se 7.
2. **Larmregel 7** i skriptet, "Cleanup gave up", till samma kanal. Högst ett mejl i timmen, eftersom ett steg som fortsätter försöka annars mejlar vid varje försök.
3. **`onHouseholdWritten`** loggar raden också när en händelse äldre än en timme fallerar i ett tidigare steg. Den fortsätter försöka som förut.
4. **Omkörning**, `family/rerun-week-reason-cleanup.ts` + `functions/scripts/` + en manuell körning i GitHub Actions, samma mönster som `strip-adult-diner-health-data`.
   - Räknar bara, om inte `apply` är ikryssat.
   - Händelsens nycklar är borta och sparas inte (det vore ny hälsodata). Därför prövas varje skäl i varje vecka mot vad som gäller nu, med samma funktioner som triggrarna.
   - Före skrivning väntar den tio sekunder och läser behoven igen, så att ett samtycke som just förnyas inte räknas som borta. Bara det som saknas båda gångerna tas.
   - En källa som inte går att läsa tar inget. En vecka som fallerar stoppar inte resten, men körningen blir röd.
   - Veckor som ligger kvar under ett raderat hushåll räknas för sig (`orphanedWeeks`) och raderas vid skarp körning, som triggern skulle ha gjort. Ingen får rätterna som kopia först, eftersom det inte längre går att se vilka som bodde där. Hushållets lista, skafferi och lådor rörs inte.
   - Läser bara veckor som har val eller byten. Inför skrivning läses behoven om för varje vecka. Inget nytt index.
   - Körs bara från `main`.
5. **Kvittot:** raden får fältet `notCovered: ["allergy_reasons_in_others_weeks"]`. `gdprCompliant` ändras inte.
6. Runbook, `accepted-deviations` (båda filerna), H-131 och H-132, `family-data-retention.md`, DPIA R13.

7. **Larmet "Account erasure incomplete" (BUT-2512)**, tillagt av koordinatorn 2026-12-27. Det har samma fel: regeln finns, men raden skrivs med `logger.error` och matchar aldrig. `erasure-alert-log.ts` skriver nu med `logger.write`, så regeln som redan finns börjar matcha efter nästa driftsättning. Testerna läser den utskrivna raden (`_printed-error-lines.ts`), och ett test nekar `logger.error` för varje text en larmregel matchar.
   *De andra larmen på loggtext* (två för moderering, ett för import) skriver med `info` och `warn` och har inte felet.

**Kunde blivit fel:** att spara vad som skulle städats i en egen samling vore exaktare men är ny hälsodata med ids, med egen radering, export och gallring. Valt bort.

## C. Det omkörningen inte gör

- Den tar inte bort **personer** ur "Vilka äter?" i veckorna. Servern tar bara bort id:n en händelse namnger (BUT-2729), och utan händelsen vet den inte vilka. Personen kan stå kvar tills någon ändrar veckan.
- Den kan inte skilja en borttagen persons allergi från andra skäl som ingen har nu. I egna veckor tar den därför också det veckans ägare själv tagit bort, det som kom från veckans önskemål ("utan nötter"), det som kom från de vanliga allergenerna när någons lista inte gick att läsa, och det gästerna på en kommande bjudning behöver (utom på en portion). `found` räknar även dem, så ett tal över 0 bevisar inte att en städning misslyckats.
- **Policyn lovar något annat.** Det ägaren själv tagit bort står enligt policyn kvar tills veckan eller kontot raderas (`privacy_policy_sv.md`, BUT-2569). En skarp körning bryter det löftet och går inte att ångra. Den kräver Malins ja varje gång.
- Maten: i egna veckor står den kvar, utom ett byte på en portion som ingen behöver. I hushållets vecka försvinner ett val som ingen behöver helt, och rätten följer receptet som det är skrivet, precis som i dag (H-84).
- Recepten som `ingredients/` märker om lagas med `bulkMarkForRetagging`, inte med den här körningen.

## D. Prov

- Enhet: `cascade-abandoned-alert.test.ts` (larmtext, alla ställen, gammal händelse loggar utan id och nyckel, hålet i `onHouseholdWritten`), `request-account-deletion.test.ts` (kvittot).
- Emulator: `rerun-week-reason-cleanup.integration.test.ts` (provkörning skriver inget och räknar rätt, skarp körning, andra körningen hittar inget, förnyat samtycke, gäster, läsfel, hushållets vecka).
- `npm run build`, `deploy-project-guard`, `week-reason-wiring`, `own-weeks-people-scrub`, `on-household-written`, `on-household-allergen-share-written`, `cascade-retry-semantics`, `node tools/check_loften.mjs`.

**Går inte att prova här:** att mejlet kommer fram och att körningen fungerar mot riktig databas.

## E. Efter merge (kräver någon med tillgång)

1. Kör `infrastructure/alerting/setup-gcp-alerts.sh` mot `butlery-prod`. Innan dess finns inget larm. Skicka sedan en provrad per larm och se att mejlen kommer (runbooken, avsnitt 5).
2. Driftsätt funktionerna. Först då fungerar även larmet "Account erasure incomplete"; dess regel behöver inte göras om.
3. Klicka på bekräftelsemejlet för larmkanalen om det inte är gjort (runbooken säger att det är obekräftat).

## F. Intressenter

`tools/stakeholder_router.py` på den färdiga ändringens filer ger **full-panel**, med `erasure-alert-log.ts` och `request-account-deletion.ts` som skäl. Första körningen gav `single`, men den saknade de två filerna. Panelen är inte sammankallad och ingen granskare har läst ändringen.

## Sammanfattning för Malin

När någon lämnar hushållet eller en matgäst tas bort ska appen glömma personens allergi i allas veckor. Misslyckas det i en timme ger servern upp, och i dag får ingen veta det.

Nu skickas ett mejl till info@butlery.se när det händer. Det finns också en knapp i GitHub som först räknar vad som ligger kvar och sedan städar när man kryssar i det.

**Den skarpa städningen kräver ditt ja varje gång.** Den går inte att ångra. Den bryter också ett löfte i integritetspolicyn: tar någon bort en allergi ur sin egen lista säger policyn att allergin står kvar på rätterna i den egna veckan tills veckan eller kontot raderas. Städningen tar bort den ändå, för den kan inte se skillnad. Maten i den egna veckan ändras inte, utom ett byte på en portion som ingen längre behöver. I hushållets vecka kan ett val som ingen behöver försvinna, och då gäller receptet som det är skrivet. Veckor som ligger kvar efter ett raderat hushåll raderas.

Kvittot för ett raderat konto säger nu rakt ut att det inte omfattar allergier i andras veckor.

Vi hittade också att larmet för en kontoradering som inte blev klar aldrig har kunnat gå iväg. Det är rättat och fungerar när servern har uppdaterats.

Det nya larmet börjar fungera först när larmskriptet har körts mot den riktiga miljön.
