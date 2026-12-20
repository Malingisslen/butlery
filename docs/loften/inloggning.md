# Löftesliggare: Inloggning och första start

> Löftesliggare (CLAUDE.md regel 12), skapad 2026-12-20. Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut. Räkna status med `node tools/check_loften.mjs --count`.

Källa: Malins kortsvar 7 dec 2026 i tråden "Gå igenom UX för inloggning och första start" (minnet appkansla-inloggning), bilderna `mer-52`..`mer-60` i `/mnt/project-files/designkritik/prototyp/mer/`, Malins "alltihop" och "ja så jag menade" 20 dec 2026 (bygg valen som valda).

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| L-01 | 52 C: inloggning och registrering i EN vy; leverantörsknapparna först, e-postformuläret efter, raden "Ny här? Skapa konto · Prova utan konto" | Malin 2026-12-07 20.18 ("kör vi på c"), bekräftad 2026-12-20 | EJ BYGGT | Byggs i PR 2 |
| L-02 | 52: "Skapa konto" fäller ut namn och villkor på samma sida (samma vy byter läge) | Malin 2026-12-07 20.18, bekräftad 2026-12-20 | EJ BYGGT | Byggs i PR 2 |
| L-03 | 53 B: live-bock för lösenordskravet; kravet (PasswordRule) oförändrat | Malin 2026-12-07 20.21 | EJ BYGGT | Byggs i PR 2 |
| L-04 | 53 C: Google/Apple först, e-postformuläret bakom "Använd e-post i stället" vid registrering | Malin 2026-12-07 20.21 | EJ BYGGT | Byggs i PR 2 |
| L-05 | 54 A: synlig "Steg N av 4", Tillbaka uppe till vänster, Nästa nederst | Malin 2026-12-07 20.22 | BYGGT | `lib/views/onboarding/onboarding_view.dart` (`_buildTopBar`, `OnboardingStepDashes(showLabel: true)`), `test/widget/views/onboarding/onboarding_back_test.dart` |
| L-06 | 55 A: födelseåret som fyrsiffrigt fält, även på gäststarten; gränsen och texterna oförändrade | Malin 2026-12-07 20.24 | BYGGT | `lib/widgets/auth/birth_year_field.dart`, `test/widget/views/onboarding_age_gate_page_test.dart` |
| L-07 | 56 A: allergener som etiketter, alla på en gång, med raden "N valda" | Malin 2026-12-07 20.25 | BYGGT | `lib/views/onboarding/onboarding_allergen_page.dart`, `test/widget/views/onboarding_allergen_page_test.dart` |
| L-08 | 56 B: import via länk och bild som två likvärdiga kort; Importera visas först när länken är ifylld | Malin 2026-12-07 20.25 | BYGGT | `lib/views/onboarding/onboarding_import_page.dart` (`_ImportCard`) |
| L-09 | 57 B: Byt e-postadress och Logga ut på e-postbekräftelsen (ny funktion) | Malin 2026-12-07 20.25 | EJ BYGGT | Byggs i PR 3 |
| L-10 | 58 A: sex kodrutor med automatisk kontroll vid sjätte siffran | Malin 2026-12-07 20.26 | EJ BYGGT | Byggs i PR 2 |
| L-11 | 59 A: innehållsregister överst på de juridiska sidorna; ingen text ändras | Malin 2026-12-07 20.26 | BYGGT | `LegalDocument` med `ButleryListSection` byggdes redan 2026-10-12 (#778), se kedja-import-laga-inlogg.md I59 |
| L-12 | 60 B: "Hämta mina uppgifter" erbjuds före radering av konto (erbjudande, inget krav) | Malin 2026-12-07 20.27 | EJ BYGGT | Byggs i PR 3 |
| L-13 | Juridiska texter ändras aldrig | Malin 2026-12-07 | EJ BEVISAT | Kontrolleras i varje PR: diffen rör ingen text i policy- eller villkorsfilerna |
| L-14 | Skyddet mot e-postuppslag behålls | Malin 2026-12-07 (docs/ops/staging.md) | EJ BEVISAT | Kontrolleras i PR 2 och 3: ingen ändring av Firebase-inställningen |
| L-15 | Välkomstsida B (#1603) behålls | Malin 2026-12-16 | BYGGT | `lib/views/onboarding/onboarding_welcome_page.dart` är orörd av dessa PR:er |
