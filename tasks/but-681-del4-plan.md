# BUT-681 del 4: texten om öppna receptlänkar i policy, villkor och riktlinjer

## Godkännanden
- **Planen:** Malin godkände hela BUT-681-planen, del 4 inräknad, 2026-12-26 19:22 UTC
  (`/mnt/project-files/but-681/plan.md`).
- **Texten:** Malin valde "Godkänn texten" 2026-12-27 09:03 UTC på kortet "Godkänner du texten om öppna
  receptlänkar till policy och villkor?". Alternativets text sade "Alla får godkänna villkoren igen" och
  12 månader för anmälningsmejlen. Texten är del B i `/mnt/project-files/but-681/policy-utkast.md`.
- **Inte godkänt på kortet:** riskbedömningen (del C i utkastet) nämndes inte där. Den följer utkastet
  och är inte granskad av jurist.

## Produktionsfiler
1. `lib/services/user_service.dart`: `currentTermsVersion` 1.6 → 1.7. Alla med konto får frågan om villkoren
   igen när de har en appversion med ändringen. Inget annat i filen ändras.
2. `lib/models/social/content_report.dart`: `kCurrentGuidelineVersion` → 2026-12-27, samma som riktlinjerna.
   Ändrad innan den här planen skrevs; grinden stoppade bara fil 1.

## Övriga filer
- `assets/legal/`: policyn 1.90, villkoren 1.7 och riktlinjerna 2026-12-27, på svenska och engelska.
- `docs/security/recipe-links-retention.md`, `docs/ops/age-rating-runbook.md`, `docs/ops/play-data-safety-runbook.md`.
- `docs/legal/dpia-open-recipe-links.md`: ny, ur utkastets del C, med hänvisning från lagringsposten.
- `docs/loften/receptsidan.md` R-94 och R-95, `docs/loften/mersocialt.md` MS-21.
- `test/architecture/legal_sv_style_test.dart`, `test/unit/repositories/firebase_user_repository_test.dart`.

## Open questions
Inga okända frågor som ändrar bygget. Antaganden:
- Publiceringsdagen är 2026-12-27. Blir den en annan ändras datumen i texterna och `kCurrentGuidelineVersion`.
- Serverns logg sparas cirka 30 dagar. Det är Googles standardvärde, inte kontrollerat i butlery-prod.

## Ordning ut
Merge, sedan `deploy-hosting.yml` från main med `confirm` = `DEPLOY`. `recipeLinksEnabled` slås på samtidigt eller
senare, aldrig före. Riktlinjerna och frågan om villkoren når användarna med en ny appversion.

## Verifiering
- `legal_sv_style_test.dart`: villkorens och riktlinjernas nummer är samma i text och kod, och texten om länkarna
  finns på båda språken med samma knappnamn som i appen.
- `firebase_user_repository_test.dart`: godkännandet sparas med 1.7.
- `node tools/check_loften.mjs`.
- Skärmbilderna `anvandarvillkor` visar versionen och ritas om med `goldens-linux-update.yml` före merge.

## För Malin
- Policyn, villkoren och riktlinjerna berättar nu vad en öppen receptlänk gör, även när en 15–17-åring skapar den.
- Alla med konto får godkänna villkoren igen i nästa appversion.
- Mejl med anmälningar sparas i 12 månader efter beslutet. Sedan måste någon radera dem för hand.
- Länkarna är fortfarande avstängda. Texten publiceras först.
