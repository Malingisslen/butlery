# Överlämning: tre receptrader och sista märkena (BUT-2760, BUT-2758)

Skriven 2026-12-27. Koden ligger som patch i `three-rows.patch`, INTE som vanliga ändringar.
Repots granskningsspärr kräver granskning före kod-commit, och ingen ny granskning kördes
(tokens slut). Merga inte den här PR:en som den är.

## Så här tar du över
1. Ny gren från main (patchen är gjord mot b7946e149).
2. `git apply --index tasks/handover/three-rows.patch`
3. Granska (allergener), kör `bash tools/check_before_push.sh`, öppna en vanlig PR.
4. Efter merge och grönt staging: driftsätt `mergeOwnPantryIntoHousehold` till produktion
   (target=functions, functions_only ifyllt med bara den). Aldrig target all.

## Vad patchen gör
- Ägg- och mjölkvarningen tas bort på "coconut milk (400ml)", "soy milk, plain" och
  "1 white or yellow onion" (Malins ja på kort 2026-12-27). Raderna blir okända, aldrig "fri från";
  sojamjölk varnar för soja. Samma regel träffar liknande rader, t.ex. "white or brown sugar".
- "Lfri mjölk", "pasta MG", "2 dl (L) mjölk" täcks inte längre av vanlig vara.
- LF, NF och MF räknas som osäkra (kan betyda fetthalt), även i allergibedömningen.
- "pasta, ej glutenfri" och "mjölk, ej laktosfri" lästes som fria; nu okända.
- Taggversion 2.4.37.

## Testat
Efter att main (med BUT-2773) togs in: `flutter analyze` på lib/services och lib/utils utan fel;
testerna för taggning, ingredienser, inköp, textverktyg, ingrediensmatchning och arkitektur gick
igenom. Serverns `npm run test:pantry-identity` gick igenom före main togs in.

## Inte gjort
- Ingen kod-, test-, server- eller helhetsgranskning.
- `check_before_push.sh` är inte körd. Appen är inte provad.
- Agenten stoppades under en sista stickprovskontroll av rader med "plus".

## Kända rester
- "2 dl minus L pasta" läses som laktosfri mjölk, så den visas som glutenfri (fel åt farligt håll).
- "3 (L) tortillabröd", "2 (l) mjölk", "200 (g) mozzarella" tappar bokstaven, så vanlig vara täcker dem.
- "1 cup (L) mjölk" tappar bokstaven på lista och skafferi. "(ML)" läses som milliliter.
- Felvarningar kvar: "soy milk, vanilla", "white or dark chocolate", "1 white, yellow or red onion".
- BUT-2766 (citron på två rader) gick inte att återskapa; exakta rader behövs. <!-- claim-lint:ok radbeskrivning i ärendet, ingen räkning i repot -->
- Fler fynd utan ärende: `/mnt/project-files/helhetstest/kedja/fynd-utan-arende.md` (projektmappen).
