# BUT-681 del 2: sidan bakom den öppna receptlänken

Källa: `/mnt/project-files/but-681/plan.md` och skissen, godkända av Malin 2026-12-26 ("Ja, bygg så").
Villkoren kommer ur `tasks/but-681-del1-plan.md`. Funktionen förblir avstängd till del 4.

## A. Val

1. **Läsningar per visning.** Planen sade högst 2. Granskningen av del 1 krävde att sidan själv prövar
   profil och pågående radering vid varje visning, så en visning som inte ligger i cache läser 5 dokument
   (länken, receptet, profilen, två raderingsrader), plus spaken högst en gång i minuten per instans. En okänd
   kod läser 1, en kod med fel form 0. Alternativet, att lita på spärrlistan i länken, sparar 3 läsningar
   men visar receptet om en trigger dröjer.
2. **Spaken stänger också sidan**, så att allt kan stoppas på en gång om något går fel.
3. **En bild, 1200 × 630, för både sidan och chattarna.** Skissens foto har samma proportioner.
4. **Bara bildens adress är en andra väg.** Samma funktion och samma kontroller svarar på båda.
5. **Svagaste punkten:** en visning kan ligga kvar i cache i upp till 5 minuter efter avstängning (står i planen).

## B. Ordning

- `recipe-link-store.ts`: `readLinkedRecipe(db, code)` med alla kontroller, `recipeLinksOn` flyttas hit.
- `recipe-link-view.ts`: tillåtelselistan. Titel, tid, mängd, källans sajt, ingredienser, steg, delrecept som
  saknas, foto. Källans adress utan spårning, `http` utan länk.
- `recipe-link-html.ts`: HTML utan skript, all text escapad, Open Graph, `noindex`.
- `recipe-link-photo.ts`: förminskar fotot och tar bort platsdata med `sharp`, laddat först när det behövs.
- `recipe-page.ts`: `onRequest`, `invoker: public`, tillstånd för adress med frågetecken, samma svar för allt som
  inte finns, 5 minuters cache.
- `firebase.json`, sajten `web`: rewrite för `/r/**` och eget huvudblock (`noindex`, `no-referrer`). Ingen egen
  CSP: startsidans räcker och är redan strängast.
- `hosting/web/recept.css` och `delat-recept.png` (chattbilden när receptet saknar eget foto).
- `deploy-hosting-web.yml`: kräver de nya filerna och provar `/`, `/s/x` och `/r/x` efter driftsättning.

Beroende: `sharp` 0.35.6 (Apache-2.0, libvips LGPL-3.0 som eget bibliotek), körs hos oss, inga uppgifter lämnar projektet.

Driftsättning: funktionen före `hosting:web`. Aldrig `hosting:app`.

## C. Mekaniskt
Export i `index.ts`, testskript, löftesrader R-94 till R-98, arbetskartan.

## Verifiering
- Alla receptfält fylls med känd text: bara de tillåtna når sidan.
- Skript i namnet, främmande bilder, inskannade foton, `shared_`-foton och släktfoton når aldrig sidan.
- Avstängd, spärrad, raderad, påhittad och felskriven kod ger exakt samma svar. Dold profil, pågående
  radering, medlemmar, grovt ord och avstängd spak också.
- Bilden saknar platsdata. Läsningarna räknas.
- Emulator för hosting visar huvudena. Skärmbilder mot skissen, mörkt läge och 200 % text.
- Prov mot funktionen i testmiljön, och de verkliga huvudena på butlery.se.

## För Malin
- Den som får en länk ser receptet i webbläsaren, utan konto och utan app.
- Sidan ser ut som skissen du godkände, i ljust och mörkt läge.
- Ditt namn, allergier, betyg och anteckningar visas aldrig.
- Ett importerat recept visar varifrån det kommer, men aldrig sajtens bild.
- Stänger du länken kan sidan leva kvar i högst 5 minuter.
- Inget är påslaget än. Delningsrutan i appen kommer i nästa del.
