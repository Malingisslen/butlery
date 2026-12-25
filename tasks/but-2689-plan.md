# Importens dolda webbvy följer samma regler som resten av importen (BUT-2689, 2026-12-25)

Uppdrag: koordinatorn på Malins stående uppdrag. Repot är offentligt: PR, commits och
kommentarer säger vilken regel som gäller, inte vad som kunde hända utan den.

## Bygge

1. `lib/services/extraction/page_markup.dart` (ny): läser en webbvys sida. Ett
   skript ger adress och markup tillsammans, högst `RecipeWebSearch.maxPageLength` tecken.
   `WebScraper` (båda ställena) och `OriginalWebPage` använder den.
2. `lib/services/security/public_hosts.dart` (ny): `isBlocked` flyttas hit från
   `HttpContentFetcher` (som behåller ett anrop till den), plus kontrollen med namnuppslag.
3. `WebScraper`: varje steg en sida tar, och adressen den läses på, prövas med samma
   kontroll som första adressen, YouTube inräknat. Texten räknas bara om sidan står kvar på
   samma sajt när den lästs.
4. Spärr: arkitekturtest som nekar pluginets egna hämtande metoder i `lib/`.

Ingen vy, text, databas eller serverfunktion ändras.

## Verifiering

- Tester: tom sida, steg till och läsning på otillåten värd, tillåten värd följs, sida som
  byter sajt under läsningen. Storleksgränsen är provad genom att köra skriptet i Chromium.
- Varje nytt test rött när rättningen tas bort.
- Säkerhetsgranskning (firebase-backend-security) och commit-grindarna.
- Inte provat i en riktig webbvy; samma skript är provat i Androidemulatorn i del 8.

## Kort för Malin

När appen hämtar ett recept från en länk öppnar den ibland sidan i en dold webbläsare. Den
följer nu samma säkerhetsregler hela vägen. Inget ser annorlunda ut, och ingen kostnad
tillkommer.
