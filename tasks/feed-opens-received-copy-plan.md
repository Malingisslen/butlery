# Flödet öppnar kopian man redan fått (BUT-2660, R-77)

Den som fått en kopia av en väns recept och trycker på samma recept i flödet får i dag frågan
"Be om receptet" igen. Med inbjudningarna på ska kopian öppnas i stället, eller det egna receptet om
kopian är sparad.

## Ändring
1. Ny `shared_content/received_copy_lookup.dart` (samma form som `shared_recipe_owner_lookup.dart`):
   raderna i `shared_content` med `copySenderId` = vännen, `originalRecipeId` = receptet och läsaren i
   `sharedToUserIds`, nyast först, högst 50. Nås via `FirebaseSharedRecipeRepository.receivedCopies`.
2. `SocialRecipeCoordinator.receivedCopiesOf`: tom lista när `copies` saknas (inbjudningar av), när
   receptet är ens eget och när läsningen misslyckas.
3. `received_copy_flow.dart`, `openReceivedCopyOf`: öppnar den nyaste läsbara genom `openReceivedCopy`.
4. `feed_tab.dart`: prövar det först när receptet självt inte går att läsa, före frågan.

Inget nytt fält, ingen regel, inget index (likhetsfilter slås ihop) och ingen serverändring.

## Villkor (routern: single; säkerhet, trust & safety, prestanda, arkitektur, analys)
- Läsaren är alltid den inloggade. Originalet öppnas inte. Reglerna prövas med exakt den frågan.
- En fråga per tryck, bara när receptet inte gick att läsa och inbjudningar är på.
- Blockerad (`holdSharesOnBlock` tar läsaren av raden) eller borttagen kopia hittas inte: man får fråga igen.
- En dold kopia ("Dölj" i Delat med mig) öppnas. Att fråga igen vore en återvändsgränd: ägarens ja ger
  samma rad (`already_there`), utan notis, och raden är fortfarande dold.

## Verifiering
Tester för uppslaget, koordinatorn (på/av/eget/fel) och flödet (kopia, sparad, flera versioner, ingen, av);
frågan i `app-list-queries-rules.test.ts`; `flutter analyze`; `node tools/check_loften.mjs`.

## Ångra
Återställ ändringen. Ingen data skrivs.

## För Malin
Har du redan fått en kopia av en väns recept öppnas den när du trycker på receptet i flödet, i stället
för att appen frågar om du vill be om det igen. Har du sparat kopian öppnas ditt eget recept. Gäller
först när inbjudningarna slås på.
