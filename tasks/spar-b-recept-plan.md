# Spår B: receptsidan (skiva 3 och 4) och Kokböcker

Källor: `/mnt/project-files/sparb/spar-b-plan.md`, minnena appkansla-designriktning, -kokbocker, -sista, receptdetalj-design-beslut. PR:er går bara mot `redesign/hela-appen`.

## Skiva 3a: faktaraden (denna PR)
- Ny delad komponent `ButleryFactButton` (lib/widgets/common/buttons/): pillerform, tonad yta, 48 dp tryckyta via `ButleryTapTarget`.
- `RecipeDetailMetadata`: tre pillerknappar (portioner öppnar näringsarket, betyg öppnar betygsarket, Lagat N gånger markerar som lagat) och en grå metarad "45 min · Senast lagad 1 december" som öppnar lagningshistoriken.
- "Betygsätt som hushåll" flyttar in i betygsarket (samma hanterare, `RecipeManagementHandler.rateAsFamily`).
- Ny ARB-nyckel `recipeLastCookedMeta` (sv, en), infogad textuellt.
- Ingen ändring av vad som visas om allergener; Firestore, auth och Cloud Functions rörs inte.

## Skiva 3b: tre prickar som ruta (denna PR)
- `ButleryMenuChoice.featured` ritar de första valen som stora knappar i en rad överst i menyrutan (Redigera, Veckomeny, Inköpslista, Dela); resten förblir listrader. Dela öppnar ett litet ark (vänner / utanför appen). Hjärtat och de tre prickarna är kvar i toppen; dela-knapparna och kundvagnen i bildraden flyttar in i menyn.

## Skiva 3c och senare (egna PR:er)
- Kameran på bilden (oklart vad den gör i appen i dag; frågas), notisrad "N saker väntar på dig".
- Allergenrad (röd, bara när hushållet berörs) under faktaraden och hela bedömningen under "Om receptet". Känsligt: bara var allergenerna visas, aldrig vad. Friskrivningen visas en gång. Byggs av `opus-builder`, router + stakeholder-review före.

## Skiva 4 och Kokböcker
- Flikar Ingredienser/Instruktioner (UnderlineTabs), vitt ingredienskort med förslagsrad, steg som vita rader med aktivt steg, timers A+C, hopfällda nedre rader, näring A, bred skärm två spalter; omslaget som stor bild överst på kokbokens sida.

## Stakeholder-router (kört 2026-12-09)
Nivå `single`: Accessibility Specialist, Creative Director. Inga högrisk-träffar för 3a. Villkor: 48 dp tryckyta, skärmläsaren läser en etikett en gång, kontrast på pillrets text.

## Open questions
No architecture-changing unknowns. Antagande: portionspillret öppnar näringsarket (Malins val "portioner till näring"); portionsstegaren (1-20) ligger kvar ovanför ingredienserna tills skiva 4.

## Sammanfattning för Malin
Faktaraden på receptsidan blir tre mjuka pillerknappar (portioner, betyg, Lagat) med en liten grå rad under för tid och senast lagad, som i Fakta 2 du valde. Betyg som hushåll ligger nu i betygsarket. Resten av receptsidan byggs i nästa PR:er, ett steg i taget.
