# Räkna svaren på allergifrågan (Malin 2026-12-27, "Ja, räkna och publicera texten")

Mål: se om appen läser allergier och kost i veckans önskemål rätt. Bara antal per dag: hur ofta
frågan ställs och hur ofta svaret är ja eller nej. Aldrig vem, vad som skrevs, vilken allergi eller
kost, vilken vecka. Bara för den som sagt ja till statistik.

Router: tier "single", inga high-stakes-träffar. Villkor ur bedömningen
(`rakna-svaren-forslag.md` i projektmappen) är acceptanskriterierna nedan.

## Server
- [ ] `functions/src/analytics/usage-counter.ts`: callable `countUsage`, App Check, inloggad, ej gäst,
      högst 40 per dag och konto, räknat i minnet och aldrig sparat. Bara fasta värden: `question` = `allergyDoubt`, `answer` =
      `yes|no|none`. Okänt värde, fel typ eller extra fält nekas.
- [ ] Servern läser själv `users/{uid}/consent/current`; utan `purposes.analytics === true` skrivs
      inget. Svaret är tomt och lika oavsett om något räknades eller vilket svaret var.
- [ ] Skriver `analytics/allergyQuestions/daily/{UTC-dag}`: `asked`, `yes`, `no`, `date`. Inget
      användar-id, ingen hash, ingen klockslagstid. Inget i loggen om vem eller vad.
- [ ] Avstängningsknapp i koden, som kanalräkningen.
- [ ] Neutralt namn, eftersom anropsloggen bär IP-adress och annars avslöjar ämnet.

## App
- [ ] `UsageTallyService.countAllergyQuestion(answer)`: frågar samtycket först, kastar aldrig, väntas
      aldrig in av menyn.
- [ ] Anropas när en fråga stängts: ja, nej, eller inget svar (ändra önskemålet, stängd ruta).
- [ ] Admin, fliken med nya användare per kanal: frågan, ja och nej för 30 dagar, tal under 5 visas "<5".
- [ ] En misslyckad läsning av räkningen döljer inte kanaltabellen, och visas inte som noll.

## Text och beslut
- [ ] Policy 5.2 sv och en, ny version, exakt den text Malin godkände.
- [ ] Konsekvensbedömningen, avvikelserna (SUPERSEDES), löfteslistan V-295.

## Bevis
- [ ] Servertest: samtycke ja, nej, saknas; varje svar; fel typ; gäst; utloggad; gräns; dokumentets
      exakta nycklar; svaret lika.
- [ ] Apptest: samtycke styr anropet, fel sväljs, exakt innehåll; loopen räknar en gång per fråga;
      en hängande räkning fördröjer inte menyn.
- [ ] Admintest: summa, "<5", misslyckad läsning.
- [ ] `flutter analyze`, tsc, berörda sviter, App Check-listan, `tools/check_loften.mjs`.
- [ ] Efter merge: staging grön, `functions_only=countUsage` till prod, policyn publiceras.

## Kvar som är accepterat
- Plattformens anropslogg har IP-adress och tid, som för alla anrop, men inte konto eller svar.
- En egenbyggd klient med samtycke kan höja antalen upp till gränsen.

## För Malin
Appen räknar hur ofta allergifrågan ställs och får ja eller nej, per dag. Du ser antalen i
adminvyn. Ingen kan se vem som svarade eller vad frågan gällde. Den som inte sagt ja till
statistik räknas inte. Policyn får den mening du godkände.
