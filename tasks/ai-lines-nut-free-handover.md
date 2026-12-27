# Överlämning: falskt "Nötfri" på AI-vägen (BUT-2609), 27 dec

**Flaggan `enable_ai_page_lines` ska vara AV** (den finns inte påslagen i produktion).

## Felet
Prov i staging: en blogg utan receptdata, läst med AI, visades som "Nötfri" fast ett STEG säger att ris med
mandelflarn är gott till. Mandeln har ingen mängd och är ingen ingrediensrad.

Trolig orsak (inte kontrollerad i koden efter provet): spärren i `lib/services/import/page_lines/`
(`skipped_food_lines.dart`, `left_out_food.dart`) frågar bara efter matvaror i tillagningstexten när de har en
mängd. Det var en känd lucka när PR 2169 gick in.

## Klart
- Appdelen (PR 2169) och den nya samtyckestexten (PR 2176) är i main.
- Provet i staging är kört. Kedjan fungerar: samtycke, App Check och läget `pageLines`.

## Återstår
- Ingen rättningskod är sparad.
- Rätta: en matvara med allergen i steg, titel eller beskrivning, som ingen rad säkert har, ska hålla tillbaka
  "fri från" (`EmbeddedPartStatus.unread`), med eller utan mängd. Använd taggaren som `left_out_food.dart` gör,
  ingen ny ordlista. Lägg inte till den som ingrediensrad. Tester ända till allergiutslaget, svenska och engelska.
- Kontrollera om regelvägen (flaggan av) ger samma "fri från" för en allergen som bara står i ett steg.
- Sedan provet i staging igen.

## Köra om provet i staging
På Malins dator (C:\Butlery\butlery), emulator Pixel_9a, debugbygge med flavor staging. App Check kräver en
tillfällig debugnyckel i stagingprojektet (kräver Malins ja; ta bort den efteråt). Testkonto
test+emu1@butlery.se, lösenord i C:\Users\malla\.butlery\staging-emu-accounts.txt (villkoren godkända).
Slå på flaggan bara i staging och ta bort den efteråt. Fyra prov: blogg utan receptdata, receptsajt med data,
nej till AI, flygplansläge.

## Andra fynd från provet (inte rättade)
- Skalning 4 till 2 portioner: "2 to 3 carrots" visas som "1 to 3 carrots".
- "1 leek" visas som "½ leekar".
