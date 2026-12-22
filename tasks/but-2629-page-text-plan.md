# BUT-2629: sidtext som blev ingredienser, och sidor utan recept som sparades

## Orsak (mätt 22 dec mot den riktiga lasagnesidan)
- Sidan har JSON-LD, men bara `Article`, inget `Recipe`. `SchemaOrgTier` svarar därför inte och
  importen landar i `RuleBasedTier` (`UrlImportStrategy` Tier 1, `successfulTier: RuleBased`).
- Resultatet var 75 rader: 26 riktiga och 49 sidtext. Sidtexten är en restaurangguide och ett <!-- claim-lint:ok mätt 2026-12-22 mot den levande sidan -->
  receptfilter som ligger EFTER stegen, under rubriken "Fler recept!".
- `SwedishLineClassifier` märker "Adress: …" och "Alla" som titel. `ViterbiContextProcessor` drar
  sedan titelrader till "ingrediens" var de än står på sidan. Textvägen (`TextImportStrategy`)
  slutar läsa vid "Fler recept" (BUT-2455), men `RuleBasedTier` saknar ett slut på receptet.
- Sidor utan recept: textvägens spärr släpper igenom allt som har en ingrediens ELLER ett steg.
  Mätt: Aftonbladets förstasida blev ett recept (0 ingredienser, 20 steg), Konsumentverket ett
  med datum som ingredienser, Wikipedias "Lasagne" ett med innehållsförteckningen.
- "Början på sidans innehåll" var TV4-artikeln. Den ger i dag ingen träff (går till hjälpdialogen).
  "Bayonnel" är inte återskapad: källsidan är inte känd.

## Ändring
1. Ny `lib/services/import/parsers/page_text_rows.dart` (ren funktion): vilka rader som är sidtext.
   Ändrat efter granskningen: en rad tas bort bara när den själv känns igen som sidtext, aldrig
   för att ordlistorna saknar den eller för var på sidan den står. Det som känns igen:
   - hela raden är ett menyord, en knapp, en rubrik som avslutar recept eller en ensam siffra
   - kontaktrad ("Adress: …", "Webb: …", "@konto", "https://…")
   - "Namn:/Typ:/Plats: …" direkt ihop med en kontaktrad, och platsens namn ovanför
   - namnen mellan "Skribent" och "Visa alla författare"
   En rad med mängd står alltid kvar.
2. `swedish_line_classifier.dart`, `extractStructureFromSections`: frågar punkt 1. Både den
   regelbaserade och den neurala klassificeraren går genom den.
3. Ny `lib/services/import/parsers/recipe_evidence.dart`: håller en sida som lästs som löptext ett <!-- claim-lint:ok beskriver tröskeln i koden -->
   recept? Kräver minst två rader med mängd, eller ingrediensrubrik plus minst tre matrader och <!-- claim-lint:ok beskriver tröskeln i koden -->
   ett steg, eller matlagningssteg strax under "Gör så här" (BUT-1077 står kvar). Används i `url_import_strategy.dart` Tier 4 och 5. `rule_based_tier.dart` kräver för
   webbsidor samma sak. Nej betyder att nästa steg får försöka (AI, sedan hjälpdialogen, sedan
   "inget recept hittades"). Inget sparas av sig självt.
4. `recipe_parser_service.dart`: `parserVersion` höjs, annars svarar cachen med den gamla
   läsningen av samma sida.

## Allergiregeln
- En okänd rad står kvar, var den än står. En knapp eller annons mitt i receptet tar inte bort
  det som kommer efter.
- Kostnad: menyord som inte finns i listan, och skräp med matord, står kvar.

## Utanför
- Ihopslagning i inköpslistan (BUT-2630). Ingredienser inne i meningar (beslutat, byggs inte).
- Textvägens egen radtolkning, klistrad text och hjälpdialogen rörs inte.
- Redan sparade recept rättas inte.

## Verifiering
- Test med påhittad sida med samma uppbyggnad (påhittade namn och adresser), rött före rättelsen.
- Den riktiga sidan och cirka 30 andra sidor körs lokalt före och efter, utanför repot.

## Resultat (22 dec)
- Lasagnesidan: 75 rader före, 26 efter, alla 26 riktiga kvar. <!-- claim-lint:ok mätt 2026-12-22 mot den levande sidan -->
- 7 sidor utan recept som sparades före rättelsen: ingen av dem blir ett recept.
- 23 andra receptsidor: samma resultat som före.

## Öppna frågor
Inga som ändrar bygget.

## På svenska till Malin
När en receptsida saknar maskinläsbart recept läser appen hela sidan. Den slutade inte läsa när
receptet var slut, så en restaurangguide längre ner blev ingredienser. Nu tas adresser,
webbadresser och menyord bort. En rad som appen inte säkert känner igen som sidtext står kvar, så
en allergi inte försvinner den vägen; priset är att enstaka skräprader kan bli kvar. En sida utan recept blir inte längre ett recept. Då får AI-hjälpen försöka, och
annars säger appen att den inte hittade något recept.

## Stakeholder check (router tier: single, 2026-12-22)

Parsing integrity: when unsure the row stays; a sweep test keeps every allergen name in the register snapshot. Cost: a page without a recipe now goes on to the AI step, inside the existing AI limits and consent.
