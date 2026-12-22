# BUT-2600: en minderårigs profil ska inte bli sökbar av sig själv

Malin 2026-12-21: "jag vill bara att det som enligt lag/polcies på google/apple krävs som
begränsningar för tonåringar faktiskt ska vara begränsningar". Inga hårdare gränser än så.

## A. Vad som krävs, och felet
- GDPR art. 25.2 (gäller alla storlekar): personuppgifter får inte som standard bli
  tillgängliga för ett obegränsat antal personer utan att personen själv valt det.
- DSA art. 28 undantar mikro- och småföretag. Google Play och Apple har ingen regel om att
  dölja 13–17-åringars profiler. Inget annat behöver alltså läggas till.
- Bekräftat fel: profilen skapas sökbar före åldersfrågan. Rättas den inte av appens sista
  steg (avbruten introduktion, appen dödad, offline) förblir tonåringen sökbar.
- Bekräftat fel åt andra hållet: `isMinor` räknas aldrig om, så en vuxen behåller
  tonårsgränserna för alltid.
- Beslut som behålls: en tonåring får själv slå på sökning (BUT-1454).
- Malin 2026-12-21 (kort): skyddet slutar vid nyåret EFTER 18-årsåret, eftersom bara
  födelseåret är känt. Hushållsveckans åldersregel (nyåret samma år) rörs inte.

## B. Ordning
1. `verify-signup-age.ts`: första gången åldern avgörs skriver samma transaktion
   `public_profiles.isSearchable`: false för minderårig och gäst. En vuxens värde rörs
   inte, eftersom appen annars visar motsatsen till servern efter en avbruten introduktion. Bara om profilen finns, aldrig vid omförsök, så ett eget val skrivs inte över.
2. Appen: en ny profil skapas inte sökbar (e-post, Google/Apple, okänt). När introduktionen
   avslutas i samma session och åldern är kontrollerad som vuxen skrivs true.
3. Gästuppgradering: oläst ålder räknas som okänd, inte vuxen.
4. Veckosteg som släpper `isMinor` när personen blivit vuxen. Sökbarheten ändras inte.

## C. Klart när
- Prov: minderårig med sökbar profil döljs i samma transaktion; en vuxens värde rörs inte; omförsök
  rör inte valet; gäst blir inte sökbar; ny profil är inte sökbar; veckosteget släpper bara
  vuxna och återskapar inget raderat konto.
- Staging: funktionerna driftsatta och körda, sedan produktion med namngivna funktioner.
- Inga regeländringar, inga nya läsningar i appen, en läsning per registrering.

## What this means in plain language
En tonåring som registrerar sig syns inte i sökningen om hen inte själv slår på det, även om
appen stängs mitt i. En vuxen syns i sökningen när introduktionen är klar. Stänger en
vuxen appen mitt i introduktionen står sökningen kvar som av, och reglaget visar det. Den som
fyller 18 slutar räknas som tonåring utan att göra något.
