# Skarpare andra fråga om överhoppade matrader (BUT-2609)

Bygger vidare på `tasks/ai-lines-plan.md`. Uppdraget kom 2026-12-27: den andra frågan svarade "recept" också för
tips, varianter, läsarkommentarer och andra recept på sidan. Flaggan `enable_ai_page_lines` är och förblir av.

## Steg
- [x] `functions/src/llm/page-lines.ts`: ny instruktion för den andra frågan med fler sorter (tips, kommentar,
      annat recept) som alla läses som "hör inte till", ny version av prompten. Okänt eller uteblivet svar är fortfarande "recept".
- [x] `lib/services/import/page_lines/page_noise_lines.dart` och `skipped_food_search.dart`: "forma köttbullar på 40 gram
      styck" säger vad en bit av rätten väger. Det frågas inte om, om sidan heter efter rätten. Andra varor frågas om som förut.
- [x] Tester för båda, löftesraderna FO-80 och FO-82, `docs/architecture/llm-versions.md`.

## Vad som inte ändras
Samma sidtext, samma modell, samma plats, samma svarstak och samma spärr mot "fri från" (`LeftOutFood`). Inget nytt
sparas. Villkoren från panelen i `tasks/ai-lines-plan.md` gäller därför oförändrade; ingen ny panel är sammankallad.

## Klart när
- [x] Två omgångar med riktiga svar genom appens kedja klarar uppdragets mål för rätt lästa sidor.
- [x] Ingen tappad vara och inget falskt "fri från" på de låsta sidorna.
- [x] Prövad på sidor som instruktionen inte skrevs efter: både rader som inte hör till och riktiga
      ingredienser som tagits bort ur listan för provet. Några få av dem kom inte tillbaka
      (siffror i projektmappen, `importjamforelse/resultat.md`); spärren mot "fri från" står kvar för sådana rader.
- [ ] Tester, analys och granskning gröna.
- [ ] Efter merge: funktionen till staging, grönt prov, sedan prod med ifyllt `functions_only`. Koordinatorn ger klartecken.

## Sammanfattning för Malin
När appen läser en receptsida med AI frågar den en gång till om matrader som blev över. Den frågan tog med tips och
kommentarer som om de vore ingredienser. Nu skiljer den på recept, tips, läsares kommentarer och andra recept.
Är den osäker tar den hellre med en rad för mycket än tappar en vara. Funktionen är fortsatt avstängd.
