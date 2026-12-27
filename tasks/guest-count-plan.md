# Antalet gäster försvinner när något följer efter en punkt (BUT-2767)

Malins ja på att bygga, via koordinatorn 2026-12-27. Bara regler, ingen AI. Router: tier `single`
(Product Manager, Security Architect), inga high-stakes-träffar.

## Orsak
`normalize` gör `.`, `!`, `?` och radbrytning till mellanslag innan något annat läser önskemålet.
`party_reader.dart` delar i meningar på just de tecknen, men de är redan borta. "för 8. soy free" blir
"för 8 soy free", och ett tal som följs av ett ord räknas som ordets, inte gästernas. Med komma fungerar det.
Samma orsak ger fel tal: "bjudning på lördag för 8. Vi är fyra" ger 4, "Vi är fyra. Lördag är vi 10" ger 4,
och "för 3.5 personer" ger 5.

## Ändring
1. `parser/sentence_ends.dart` (ny, ren funktion): hittar i den skrivna texten efter vilka ord en mening
   slutar och vilka tal som är decimaltal, och sätter tillbaka tecknen i den tvättade texten.
2. `menu_constraint_parser.dart`: tar emot den skrivna texten och låter `eaters_reader.dart` köra de tre
   läsarna av antal. Allt annat (allergier, kost, rätter) får exakt samma text som i dag.
3. `party_reader.dart`: en mening som slutar delar som ett komma. Ett antal i samma del som dagen hör
   till den dagen, även när en annan dag nämns senare.
4. `eater_count_extractor.dart`, `eater_words.dart`: "Lördag. 8 personer" läses som förut; ett decimaltal
   är inget antal.
5. `count_reader.dart`: "20 min" är en tid, inte 20 rätter. Syntes först när antalet lästes i "för 8. 20 min".
6. Test i `party_wish_reader_test.dart` och `sentence_ends_test.dart`; rad V-298 i löftesboken.

7. Efter granskning (tre High): `parser/eaters_reader.dart` (ny). Den gamla läsningen av hela önskemålet
   gäller alltid för rätter, antal rätter, kost, allergier och allt som inte förstods. Från läsningen med
   meningarna isär tas bara vilka som äter, och bara när den säger mer om det. Inget jämförs längre mellan
   läsningarna, så inget krav och ingen rätt kan försvinna den vägen.

## Villkor
- Punkt efter en förkortning ("ca. 8", "kl. 18", "lör. 8 pers") avslutar ingen mening.
- "20 min.", "vecka 8.", "3.5", "3,5", "200 kr." är aldrig gäster.
- "Bjudning på lördag. Vi blir 8" läses fortfarande ihop, och ett nej i meningen före gäller fortfarande.
- Allergier, kost, rätter och frågor om allergi ska läsas som före. Kända skillnader gäller
  "20 min" och decimaltal.

## Kontroll
Före och efter på alla önskemål i facit plus genererade varianter med varje skiljetecken: inget antal som
lästes rätt försvinner, ingen allergi försvinner. Sedan testerna för tolken.

## Sammanfattning för Malin
Skriver man "bjudning på lördag för 8. Sojafritt" minns appen nu att det blir 8. Förut glömdes antalet så
fort något stod efter punkten. Det gäller även utropstecken och ny rad. Allergier läses som förut.
