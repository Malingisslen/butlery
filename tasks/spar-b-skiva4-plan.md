# Receptsidan skiva 4 (spår B), plan 2026-12-12

Tråd "Bygg skiva 4 av receptsidan". Gren claude/project-thread-luwicv, ovanpå #1510 (som ligger på #1509) tills de är mergade; PR:er mot redesign/hela-appen.
Malins val: appkansla-designriktning, appkansla-lagning, appkansla-sista (minnet). Kod mätt 2026-12-12 (Explore).

## Nuläge (mätt)
- Ingen flik: Ingredienser och Instruktioner staplade i `recipe_detail_content.dart`.
- Ingredienser: platta rader med `ButleryDivider`, inget kort, ingen avbockning. Portionsstegare finns (`PortionScaler`).
- Steg: `_buildInstructionRow` med rund 28 px-disc, avbockat = struket. Inget "aktivt steg".
- Timer: `InlineTimerText` (chip) öppnar `StepTimerWidget`-ark; ingen nedräkning i texten, ingen hörnklocka.
- Näring: `ButleryFactButton` + `RecipeNutritionSection` (innehåll ej kartlagt); `NutritionStrip` finns men monteras inte.
- Nedre delen: Lagade detta, Kommentarer, Delat med, Används i ligger utfällda. Om receptet är redan hopfällbar.
- Andras recept: Spara till mitt kök i sidfoten, ingen Spara uppe.
- Bred skärm: `RecipeDetailTabletContent` (vänster metadata+kommentarer, höger recept) och `DetailPaneHost` finns.

## PR:er (en i taget, alla mot redesign/hela-appen)
1. **Flikar, ingredienskort, steg-rader.** `UnderlineTabs` (delar bredden) Ingredienser/Instruktioner på mobil; ingredienser i ETT vitt rundat kort med mjuk skugga (designlagrets "Svagare"), avbockning per rad med svag ton; steg som enkla vita rader med fyrkantig kryssruta, avbockat struket, aktivt steg (första obockade) 1,5 px mörkgrön kant + halvfet mörkgrön text, kommande mjukare. Ingen vänsterrand. Nya filer (facade ur 994-radersfilen): `recipe_ingredients_card.dart`, `recipe_step_row.dart` under lib/widgets/recipe/. Surfplatta/bred skärm visar båda utan flikar (parameter).
2. **Timers A+C och näring A.** Nedräkning i stegtexten, tryck på gående tid öppnar stora timern (+1 min, Pausa, Stäng av), liten klocka i hörnet när man lämnat steget; näring som tunn textrad under tid/källa med pil till Näringsvärden.
3. **Hopfällda nedre rader.** Lagade detta, Kommentarer, Delat med, Används i som hopfällda rader med kort sammanfattning; Relaterade/Liknande alltid synliga längst ner.
4. **Spara uppe på andras recept + bred skärm C.** Liten mörk "Spara" där hjärtat sitter; sidfot Börja laga + kundvagn. Bred: lista vänster, recept höger med ingredienser och steg sida vid sida.

Varje PR: tester (widget + mutationsprov), golden `receptdetalj_fullt` gjord om, före/efter ljust+mörkt i tråden.

## Regler som gäller
- Inga vänsterränder, inga nya "Chip/Badge/Pill"-klassnamn, ButleryIcon, PressFill på InkWell, AppMotion.respectingMotion.
- Allergensäkerhet orörd (allergenrad, Om receptet).
- Inget i Firestore/rules/Cloud Functions: ingen Opus-yta. Stakeholder-router körs per PR.

## Open questions
Besvarade av Malin 2026-12-12: förslagsraden med färdigt byte byggs som egen modul i egen PR (efter PR 1). Vit kortyta: ny token `surface.card` (vit ljust, #1E2E24 mörkt) i `design/tokens.json`, vald redan som Lista 2 och Vanlig 2 (2026-12-05). Tryck på ingrediensrad bockar av, långt tryck öppnar bytesarket (`// BUT-948 exception:`-kommentar).
Antaganden: aktivt steg = första obockade (prototypens `active()`); flikvalet är lokalt tillstånd, inte sparat. Inga arkitekturförändrande okända.

## Sammanfattning för Malin
Receptsidan får flikar för ingredienser och steg, ingredienserna ligger i ett vitt kort och stegen är enkla rader där det steg du är på får en grön kant. Sedan kommer timers som räknar ner i texten, näringsraden, hopfällda rader längst ner, en Spara-knapp uppe på andras recept och bred skärm. Jag bygger det i fyra PR:er och skickar före/efter-bilder för varje.
