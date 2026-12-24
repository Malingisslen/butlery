# Plan (2026-12-24): inställningar som skrivs över när de inte gick att läsa (BUT-2664)

Samma felklass som BUT-2650: en läsning misslyckas, koden fortsätter med standardvärden, och
nästa ändring sparar hela dokumentet.

## Fynd (alla inställningar per användare gicks igenom)
1. **Notisval och tysta timmar.** `NotificationPreferenceManager.getPreferences` svarar med
   standardvärden när varken servern eller telefonens kopia går att läsa. Sidan visar dem som
   användarens val, och nästa tryck sparar allt: bortvalda kategorier slås på igen.
2. **Butiker, butiksordning och varornas kategorier.** `getPreferences` i
   `FirebaseCategoryPreferencesRepository` svarar `null` både för "finns inte" och "gick inte
   att läsa". Nästa ändring skriver tomma listor över butikerna.
Säkra: allergier och kost, menyönskemål, fasta dagar, familjens profiler, integritetsval,
övriga fält i inställningarna (skriver ett fält, eller vägrar när läsningen misslyckats).

## Ändringar
1. `getPreferences` (notiser) kastar när inget gick att läsa. Notissidan har redan en felvy
   med Försök igen. Ämnesprenumerationerna hoppas över i det läget.
2. Kategoriernas repository kastar vid läsfel, `null` betyder bara "finns inte". Modulen
   fångar felet, är då inte laddad, läser om före nästa ändring och skriver inget om det
   också misslyckas. En läsning i taget.
3. "Ny butik" säger till när butikerna inte gick att läsa i stället för att stängas tyst.

## Villkor (Security Architect, Performance Engineer, Software Architect)
- Inga nya läsningar när läsningen lyckats. Inga fält, regler eller index ändras.
- Ett läsfel hindrar inte inköpslistorna från att laddas.
- Ett kontobyte under läsningen släpper aldrig in förra kontots val.

## Verifiering
Rött test först för båda felen, testerna för ändrade filer, analyze, granskarna.

## Kort för Malin
Om appen inte kunde läsa dina notisval eller dina butiker, och du ändrade en sak, kunde resten
nollställas. Nu ändras inget i det läget. Notissidan och "Ny butik" säger till;
att flytta en vara till en annan kategori kommer då inte ihåg till nästa gång.
