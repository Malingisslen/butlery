# Överlämning: BUT-2781 och BUT-2779

Koden ligger som patchar, inte inlagd, eftersom granskningarna inte hann bli klara. Mål för båda: ett
recept visas aldrig som fritt från något appen inte har läst, men utan onödiga varningar. Bara svenska
och engelska. Ta BUT-2781 först.

## BUT-2781: inklistrad lista utan mängder och rubrik

Lägg in: `git apply tasks/handoff/but-2781.patch` (kod, tester, plan, rad FO-85).

Klart: `_bareLists` i `text_import_strategy.dart` läser hela listan. Granskaren code-reviewer godkände de
slutliga filerna, och importproven nedan gick igenom på dem. Den hittade först, och rättat är:
- en engelsk lista föll bort när texten också hade en lista appen kände igen
- första varan föll bort när texten saknade receptnamn ("Senap", "Lax", "Honung")
- en text utan radbrytning kraschade importen

Återstår:
- granskning av testing-specialist och integration-reviewer, sedan PR
- känd lucka: en engelsk lista utan receptnamn tappar sin första vara
- fisk och bröd som bara står i titeln (forell, öring, ål, rödspätta, abborre, baguette, ciabatta,
  croissant) gör inte receptet osäkert; ordlistan finns i `dish_name_allergens.dart`, och tråden
  "Rätta småfelen i arbetsplanen" ändrar samma fil

Prova: `flutter test test/unit/services/import test/unit/services/parsing test/import_gate`.

## BUT-2779: okänd vara före en känd ("zhoug mjölk")

Lägg in: `git apply tasks/handoff/but-2779.patch`.

Klart: `words_before.dart` och ändringarna i `match_certainty.dart`. Mätt på receptsamlingen: lika många
recept lästa helt före som efter.

Återstår:
- `kTagGeneratorVersion` till 2.4.38 (2.4.37 hör till tråden "Testa hela appen med importrecepten")
- tester, och raderna i `.claude/rules/accepted-deviations.md` och `docs/architecture/ACCEPTED_DEVIATIONS.md`
  där BUT-2779 står som inte täckt
- `words_before.dart` i listan i `lib/services/CLAUDE.md`, plan i `tasks/todo.md`
- alla granskningar, sedan PR. Den får inte mergas utan koordinatorns klartecken

Prova: `flutter test test/unit/services/tagging`.
