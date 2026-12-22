# BUT-2621: rubriker som blev ingredienser och steg

## Orsak (läst mot den sparade sidan och koden 22 dec)
- Sidans JSON-LD listar gruppernas rubriker som vanliga strängar i `recipeIngredient`, och
  "Tomatsås" som ett eget `HowToStep`.
- Importen går först genom `SchemaOrgTier`, som bara läser JSON-LD och aldrig sidans HTML.
  `LineRoles` känner igen "Garnering" (ordlistan) men inte "Aubergine" och "Tomatsås".
- `KoketRecipeParser` körs först när det steget inte räcker. En rättelse där hade inte ändrat
  det här receptet, och `SchemaOrgRecipeExtractor` gör inga rubriker alls.

## Ändring
- Ny `lib/utils/recipe_html_headings.dart`: svarar vilka poster som sidan själv visar som
  rubrik. Alla villkor krävs:
  1. en `h2`–`h6` på sidan har exakt postens text,
  2. raden före rubriken är postens föregångare och första raden i listan under är postens
     efterföljare,
  3. ingen listrad på sidan har den texten.
- `lib/services/parsing/tiers/schema_org_tier.dart`: en post som `LineRoles` inte kan avgöra och
  som sidan visar som rubrik blir gruppens namn, om den också klarar rubrikreglerna med kolon.
  "Mjöl", "Mjölk", "Ägg" (BUT-1714, BUT-2242) förblir därför ingredienser. Samma bevis tar bort
  rubriker bland stegen.
- Gäller alla sidor, inte bara Köket: beviset är sidans uppbyggnad, inte klassnamn.
- Nödbrytaren för rubriker (`ingredient_section_capture`) stänger av även detta.

## Allergiregeln
Är något av villkoren inte uppfyllt står raden kvar som ingrediens.

## Utanför
- Stegens rubriker försvinner, de blir inte rubriker i receptet: webbimporten bär inga
  stegrubriker (`ParsedRecipe` har inget fält för dem). Så är det redan för Arla.
- Matchningen av ingredienser rörs inte.

## Verifiering
- Tester med påhittad sida (TV4:s villkor, ADR-0012: inget material från koket.se i repot):
  rubriker grupperas; rubriktext som också är rad står kvar; utan rubriker är allt oförändrat;
  gluten- och mjölkord står kvar; nödbrytaren.
- Den sparade sidan körs genom `SchemaOrgTier` lokalt, utanför repot.

## På svenska
Recept från Köket får rubrikerna "Aubergine" och "Tomatsås" som rubriker över sina ingredienser
i stället för som egna rader, och "Tomatsås" är inte längre ett steg. Är appen osäker på om något
är en rubrik eller en ingrediens står det kvar som ingrediens.
