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
  Posten lämnar ingredienslistan bara enligt allergiregeln nedan.
- Gäller alla sidor, inte bara Köket: beviset är sidans uppbyggnad, inte klassnamn.
- Nödbrytaren för rubriker (`ingredient_section_capture`) stänger av även detta.

## Allergiregeln
- Uppmätt före rättelsen: rubriken "Räkor" över "1 citron" och "dill" gav "fritt från" skaldjur.
  Med raden kvar blev det "innehåller".
- Ny `lib/services/parsing/heading_food.dart`: en rubrik lämnar listan bara när taggningen läser
  samma livsmedel ur en rad i rubrikens egen grupp ("Aubergine" över "4 aubergine"). Annars står
  den kvar som rad, och raderna under får ändå rubriken som gruppnamn.
- Raden läses med taggningens egen läsning, ingen allergenlista. En rad som erbjuder ett val
  ("räkor eller tofu") räknas inte.
- Sammansatta namn ("Tomatsås", "Räksås", "Ostsås", "Jordnötssås") står kvar som rader om ingen rad
  i gruppen är samma livsmedel. Att förleden finns i raderna räcker inte: registrets "Pepparsås"
  innehåller mjölk.

## Utanför
- Stegens rubriker försvinner, de blir inte rubriker i receptet: webbimporten bär inga
  stegrubriker (`ParsedRecipe` har inget fält för dem). Så är det redan för Arla.
- Matchningen av ingredienser rörs inte.

## Verifiering
- Tester med påhittad sida (TV4:s villkor, ADR-0012: inget material från koket.se i repot):
  rubriker grupperas; rubriktext som också är rad står kvar; utan rubriker är allt oförändrat;
  gluten- och mjölkord står kvar; nödbrytaren.
- `schema_org_heading_allergen_test.dart` kör import, uppslag mot registerkopian och taggning.
- Den sparade sidan körs genom `SchemaOrgTier` lokalt, utanför repot.

## På svenska
Recept från Köket får "Aubergine" och "Tomatsås" som rubriker över sina ingredienser, och
"Tomatsås" är inte längre ett steg. "Aubergine" försvinner som egen ingrediens. "Tomatsås" står
kvar även som ingrediensrad, eftersom appen inte säkert kan veta att en sås bara består av raderna
under. Den nya rubrikläsningen kan därför inte göra att ett recept med rubriken "Räkor" visas som
fritt från skaldjur. Rubriker som skrivs med kolon ("Räkor:") fungerar som förut.

Även kopplingen: `recipe_parser_service.dart` och `content_module.dart` skickar ingrediensregistret till tiern.
