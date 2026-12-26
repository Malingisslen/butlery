# BUT-681 del 1: den öppna receptlänkens server

Källa: `/mnt/project-files/but-681/plan.md`, godkänd av Malin 2026-12-26 ("Ja, bygg så"). Den här delen
bygger bara servern. Ingen skärm, ingen webbsida, inget som syns i appen.

## A. Val

1. **Tonåringar får skapa länkar** (Malin 2026-12-26). Kontrollen för profilrecept (`refusalFor`) nekar
   dem och återanvänds därför inte. Alternativet, bara vuxna, valde hon bort. Villkor: länken skapas
   aldrig av sig själv, inget namn visas, `noindex`, egna foton utan platsdata, går att stänga direkt,
   och policyn säger det innan spaken slås på.
2. **Adressen är `https://butlery.se/r/<kod>`.** Servern svarar med hela adressen, så att appen inte
   har en egen kopia. Själva vägen byggs i del 2. Alternativet `app.butlery.se/s/` kräver att appens
   sajt driftsätts, vilket publicerar den osläppta webbappen.
3. **Länken tas bort, inte bara stängs, när receptet raderas eller får medlemmar.** Då kan ett återställt
   recept aldrig få tillbaka en öppen länk. En spärrad länks rad står kvar, så att spärren gäller också
   ett återställt recept.
4. **Spärren är en egen lista** (`blockedBy`: `profile_hidden`, `account_closing`, `moderator`) bredvid ägarens `open`.
   Sidan visas bara när `open` är sant och listan är tom.
5. **Svagaste punkten:** en användare kan kopiera ett recept vars länk en moderator stängt och dela
   kopian. Då är vägen att dölja profilen, som spärrar alla länkar.

## B. Ordning

### PR 1: länken
- `recipe_links/{code}`: `ownerId`, `recipeId`, `open`, `blockedBy`, `createdAt`, `openedAt`.
  `users/{uid}/recipe_links/{recipeId}`: `code`, `open`, `blockedBy`, `createdAt`, `openedAt`.
  Regler: ägaren läser sin egen rad. Ingen klient skriver någon av dem eller läser `recipe_links`.
- `createRecipeLink({recipeId, reopenCode?})`: App Check, åldersintyg, moget konto, takt per minut och
  dygn, serverspak `system/config.recipeLinksEnabled` (saknas = av). I en transaktion: receptet finns
  hos anroparen, inga medlemmar, profilen finns och är inte dold, ingen radering pågår, inget grovt
  ord, inte spärrad. Redan öppen länk ger samma kod. `reopenCode` lika med den stängda kod raden bär
  öppnar den igen. Annars ny kod, och den gamla kodens dokument raderas.
- `closeRecipeLink({recipeId})`: frågar varken spak, ålder eller mognad. Att stänga går alltid.
- `syncPublicRecipe`: tar bort länken när receptet raderas eller får medlemmar, före den tidiga
  utgången, och bara om den öppnades före händelsen. Vanliga sparningar kostar inga läsningar.
- Två egna triggrar med `retry: true`, `onProfileHiddenStopLinks` och `onAccountClosingStopLinks`: när
  profilen döljs eller visas, och när en kontoradering begärs eller ångras, spärras eller frisläpps alla
  ägarens länkar efter läget nu och inte händelsens. Granskningen avrådde från `retry` på
  `onProfileUpdated`: en sen körning kan skriva ett gammalt namn över ett nyare.
- Ordfiltret som ren TypeScript, med ett test som läser Dart-listorna och kräver att de är lika.
- Kontoradering (steg och sond), dataexport (kod, recept, datum, av eller på, spärrad), nollställningens listor,
  registren i `docs/security/`.

### PR 2: anmälan
- Adminfunktionen `closeReportedRecipeLink({link, reason})`: slår upp koden, sätter `moderator` i
  `blockedBy` och skapar i samma transaktion en rad i `reports` (`contentType: recipe_link`,
  `moderatorAction: link_closed`) som går genom den vanliga stängningen med motivering, besked till
  ägaren och överklagan. En ändrad överklagan tar bort `moderator`. Anmälarens mejladress sparas inte.
- Adminvyn: ett fält för länken och skälet.

Raden i `reports` skapas redan stängd med `reporterId: null`, som `fileImageDecision` gör för bilder
(BUT-818), och beslutet skrivs direkt, eftersom `onReportDecision` bara lyssnar på uppdateringar.

Avvikelser i bygget (2026-12-26): länken slås upp och titeln visas innan moderatorn bekräftar. Stängningen räknas
som en varning, som andra beslut, och stängs en länk av misstag öppnas ärendet igen och avslutas utan åtgärd, trots att
det saknar anmälare. Öppnas ärendet igen avgörs det i den vanliga kön.

### Granskningens villkor för del 2–4 (2026-12-26)
- Del 2: sidan prövar själv, vid varje visning, att receptet finns och saknar medlemmar, att profilen finns
  och inte är dold, att ingen radering pågår och att texten saknar grova ord. `rel="nofollow ugc noopener"` och bara https på källänken, ingen egen CSP bredvid den som finns,
  funktionen ute före `hosting:web`, prov av `/`, `/s/x` och `/r/x`.
- Del 3: "Alla som har länken kan se receptet" visas för alla före första trycket. En inklistrad
  `/r/`-länk i appen hanteras medvetet (`ownLinkHosts` innehåller butlery.se).
- Del 4, före spaken: policy, villkor och DPIA rättade på båda språken, ett kort DPIA-stycke om
  minderåriga och öppen publicering, och svaret i Google Play om målgrupp.

Driftsättning: index behövs inte. Funktioner, sedan regler, efter avstämning med bjudningstråden.
Spaken förblir av till del 4.

## C. Mekaniskt
Konstanter, export i `index.ts`, taktgräns, testlistor.

## Verifiering
- Emulatorprov: skapa, samma kod igen, stäng, ångra, ny kod, tonåring, gäst, ny användare, någon
  annans recept, recept med medlemmar, dold profil, pågående radering, grovt ord, spärrad länk,
  spaken av.
- Radera och återställ ger ingen öppen länk. En sen raderingshändelse tar inte en nyare länk.
- Hävd spärr öppnar aldrig en länk ägaren stängt.
- En tonåring får länk men fortfarande inget recept på profilen.
- Regelprov: ägaren läser sin rad, ingen annan. Ingen läser eller skriver `recipe_links`.
- Kontoradering tar bort allt, och sonden hittar en kvarlämnad rad.

## För Malin
- Den här delen bygger motorn bakom länken. Inget syns i appen.
- Bara du själv kan göra ditt recept öppet, och du kan alltid stänga länken.
- Raderar du receptet, eller gör det gemensamt med andra, slutar länken att fungera. En inbjudan att
  bara läsa det stänger den inte.
- Tonåringar kan skapa länkar, som du valde.
- Döljer en moderator en profil stängs alla den personens länkar.
- Det du inte får än: webbsidan och delningsrutan. De kommer i nästa delar.
