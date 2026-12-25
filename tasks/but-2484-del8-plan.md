# BUT-2484 del 8: Sök recept på nätet

Plan och mockup (skärmarna "Sök recept på nätet" och "Recept hittat") godkända av Malin
2026-12-24 10.37. Kör `stakeholder_router.py`: single, Creative Director och Legal.

## Vad som byggs

- [x] `lib/services/import/recipe_web_search.dart` (ren funktion): sökadressen hos DuckDuckGo
      (svensk region, strikt säker sökning, eftersom tonåringar använder appen), "recept" läggs
      till om det saknas, och en inskriven adress öppnas direkt. Reklamen lämnas på:
      DuckDuckGo ber appar att inte ta bort den.
- [x] `lib/widgets/recipe/original_web_page.dart`: samma säkra webbvy som i del 6 får säga till
      när en ny sida öppnas, lämna ut sidans HTML och gå ett steg bakåt. Inställningar och
      sidkontroll är oförändrade.
- [x] `lib/viewmodels/recipe_web_search_viewmodel.dart`: "Hämta receptet" tänds bara när den
      sida som visas nu har receptdata med ingredienser, läst med samma funktion som importen.
      Ny sida släcker knappen. Ingen AI.
- [x] `lib/views/recipe_web_search_view.dart`: sökfält, träffar, sida, knapp. Tillbaka går ett
      steg i webbvyn, och ut ur vyn från första sidan.
- [x] Importrutan: raden först under "Fler sätt", bara på telefon och bara med flaggan
      `enable_recipe_web_search`. Den lästa sidan följer med in i importen
      (`BackgroundImport.start` → `SmartImportViewModel.startImport` →
      `UrlImportStrategy`), så den hämtas inte igen och läses utan AI.
- [x] Integritetspolicy 1.78 (sv + en), löftesrader i formularet.md, workflow-map.

```
┌ ← Sök recept på nätet ──┐   ┌ ← matbloggen.se ────────┐
│ [sök  laxpudding      ] │   │                         │
│  (DuckDuckGos träffar)  │ → │  (sidan som den är)     │
├─────────────────────────┤   ├─────────────────────────┤
│ [ Hämta receptet ] släckt   │ [ Hämta receptet ] tänd │
└─────────────────────────┘   └─────────────────────────┘
```

## Villkor (acceptans)

- Legal: policyraden inne och godkänd av Malin innan flaggan slås på i koden. Juristfrågor
  före lansering: DuckDuckGo som egen mottagare i USA och deras villkor för appar.
- Creative Director: bara delade komponenter, samma vita kort och fält, rubriken blir sajtens namn.
- Integritet: sökord, adresser och HTML loggas aldrig och sparas inte. Webbvyns kakor töms.
- Säkerhet: alla sidbyten går genom `OriginalPageSteps`. HTML från sidan är data som läses av
  samma tolk som en hämtad sida.

## Kontroll

- [x] Enhetstester: adressen, när knappen tänds och släcks, sidan läses en gång utan nät och AI.
- [x] Widgettester: vyn, raden i rutan med flaggan av och på, bakåt.
- [x] Skärmbilder i ljust, mörkt och stor text.
- [ ] Emulatorn: riktig sökning, två sajter, hämta till granskning, bakåt.

## Sammanfattning för Malin

Under "Fler sätt" i importrutan kommer "Sök recept på nätet". Du söker, öppnar en träff och
trycker på "Hämta receptet" när sidan har ett recept. Sedan granskar du som vanligt. YouTube,
TikTok, Instagram, Facebook och Pinterest öppnas inte där.

## Designbeslut för sökvyn (Malin 2026-12-24, "kör på det" på förslaget B)

Variant B ur https://claude.ai/artifact/EB346Ecm5Ajpdgbnus9ewo. Sökfältet sitter i titelraden
bredvid tillbakapilen, utan rubrik. Innan sökning visas en mening om hur det fungerar. På en
sajt visar titelraden sajtens namn. Ett vitt kort med receptets namn, antal ingredienser och
knappen "Hämta" dyker upp nederst först när sidan har ett recept. Saknar sidan recept visas
ingenting.
