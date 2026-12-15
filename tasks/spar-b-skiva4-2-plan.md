# Receptsidan skiva 4, PR 2: timers A+C och näring A (spår B)

Mål: stegets tidschip på receptsidan räknar ner i texten (A) och en liten klocka i hörnet visar gående tid när chipet inte syns (C). Källa: prototypen `?timer=AC` (designkritik/designsystem/proto/index.html rad 1577-1620).

## Beteende
- Första tryck på ett chip startar en timer (id `recipe-step:<receptId>:<stegindex>`) utan ark och visar en bekräftelse. Gående, pausad eller klar timer: tryck öppnar timerarket (finns redan: +1 min, Pausa, Återställ). Klar timer: tryck rensar den.
- Chipets text: gående = nedräkning m:ss med fyllning i saffran från vänster, pausad = "Pausad m:ss", klar = "Klart" (saffran, pulserar inte i första bygget).
- Hörnklockan (`RecipeTimerClockHost`) visas bara när receptets chip inte syns på skärmen och arket är stängt; tryck öppnar arket.

## Filer
- `lib/widgets/cooking/inline_timer_text.dart`: valfri `TimerChipView` (etikett, framsteg, läge); utan den oförändrat (lagningsläget rörs inte).
- `lib/widgets/recipe/recipe_step_row.dart`: lyssnar på `StepTimerService.timers` för sitt id.
- `lib/widgets/recipe/recipe_step_timer.dart` (ny): hörnklockan och chipregistret.
- `lib/views/recipe_detail/recipe_detail_content.dart`: startar/öppnar/rensar via service.
- `lib/views/recipe_detail_view.dart`: monterar klockan över sidan.
- l10n: nya nycklar i sv och en.

## Näring A
`NutritionStrip` blir en tunn textrad ("612 kcal · 21 g protein · 74 g kolhydr. · 26 g fett") med pil som öppnar Näringsvärden-arket. Visas som förut bara när inställningen "näringsrad" är på och något kunde räknas; "Näringsvärden"-knappen och portionsknappen är oförändrade. Nya nyckeln `nutritionStripLine`; de sex gamla stripnycklarna tas bort.

## Utanför
Nedräkning i lagningsläget finns redan.
