# Receptsidan skiva 4, PR 1b: röd förslagsrad med färdigt byte (plan 2026-12-12)

Tråd "Bygg skiva 4 av receptsidan". Gren claude/project-thread-luwicv, ny från redesign/hela-appen efter att PR 1520 mergats. Malin valde 2026-12-12: "Bygg ny modul för byten", egen PR.

## Mål
På en ingrediensrad vars innehåll hushållet inte tål visas under raden en röd rad: "Innehåller X. Byt till **Y**" med bytesikon till höger. Ett tryck byter raden till Y. Y får aldrig innehålla något av hushållets spårade allergener.

## Mätt nuläge (Explore 2026-12-12)
- `SubstitutionSuggestionService.suggestFor(name)` (lib/services/cooking/) ger upp till tre byten utan allergenkunskap; `IngredientSubstitution` har bara name, ratio, context.
- Receptsidan har ingen radnivåkoll: bara `_matchedAllergen` (delsträng, receptnivå) i `recipe_detail_content.dart`. Bytesarket på receptsidan är skrivskyddat.
- Kokläget byter på riktigt: `persistCookingSubstitution` -> `UnifiedRecipeService.updateIngredient(recipeId, index, name)`. Ingen allergenkontroll där.
- Lexikon: `IngredientLookupService.lookupFromRaw` ger `IngredientData.properties`; `allergen_config.dart` mappar allergennyckel till triggerProperty.

## Design (minsta säkra)
1. Ny tjänst `SubstitutionSafetyFilter` (lib/services/cooking/), separat från `SubstitutionSuggestionService` som förblir allergenblind. In: byten + hushållets allergennycklar. Ut: bara de byten som slås upp i lexikonet, är kända, inte har någon trigger-egenskap för någon nyckel. Okänt, ej matchat, fel eller offline = erbjuds inte (stänger säkert).
2. Radnivå: raden "innehåller" bara när lexikonuppslaget på radens eget namn har en trigger-egenskap för en av hushållets nycklar. Delsträngstipset används inte för säkerhetspåståendet. Hushållsmängd = samma källa som allergenraden på sidan (verifieras vid bygge).
3. Ingen förslagsrad om inget säkert byte finns (då visas ingen röd rad, allergenraden på sidan gäller som förut).
4. Byte skriver bara på egna recept (`updateIngredient`), på rätt index mot råa ingredienslistan, och taggresultatet måste märkas inaktuellt/tas om efter bytet (verifieras: gör updateIngredient det). Andras recept: ingen skrivning, raden visas inte med knapp (eller öppnar bytesarket).
5. Vy: ny widget `IngredientSuggestionRow` (lib/widgets/recipe/), röd ton ur designlagrets farozon-tokens, ButleryIcon swap, 48 dp träffyta, Semantics-etikett som läser upp hela meningen.

## Grindar
Stakeholder-router: tier single (Tillgänglighet, Varumärke), ingen hög insats. Tjänsten rör allergensäkerhet: opus-builder bygger tjänst och dess tester, jag bygger vyn. Granskare: code-reviewer, testing-specialist, integration-reviewer; firebase-backend-security om lib/services/* rörs på sätt grinden kräver.

## Tester
- Filtret: säkert byte släpps igenom; byte med trigger-egenskap tas bort; okänt/ej matchat/fel = tomt; flera nycklar; tom hushållsmängd = inget filtreras men ingen röd rad visas heller.
- Vy: röd rad syns bara för rad som innehåller; tryck byter; semantik; mörkt läge; mutationsprov på varje.
