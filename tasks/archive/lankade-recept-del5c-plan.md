# Del 5c (BUT-2518/2519): tillbehörsband vid import + "Spara X som eget recept?"

Underlag: tasks/lankade-recept-del5-plan.md (5b punkt 8, 5c punkt 1), godkänd mockup skärm 1 och 10.
Egna recept läses ur minnet. Eget recept skapas via den vanliga sparvägen (`personal.addUnifiedRecipe`)
när användaren trycker Spara i dialogen.

## Delar
1. Bär namnen: `ImportSucceeded.relatedNames` (ur `metadata['relatedRecipeNames']`) -> `navigateToRecipeEditor`
   -> `Routes.manualEntry` (`relatedRecipeNames`) -> `SkrivSjalvReceptView` -> `RecipeFormViewModel`.
2. `RelatedFromImport` (viewmodels/recipe_form/related_from_import.dart): matchar namn mot egna recept
   (samma titelregel som `MissingPartMatcher`), håller valda id:n, länkar åt båda håll efter sparning
   (`linkRecipes`), fel loggas och ger inget avbrott. Ingen träff = inget band.
3. `RelatedFromImportBanners` (ett band per träff; tryck lägger/tar bort) i skriv-själv-vyn.
4. "Spara X som eget recept?" när en inskriven del är ifylld vid sparning: dialog, "Bara i <rätten>" / "Spara".
5. Texter sv+en, Semantics/48 dp, textskala 2,0, skärmbilder ljust/mörkt.

## Sammanfattning för Malin
När du importerar ett recept som säger "serveras med Pressgurka" och du har Pressgurka som eget recept,
visar appen ett band där du kan lägga den under Relaterade recept. När du skrivit in en saknad del för hand
frågar appen vid sparning om delen också ska sparas som eget recept.
