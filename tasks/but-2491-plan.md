# "Har du hemma?", del 1: reglerna (BUT-2491)

Godkänd av Malin 2026-12-24 (kort "Ja, men utan 'Kanske hemma'"), projektplan utkast 4.
Intressenter: `tools/stakeholder_router.py` gav nivå `single`. Säkerhetsrollen har granskat
planen, även huset och det borttagna märket; fynden är villkor nedan.
Ordningsfel att nämna: regelfilerna (steg 1–3) ändrades innan den här filen skrevs.

## A. Beslut som gäller
- `addedAt` = senast köpt eller bekräftad. Saknas den är åldern okänd, aldrig "nu".
- Färskt räknas i 5 dagar, sedan köps hela mängden. Inget märke.
- Huset skriver i skafferiet också när "lägg köpta i skafferiet" är av.
- Bröd räknas som hållbart (standardval, planen nämner det inte).

## B. Steg
1. `PantryItem.addedAtKnown`; okänt datum skrivs inte tillbaka. Datum mer än ett dygn fram = okänt.
2. `food_keeping*.dart` + generatorn `tools/food_keeping_build.dart`: färsk eller hållbar.
3. `menu_shopping_merge.dart`, `recipe_pantry_check.dart`: avdraget, "Slut", `allAtHome`.
4. Avbockning: hållbart i krm/tsk/msk utan mängd; gammalt färskt eller passerat datum ersätts.
5. `haveAtHome` + Ångra; hopslagen skrivning av flera rader; viewmodelns `markAtHome`.
6. "Slut" tas ur skafferiet när listan skapas, före listan; Ångra lägger tillbaka.
7. "Hur gick veckan"-Ångra bär `addedAt` och `expiryDate` på tömda rader.
8. Mätning `pantry_have_at_home_tapped` (fanns, ålderklass), bara med samtycke.

Ingen ändring av `firestore.rules`, serverfunktioner, AI, flaggor eller vyer.

## C. Villkor ur säkerhetsgranskningen
- Huset höjer till hela BEHOVET (radens `origins`), inte till radens rest; annars kommer raden åter.
- Ångra återställer datum bara om raden har kvar samma `addedAt` som tryckningen skrev; en senare
  påfyllning behålls. En skapad rad tas bort bara om den är orörd.
- Ångra av "Slut" kräver att raden saknas, och bär med `previous`.
- Meddelandet väljs efter vilket skafferi som skrevs, inte efter listan. Policyn får en mening.
- Nekas Ångra i skafferiet kommer listraden ändå tillbaka, och det sägs.
- Saknad rad när uppkopplad: läs om och försök en gång. Frånkopplad: köas, känd gräns.
- Två som trycker samtidigt på samma hushållsrad kan båda skriva: accepterad avvikelse.

## Verifiering
Enhetstester på dag 5/6/14/15, skedmått, påfyllning, flera rader, Ångra (eget, hushåll,
veckogenomgång), tryck och sedan ny synk. Emulatorbevis för skrivningarna mot reglerna, vuxen
och tonåring. Simuleringen mot riktig kod. `flutter analyze`, löfteslistor, grindgranskningar.

## What this means in plain language
- Appen stryker bara det den har skäl att tro finns hemma.
- Färsk mat som köptes för mer än fem dagar sedan köps igen.
- Mjöl, salt och kryddor stryks utan att appen räknar tesked för tesked.
- Ett tryck på huset säger "det här har jag" och håller varan borta från listan.
- Säger du "Slut" försvinner varan ur skafferiet när listan skapas, och Ångra ger tillbaka den.
- Knapparna syns först med del 2; båda delarna ska ut i samma version.
- Trycker du på huset när du har ett hushåll hamnar varan i hushållets skafferi.
