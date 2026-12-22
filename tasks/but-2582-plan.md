# BUT-2582: ta bort den döda statistikkanalen "voice"

Den gamla röstimporten togs bort i #1737. "Tala in" går genom receptformuläret och ingen
importväg har kanalen eller strategin `voice` längre. Värdena finns bara kvar i två listor som ska vara lika.

## Bedömningar
1. **Ingen väntan till ~20 januari.** En kommentar i Linear föreslog att vänta tills gamla rader
   gått ut (30 dagar). Det behövs inte: listorna i `log-parse-event.ts` används bara när en ny rad
   skrivs. Veckojobbet grupperar på den text som står i raden och ingen läsare kontrollerar den
   mot listorna. Alternativet, att vänta, kostar bara tid.
2. **Veckojobbets integrationstest behåller `voice` i sina testrader.** Det visar just punkt 1: en
   sparad rad med en borttagen kanal räknas fortfarande. Alternativet är att byta till `file`,
   lika strängt men utan det beviset.
3. **Svagaste punkten:** en gammal testversion av appen som ännu har röstimporten får sin
   statistikrad nekad av servern. Importen påverkas inte, och testgruppen har inte startat.

## Ändringar
- `functions/src/events/log-parse-event.ts`: bort ur `VALID_CHANNELS` och `VALID_STRATEGIES`.
- `lib/services/import/import_event.dart`: bort ur `ImportChannel` och `strategyIds`.
- `import_manager_parse_event_logging_test.dart`: "Voice Import" ska nu ge `unknown`, som varje
  okänt namn. Antalet kontroller är oförändrat.
- `parser_shadow_sampler_test.dart`: fallet gäller bara `file`.
- Orört: `shadow-compare-import.ts` (egen lista utan `voice`), sparade rader, databasregler.

## Villkor (routern: nivå "single", Data / Integrations Engineer)
- Appens och serverns listor är lika (`import_event_vocabulary_test.dart`).
- Övriga kanaler och strategier får samma id som förut. Ingen data raderas.

## Verifiering
- `flutter analyze` på de ändrade filerna.
- `flutter test` på `import_event_vocabulary_test.dart`, `import_manager_parse_event_logging_test.dart`
  och `parser_shadow_sampler_test.dart`.
- I `functions/`: `tsc --noEmit` och de tre `log-parse-event-*`-testerna.
- `tools/check_test_weakening.sh`.

## What this means in plain language
- Du märker ingen skillnad i appen. "Tala in" fungerar precis som förut.
- Vi städar bort ett gammalt namn i statistiken över hur recept importeras, som inget använder längre.
- Gammal statistik ligger kvar och räknas som vanligt. Inget raderas.
- Risken är liten: om något blir fel gäller det bara statistiken, aldrig receptet.
- Ändringen är lätt att ta tillbaka.
