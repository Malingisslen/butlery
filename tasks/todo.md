# Aktiv plan (2027-01-01): en överstruken rad i ett fotat recept märks i formuläret (BUT-2602)

Beslut: Malin 2027-01-01, kort "Hantera överstrukna rader i fotade recept?", svar "Markera raden, jag väljer".
Router: single, Data / Integrations Engineer och Creative Director.

Villkor (acceptans):
- [x] Data: appen tar aldrig bort eller skriver om en rad. Ingredienslistan, allergenbedömningen och det sparade receptet
  är desamma med och utan märkning. Ett fel i detektorn ger ingen märkning, aldrig en förlorad läsning
- [x] Data: är det oklart vilken av flera lika rader som är struken märks ingen av dem
- [x] Form: en lugn rad text under fältet, samma utseende som "Kunde inte läsas", ingen ny färg eller ikon,
  aldrig två besked som säger samma sak. Den försvinner när man ändrar eller tar bort raden

Så byggs det:
- [x] `lib/services/ocr/struck_ingredient.dart` (ny): hittar strecket i den gråskalebild telefonen läste (logiken från det
  tidigare försöket) och svarar med radnummer i texten i stället för att ta bort något
- [x] `ocr_extraction_service.dart`: bilden behålls tills läsaren svarat; `OCRResult.struckLines` följer med i cachen
- [x] `photo_page.dart`, `photo_import_read_mixin.dart`: radnumren följer sidan
- [x] `lib/services/import/struck_rows.dart` (ny): parar ihop strukna textrader med receptens ingrediensrader. Tål
  versaler, skiljetecken, radbrytning och importens egen städning, men kräver i övrigt samma text
- [x] `parsed_recipe.dart`: `struckRows`, bara i minnet (inte i `toJson`), så att det följer med genom
  `ParsedRecipeCache`, listan med flera recept och formuläret
- [x] `recipe_form_viewmodel.dart`, `ingredient_section_state.dart`, `recipe_backward_compatibility_mixin.dart`,
  `recipe_form_state.dart`, `sectioned_ingredient_list_builder.dart`: raden märks och avmärks som en oläst rad
- [x] Ny text på svenska och engelska, rad FO-86 i `docs/loften/formularet.md`
- [x] Tester: detektorn på ritade sidor, matchningen, hela vägen foto till märkt rad, samma lista med och utan märkning
- [ ] Granskning, PR

Gränser: bara telefonens egen läsning vet var på bilden orden står. Ett recept som läses av AI, ett återställt utkast och
ett foto som fyller en del i ett redan öppet formulär får ingen märkning. En struken rad utan mängd ("salt") hittas inte.
I listan med flera recept sparas ett recept med en struken rad inte direkt: det öppnas först (koordinatorns val
2027-01-01, följer av Malins svar).

För Malin: har du strukit en rad i ett recept du fotar står raden kvar, och under den står att den ser överstruken ut.
Du tar bort den själv om den inte ska med. Appen tar aldrig bort något åt dig. Det gäller när telefonen läser fotot
själv, inte när AI läser det.

# Aktiv plan (2027-01-01): fel efter granskningen (BUT-2735, 2734, 2742, 2602)

Router: single, Data / Integrations Engineer. Villkor: aldrig för lite på listan, aldrig falskt "fritt från".

- [x] BUT-2734: `week_list_reconciler.dart`: en rad svarar för sin egen dag och måltid, inte bara receptet
- [x] BUT-2735: skafferiet drar av det avbockade först, så köpet inte räknas en gång till för en annan dag
- [ ] BUT-2742: inklistrad text med "är utan X" ger inte "innehåller X"; kvar X okänt eller som förut vid tvekan (opus-builder)
- [ ] BUT-2602: delning når importen också när Android återställt appen; överstruken rad i foto
- [ ] Test per fel (alla 21 veckodagspar, båda bockordningarna), granskning, PR, koordinatorns klartecken

För Malin: inköpslistan ska aldrig visa för lite, "utan jordnötter" ska inte bli "innehåller", och det du delar till Butlery ska komma fram.

# Aktiv plan (2026-12-27): en lista utan mängder och rubrik ska läsas hel (BUT-2781)

Router: single, Data / Integrations Engineer.

- [x] `text_import_strategy.dart`: rader med bara varor under varandra är en lista när texten varken har
  mängder eller en ingrediensrubrik; titelraden, meningar och menyer blir ingen rad
- [x] `text_import_strategy.dart`: engelsk lista utan receptnamn (och sås/krydda som `Soy sauce`/`Sojasås` med
  saknad allergen) tappar inte första varan; upprepad engelsk vara tappar inte raden
- [x] `dish_name_allergens.dart`: `forell`, `öring`, `ål`, `rödspätta`, `abborre`, `baguette`, `ciabatta`,
  `croissant`, `tzatziki`, `sojasås`/`soy sauce` (gluten), `crab` och `oyster` inlagda (utan falska träffar på t.ex. `kål`, `skål`, `omröring`); `_extraBareFoods` täcker vanliga allergensåser utan träff i registret (`peanut sauce`, `jordnötssås`, `oyster sauce`, `crab sauce`, `krabbsås`, `sesamsås`, `fish sauce`)
- [x] Rubriker i pyntade bokstäver läses också i inklistrad text (`StyledLetters`, som redan finns)
- [x] Mätt före och efter: riktiga recept med mängderna borttagna, recepttexterna, de sparade sidorna
- [x] Tester, rad FO-85 i `docs/loften/formularet.md`
- [ ] Granskning, PR, koordinatorns klartecken

För Malin: klistrade man in ett recept där ingredienserna stod utan mängder kunde appen läsa bara en av
dem och visa receptet som fritt från resten. Nu läses hela listan.

# Aktiv plan (2026-12-27): "zhoug ur burken" och "senap plus zhoug" ska vara osäkra (BUT-2773)

Router: single, Data / ML Engineer (parsing & tagging). Villkor: versionen höjs, mätning före och efter.

- [x] `match_certainty.dart`: en träff räknas bara om raden har ett ord som säger vilken vara det är,
  inte bara dess förpackning eller form ("burk", "ring", "tub")
- [x] `plus_food.dart`, `ingredient_line_parts.dart`: "plus" före en vara läses som "och"; "plus lite till
  formen" lämnas som det är
- [x] `compound_head.dart`: "servering" och "garnering" är ingen falukorvsring
- [x] `words_beside.dart`: "cut into 4 slices" och "skivor / bitar" är ingen egen vara
- [x] Mätt före och efter på recepttexternas rader och hela recept
- [x] Taggversionen höjd, tester
- [ ] Granskning, PR, koordinatorns klartecken

För Malin: appen trodde att den kände igen en okänd vara när raden innehöll "burken", "till servering"
eller "plus", och kunde då visa receptet som fritt. Nu visas det som ej kontrollerat. Den varnar inte
längre för falukorv på rader som bara säger "till servering".

# Aktiv plan (2026-12-27): barnens matprofiler raderas när sista vuxna lämnar (BUT-2764)

Se `tasks/but-2764-plan.md`.

# Aktiv plan (2026-12-27): skarpare andra fråga om överhoppade matrader (BUT-2609)

Se `tasks/skipped-lines-plan.md`.

# Aktiv plan (2026-12-27): en okänd vara efter "och" ska göra receptet osäkert (BUT-2771)

- [x] `foods_beside_amount.dart`: ett okänt ord direkt efter en känd vara med mängd blir en rad, också
  med egen mängd; steg, redskap och beskrivningar (`words_beside_amount.dart`) blir ingen rad
- [x] Mätt på 121 recepttexter och deras steg utan lista: ingen ny varning
- [x] Tester genom import och taggning, FO-84 uppdaterad
- [x] Granskning, PR 2174, mergad 2026-12-27

För Malin: i "1 msk senap och zhoug" lästes zhoug inte, så receptet kunde visas som fritt. Nu visas
det som ej kontrollerat.

# Aktiv plan (2026-12-27): matlådor, laghistoriken och omröstningen på en bjudningsdag (BUT-2546, BUT-2761)

Se `tasks/but-2761b-plan.md`.

# Aktiv plan (2026-12-27): en rad med en mängd tappar de andra varorna (BUT-2754)

Se `tasks/but-2754-plan.md`.

# Aktiv plan (2026-12-27): räkna svaren på allergifrågan

Se `tasks/rakna-allergisvar-plan.md`.

# Aktiv plan (2026-12-27): minnas ett ja på allergifrågan i veckans önskemål

Se `tasks/allergisvar-plan.md`.

# Aktiv plan (2026-12-27): sex rättningar av bjudningen före påslag (BUT-2546, BUT-2761)

Se `tasks/but-2761-plan.md`.

# Aktiv plan (2026-12-27): bara vuxna godkänner ett barns matprofil (BUT-2751)

Se `tasks/but-2751-plan.md`.

# Aktiv plan (2026-12-27): AI pekar ut raderna på receptsidor utan receptdata, serverdelen (BUT-2609)

Se `tasks/ai-lines-plan.md`, del 1.

# Aktiv plan (2026-12-27): bara barn kan ha allergier i matprofil (BUT-2724)

Se `tasks/but-2724-plan.md`.

# Aktiv plan (2026-12-27): mat före listan i ett recept på en rad (BUT-2742)

Se `tasks/but-2742-plan.md`.

# Aktiv plan (2026-12-26): tre fel i inköpslistan för två veckor (BUT-2732)

Se `tasks/but-2548-plan.md`.
# Aktiv plan (2026-12-26): sidan bakom receptlänken (BUT-681 del 2)

Se `tasks/but-681-del2-plan.md`.

# Aktiv plan (2026-12-26): öppen receptlänk, servern (BUT-681 del 1)

Se `tasks/but-681-del1-plan.md`.

# Aktiv plan (2026-12-26): småfel från provet av 0.10.0 (BUT-2723)

Se `tasks/but-2723-plan.md`.

# Aktiv plan (2026-12-26): matbloggar, foton och inklistrad text efter prov 6 (BUT-2609)

Se `tasks/but-2609-bloggar-plan.md`.

# Aktiv plan (2026-12-26): de sista falska varningarna på engelska namn (BUT-2722)

Se `tasks/but-2722-plan.md`.

# Aktiv plan (2026-12-26): säkra falska varningar på engelska ord (BUT-2717)

Se `tasks/but-2717-plan.md`.

# Aktiv plan (2026-12-26): färsk pasta och ägg (BUT-2720)

Se `tasks/but-2720-plan.md`.

# Aktiv plan (2026-12-26): engelska ord som felaktigt läses som fria (BUT-2719)

Se `tasks/but-2719-plan.md`.
# Aktiv plan (2026-12-26): specialkost på matprofiler (BUT-2488 del 4)

Se `tasks/but-2488-del4-plan.md`.

# Aktiv plan (2026-12-26): äldre app och allergimärkningen (BUT-2709, BUT-2710)

Se `tasks/but-2709-2710-plan.md`.
# Aktiv plan (2026-12-26): Ta med nästa vecka, data och placering (BUT-2541)

Se `tasks/but-2541-plan.md`.

# Aktiv plan (2026-12-26): okänd ålder i skafferiet, borttagna taggar (BUT-2691, BUT-2690)

Se `tasks/but-2690-2691-plan.md`.

# Aktiv plan (2026-12-26): BUT-2696 surfplatta, se tasks/but-2696-plan.md

# Aktiv plan (2026-12-26): engelska "asparagus" varnar för fisk (BUT-2702)

Se `tasks/but-2702-plan.md`.

# Aktiv plan (2026-12-26): gruppsidans ruta för delade listor tas bort

Malin 2026-12-26, kort "Ta bort gruppsidans listruta, så att två rutor blir kvar?" ("Ta bort rutan").
Ändras: `group_shared_content_section.dart` (två rutor), `shared_content_card.dart` och
`group_shared_content_service.dart` (listgrenen bort), tre ARB-nycklar plus `labelUntitledList`,
berörda tester, rad MS-15/MS-33 i `docs/loften/mersocialt.md`, nya skärmbilder.
Orörda: regler, serverfunktioner, sparad data, radering och dataexport.
Kontroll: analyze, berörda tester, granskare, CI.
För Malin: gruppsidan visar rutorna för recept och menyer. Dagens inköpslistor påverkas inte.

# Aktiv plan (2026-12-26): valet som en gästs allergi kräver (BUT-2712)

Se `tasks/but-2712-plan.md`.
# Aktiv plan (2026-12-26): en ny telefon får bara de 100 senaste recepten (BUT-2707)

Se `tasks/but-2707-plan.md`.


# Aktiv plan (2026-12-26): recept utanför de 100 senaste försvinner (BUT-2705)

Se `tasks/but-2705-plan.md`.

# Aktiv plan (2026-12-26): rubriker som "Fyllning" från foto och inklistrad text

Se `tasks/rubriker-import-plan.md`.
# Aktiv plan (2026-12-26): rester som middag, del 2 (BUT-2540)

Se `tasks/but-2540-del2-plan.md`.

# Aktiv plan (2026-12-25): rester i förslaget, del 1 (BUT-2540)

Se `tasks/but-2540-plan.md`.

# Aktiv plan (2026-12-25): ta bort den gamla listdelningen under "Delat med mig"

Se `tasks/shared-list-removal-plan.md`.

# Aktiv plan (2026-12-25): fel från provet av Sök recept på nätet (BUT-2484)

Se `tasks/but-2484-prov-fixar-plan.md`.

# Aktiv plan (2026-12-25): tre äldre fel i menyn

Se `tasks/menyfel-plan.md`.

# Aktiv plan (2026-12-25): "vanligen fri" visas som fri

Se `tasks/vanligen-fri-plan.md`.

# Aktiv plan (2026-12-25): resten av de glutenfria varorna (BUT-2695 del 2)

Se `tasks/but-2695-del2-plan.md`.

# Aktiv plan (2026-12-25): vildsvin, majstortilla och glutenfritt bröd (BUT-2695)

Se `tasks/but-2695-plan.md`.

# Aktiv plan (2026-12-25): Storsparvecka del 1–3 (BUT-2495, BUT-2542)

Se `tasks/but-2495-plan.md`.

# Aktiv plan (2026-12-25): margarin visas som veganskt igen (BUT-2688)

Se `tasks/but-2688-vegan-plan.md`.

# Aktiv plan (2026-12-25): skicka rättelser utan namn (BUT-2483 PR 3)

Se `tasks/but-2483-pr3-plan.md`.

# Aktiv plan (2026-12-25): anpassa recept del 1, bytestabell och allergikontroll (BUT-2488)

Se `tasks/but-2488-del1-plan.md`.

# Aktiv plan (2026-12-25): rader som läses som fel mat (BUT-2692 del 2–4)

Se `tasks/but-2692-rader-plan.md`.

# Aktiv plan (2026-12-25): tom vy efter första inköpslistan (BUT-2687)

Se `tasks/but-2687-plan.md`.

# Aktiv plan (2026-12-25): matbyten som följer allergimärkningen (BUT-2692)

Se `tasks/but-2692-plan.md`.

# Aktiv plan (2026-12-25): importens dolda webbvy (BUT-2689)

Se `tasks/but-2689-plan.md`.

# Aktiv plan (2026-12-25): resten av raderna som visas som fria (BUT-2688)

Se `tasks/but-2688-rest-plan.md`.

# Aktiv plan (2026-12-24): "Har du hemma?", reglerna (BUT-2491 del 1)

Se `tasks/but-2491-plan.md`.

# Aktiv plan (2026-12-24): sök recept på nätet (BUT-2484 del 8)

Se `tasks/but-2484-del8-plan.md`.

# Aktiv plan (2026-12-24): ta bort "I säsong" från Hem

Malin valde "Ta bort" på kortet 24 dec (cmsg_01F5P6nMEdkertEC5ocVYr7S9bZgSmpnojEKqdu4iW8ToU). Ingen känslig del.

- [ ] Ta bort fliken och raden i discovery_shelves_widget.dart och mina_recept_view.dart
- [ ] Ta bort seasonal_hero_header/-service/seasonal_month, assets/seasonal, DI, pubspec, l10n, dimensionen
- [ ] Löfteslistan hem.md: HM-06 SKIPPAD, ny rad för beslutet
- [ ] Tester och spärrar gröna; veckomenyns "Passar säsongen" rörs inte

Kort för Malin: hyllan på Hem får två flikar i stället för tre. Inget annat ändras.
# Aktiv plan (2026-12-24): önskemålet förstår stavfel (BUT-2679)

Se `tasks/wish-slips-plan.md`.

# Aktiv plan (2026-12-24): höjda villkor måste godkännas för att fortsätta (BUT-2686)

Se `tasks/terms-must-accept-plan.md`.

# Aktiv plan (2026-12-24): bråk och spann blir en mängd vid import (BUT-2685)

Se `tasks/amount-import-plan.md`.

# Aktiv plan (2026-12-24): en äldre app skriver inte över ett nyare samtycke (BUT-2684)

Se `tasks/consent-version-never-lowered-plan.md`.

# Aktiv plan (2026-12-24): alla får frågan när villkoren höjs (BUT-2681)

Se `tasks/terms-raise-asks-everyone-plan.md`.

# Aktiv plan (2026-12-24): allergimärkningen, PR 2, vyerna (BUT-2483)

Se `tasks/but-2483-pr2-plan.md`.

# Aktiv plan (2026-12-24): säkra kort och nya rätter i veckoförslaget (BUT-2537)

Se `tasks/but-2537-sakra-kort-plan.md`.

# Aktiv plan (2026-12-24): importens luckor (BUT-2484 del 4)

Se `tasks/but-2484-del4-plan.md`.

# Aktiv plan (2026-12-24): vänsökning på alla namn, och Spara som sparar (BUT-2614)

Se `tasks/friend-search-save-copy-plan.md`.

# Aktiv plan (2026-12-24): hushållets sista löften (BUT-2561)

Se `tasks/hushallet-sista-rester-plan.md`.

# Aktiv plan (2026-12-24): ja till "vill se ditt recept" skickar en kopia (BUT-2660)

Se `tasks/recipe-share-request-copy-plan.md`.

# Aktiv plan (2026-12-24): butiker skriver inte över varandra mellan två telefoner (BUT-2669)

Fel: `savePreferences` skriver hela `users/{uid}/category_preferences/shopping`. `stores` är en
lista och byts ut hel även med merge, så en telefon med gammal kopia tar bort den andras butik.
Samma sak för `defaultCategoryOrder` och gamla värden i kartorna. Dessutom: nekas två
ändringar i rad går skärmen tillbaka till den första, som inte heller är sparad.

1. **Lagring.** `stores` blir en karta per butiks-id (`{namn, categoryOrder}`). Id:t börjar med
   tidpunkten butiken lades till, så sortering på id ger samma ordning som förut.
2. **Skrivning.** Ny modell `CategoryPreferencesChange`: en ändring, bara de fält den rör, skriven
   med `set(merge)`. Borttagen butik = `FieldValue.delete()` på dess id. En butiksordning skriver bara
   ordningen, så en butik som den andra telefonen tagit bort kommer inte tillbaka.
3. **Skärmen.** Modulen har det sparade plus ändringar som väntar på svar. Skärmen är det
   sparade med de väntande ovanpå; en nekad ändring tas ur raden, oavsett hur många som nekas.
   Samma fel fanns för en listas egen ordning (utan butik) och rättas på samma sätt.
4. **Gammal form.** Redan sparade butiker försvinner inte (koordinatorns krav 2026-12-24, i
   stället för att läsa listan som tom). Listan läses som förut, i samma läsning. Den första
   ändringen av en butik skriver alla gamla butiker till kartan i samma skrivning, och fortsätter
   göra det tills en sådan skrivning är bekräftad. Nekas en borttagning eller en ordning och nästa
   ändring sparas, lägger modulen tillbaka butiken eller ordningen i en egen skrivning (bara då).
   Att skicka de sparade raderna orörda går inte: då kommer en borttagen butik tillbaka när båda
   ändringarna godtas, vilket är det vanliga utan nät. Andra ändringar rör inte listan. Tas listans
   sista butik bort skrivs en tom post på dess id, eftersom ett `delete()` inte rör en lista.
   Kvar: en telefon som läste listan före den andras första ändring skriver sin gamla kopia av de
   gamla butikerna vid sin nästa butiksändring. En gammal butik den andra tagit bort kan då komma
   tillbaka, och en ordning den andra ändrat gå tillbaka. En ny butik från den andra finns kvar.
5. **Sent nej.** Nekas en köad ändring efter väntan ritas inköpsvyn om, och en listas ordning går
   tillbaka till den som lästes medan sparandet väntade.

Router: nivå "single", inga högriskträffar. Villkor, invikta av byggaren, ingen panel kallad:
- Säkerhet: sökvägen `users/{egen uid}` och `requireCurrentUserId` oförändrade; reglerna är
  ägarskap utan fältkrav och ändras inte; kontobyte under ett sparande lägger aldrig tillbaka
  förra kontots data. Exporten tar hela dokumentet, raderingen hela samlingen: kontrolleras.
- Prestanda: ingen ny läsning, ingen transaktion, ingen lyssnare. En skrivning per ändring.
- Arkitektur: Firestore bara i repot, modellen bär formen, modulens metoder behåller sina svar
  (BUT-2665:s besked är oförändrade).

Verifiering: rött test först (två telefoner mot samma dokument; två nekade i rad), sedan test för
ändrade filer och `flutter analyze`.

För Malin: lägger du till en butik på en telefon och ändrar en annan butik på en annan telefon
finns båda kvar. Butiker du redan har lagt in ligger kvar.

# Aktiv plan (2026-12-24): förslag hamnar i fel vecka (BUT-2670)

Orsak: kalendern tas bort medan förslaget räknas fram och när vyn byter läge. När den kommer
tillbaka ber den om innevarande vecka (`loadWeek(clock.now())`), så förslaget placeras där.

1. `WeeklyMenuPlanViewModel.loadShownWeek()`: läs veckan som redan efterfrågats, annars
   innevarande. Kalenderns och vyns start använder den. Inga nya läsningar.
2. `veckomeny_launch_flow.dart`: den extra läsningen av innevarande vecka behövs inte längre.
3. Spärr: flödestest (tom nästa vecka, Föreslå veckomeny) och ett test som nekar
   `loadWeek(clock.now())` utanför "Gå till den här veckan".

För Malin: förslaget hamnar i veckan du tittar på, och den här veckan lämnas orörd.

# Aktiv plan (2026-12-24): notiser till fel konto (BUT-2668)

Se `tasks/notification-recipient-plan.md`.

# Aktiv plan (2026-12-24): näringens öppna löften (BUT-2594)

Se `tasks/naringen-loften-plan.md`.
# Aktiv plan (2026-12-24): dela en kopia av ett recept (BUT-2660 del 12)

Se `tasks/recipe-invitations-slice12-plan.md`.

Känd lucka före påslag, inte byggd: `send-activity-digest.ts` och `compute-feature-retention.ts` räknar delningar på
`sharedByUserId` och ser inte skickade kopior (`copySenderId`).

Före påslag också:
- Integritetspolicyn 1.71 ska vara publicerad på webben (`deploy-hosting.yml` körs för hand).
- Prova i appen att den som fått en kopia kommer till den från flödet (byggt, `tasks/feed-opens-received-copy-plan.md`).

# Aktiv plan (2026-12-24): besked när en butik inte sparas, notisval mellan enheter

Se `tasks/last-preference-errors-plan.md`.

# Aktiv plan (2026-12-24): inställningar som skrivs över efter ett läsfel

Se `tasks/preferences-read-failure-plan.md`.

# Aktiv plan (2026-12-24): rättningar efter provet av receptsökningen (BUT-2628)

1. `importera_fran_arkiv_view.dart`: raden om vad sökningen gjorde rullar med recepten, och
   huvudet får högst hälften av höjden tangentbordet lämnar, så att knappen får plats.
2. `word_forms.dart`: "pasta" hittar inte currypasta, leverpastej eller pastöriserad mjölk.
3. Verifiering: ett test per rättning, mätningen mot de 620 sökningarna, granskarna.

För Malin: knappen i arkivet syns även med stor text, och "pasta" visar inte grytor som bara har
currypasta i sig.

# Aktiv plan (2026-12-23): BUT-2650, 2661, 2659, 2605 radering, export, samtycken

Se `tasks/erasure-export-consent-plan.md`.

# Aktiv plan (2026-12-23): kvarvarande notisfel

Se `tasks/notisrester-plan.md`.

# Aktiv plan (2026-12-23): delade inköpslistan klar (V-170, BUT-2639, återställd rad)

1. V-170: pilen vid rubriken i delade listvyn öppnar samma listväljare som Inköp
   (`list_picker_sheet.dart`, med "Ny lista"); delad lista byter vy, övriga öppnar Inköp.
   Kategoriraderna fälls ihop som i vanliga listan.
2. BUT-2639: "citron, finrivet skal"/"smör, rumsvarmt" slås ihop, "3 ägg" + "2 st ägg" summeras,
   test för avbockad städad vara mot skafferiet.
3. Återställd rad i egen lista får inte ligga kvar under "Återställ varor".
4. Verifiering: tester för ändrade filer, analyze, granskare enligt grinden, löftesraden V-170.

# Aktiv plan (2026-12-23): inbjudan till recept, app-planens del 2 (grupper på servern)

Se `tasks/recipe-invitations-app-plan.md`, avsnitt A2 och C del 2.

# Aktiv plan (2026-12-23): designsvaren Socialt, inloggning, familjens betyg

Se `tasks/design-social-login-plan.md`.

# Aktiv plan (2026-12-23): inbjudan till recept, del 1–3 servern

Se `tasks/recipe-invitations-server-plan.md`.

# Aktiv plan (2026-12-23): BUT-2559 och BUT-2528 prisklasser och taggnamn

Se `tasks/but-2559-2528-plan.md`.

# Aktiv plan (2026-12-23): Hem efter designsvaren

Se `tasks/hem-utseende-plan.md`.

# Aktiv plan (2026-12-23): BUT-2628 säg varför få rätter passar

Se `tasks/but-2628-why-few-plan.md`.

# Aktiv plan (2026-12-22): BUT-2648 pingen tas bort ur appen

Se `tasks/but-2648-plan.md`.

# Aktiv plan (2026-12-22): BUT-2643 och BUT-2642 delning av listor och recept <!-- claim-lint:ok ticket ids, not a count -->

Se `tasks/but-2643-sharing-plan.md`.
# Aktiv plan (2026-12-22): BUT-2647 lagat utan foto i vänners flöde

Se `tasks/but-2647-plan.md`.

# Aktiv plan (2026-12-22): BUT-2553, BUT-2554 och BUT-2560 önskemål som gav tom meny eller krasch <!-- claim-lint:ok ticket ids, not a count -->

Se `tasks/but-2553-wish-plan.md`.

# Aktiv plan (2026-12-22): BUT-2644, BUT-2645 och BUT-2646 notiser och kontobyte <!-- claim-lint:ok ticket ids, not a count -->

Se `tasks/but-2644-notiser-kontobyte-plan.md`.

# Aktiv plan (2026-12-22): BUT-2636 korta ingrediensrader som försvinner vid import

Se `tasks/but-2636-short-rows-plan.md`.

# Aktiv plan (2026-12-22): BUT-2637 receptförslag håller isär allergivaror

Se `tasks/but-2637-plan.md`.

# Aktiv plan (2026-12-22): BUT-2632 och BUT-2633 rader som försvann vid import <!-- claim-lint:ok ticket ids, not a count -->

Se `tasks/but-2632-dropped-rows-plan.md`.

# Aktiv plan (2026-12-22): BUT-2631 allergivaror hålls isär

Se `tasks/but-2631-plan.md`.

# Aktiv plan (2026-12-22): BUT-2629 sidtext som blev ingredienser

Se `tasks/but-2629-page-text-plan.md`.

# Aktiv plan (2026-12-22): BUT-2609 recept från YouTube via officiella tjänsten

Se `tasks/but-2609-plan.md`.

# Aktiv plan (2026-12-22): BUT-2625 AI läser inklistrad text utan ingredienser

Se `tasks/but-2625-paste-ai-plan.md`.

# Aktiv plan (2026-12-22): BUT-2625 loggning av inläsning utan ingredienser

Se `tasks/but-2625-logging-plan.md`.

# Aktiv plan (2026-12-22): BUT-2625 AI-reserven för länkimport

Se `tasks/but-2625-ai-reserve-plan.md`.

# Aktiv plan (2026-12-22): BUT-2582 bort med statistikkanalen "voice"

Se `tasks/but-2582-plan.md`.

# Aktiv plan (2026-12-22): BUT-2621 rubriker som blev ingredienser

Se `tasks/but-2621-plan.md`.

# Aktiv plan (2026-12-22): BUT-2611 sparande och ihopslagna rader

Se `tasks/but-2611-plan.md`.

# Aktiv plan (2026-12-21): Veckomenyns sista löften (BUT-2592)

Se `tasks/veckomenyn-sista-plan.md`.
# Aktiv plan (2026-12-21): BUT-2600 minderårigas profiler

Se `tasks/but-2600-plan.md`.

# Aktiv plan (2026-12-21): BUT-2590 lösenordskontroll på obekräftat konto

Se `tasks/but-2590-plan.md`.

# Aktiv plan (2026-12-21): Fynd från telefonprovet

Se `tasks/telefonprov-fynd-plan.md`.

# Aktiv plan (2026-12-20): Ikväll-förslaget rangordnas efter färskvaror

Se `tasks/hem-fardskast-plan.md` (Malin 2026-12-20 23.04, kort "Rangordna efter färskvaror").

# Aktiv plan (2026-12-20): Hem och Kokböcker enligt decemberbesluten

Se `tasks/hem-kokbocker-plan.md` (tråden "Bygg Hem och Kokböcker enligt decemberbesluten").

# Aktiv plan (2026-12-19): BUT-2581 listfrågor i dataexporten

Se `tasks/but-2581-plan.md` (tråden "Rätta dataexporten för egna veckor").

# Aktiv plan (2026-12-19): Ett schemajobb per miljö (kostnadsstädning)

Se `tasks/scheduler-tick-plan.md` (tråden "Sänk kostnaderna i Google Cloud och Firebase", Malin ja 19 dec).

# Aktiv plan (2026-12-16): Hela designsystemet modulärt

Se `tasks/design-modular-plan.md` (tråden "Gör hela designsystemet modulärt"; skiva 1 klar i #1591, nu skiva 2/3: kantbredd som token).

# Aktiv plan (2026-12-16): BUT-2499 del G2, fliken Näring i adminvyn

Se `tasks/but-2499-adminvy-plan.md` (godkänd av Malin 16 dec 19:27). Del 1 byggs först.

# Aktiv plan (2026-12-12): Receptsidan skiva 4, PR 2 timers A+C

Se `tasks/spar-b-skiva4-2-plan.md`.

# Aktiv plan (2026-12-12): Receptsidan skiva 4, PR 1b (spår B)

Se `tasks/spar-b-skiva4-1b-plan.md`: röd förslagsrad med färdigt byte, ny bytesmodul. Skiva 4 i stort: `tasks/spar-b-skiva4-plan.md`.

# Tidigare: Receptsidan skiva 4 (spår B)

Se `tasks/spar-b-skiva4-plan.md` (tråd "Bygg skiva 4 av receptsidan"). Beslut 2026-12-12: se Open questions i planen.

# Aktiv plan (2026-12-09): Spår B receptsidan

Se `tasks/spar-b-recept-plan.md` (spår B, tråd "Bygg receptsidan").
# Aktiv plan (2026-12-14): Hushållet del 3b (BUT-2561, delade samlingar)

Se `tasks/hushallet-del3-plan.md` (kopia av /mnt/project-files/hushallet/del3-plan.md, utkast 5, panel klar 9 dec). Malin 14 dec: bygg klart del 3 och slå sedan på flaggan (kort: efter del 3).

# Aktiv plan (2026-12-06): Hushållet del 0a (BUT-2558 + veckans serialisering)

Se `tasks/hushallet-del0-plan.md` (huvudplan /mnt/project-files/hushallet/plan.md). Malin godkände plan och skiss 6 dec ("kör"); koordinatorn startade bygget.

# Aktiv plan (2026-12-05): inbakade delrecept, del 3 (BUT-2518/2519)

Se `tasks/lankade-recept-del3-plan.md` (del 2: `tasks/lankade-recept-del2-plan.md`) (huvudplan `tasks/lankade-recept-plan.md`). Malin godkände mockupen 5 dec; koordinatorn gav klartecken för del 2.

# Aktiv plan (2026-11-25): BUT-2486 matlådor, del 6 (lådor som luncher i veckoförslaget)

Se `tasks/but-2486-del6-plan.md` (kopia i /mnt/project-files/plans/but-2486-del6-lador-i-forslaget-plan.md). Malin valde via kort 2026-11-25: dagar i önskemålen, kyl och frys, kylens lådor högst 5 dagar; mockupen godkänd 23:17; koordinatorn gav klartecken samma kväll.

# Aktiv plan (2026-11-24): BUT-2486 matlådor, del 5 (lådor i kyl och frys)

Se `tasks/but-2486-del5-plan.md`. Malins beslut via kort 2026-11-24 (lådor i kyl/frys, automatisk in/ut som går att rätta, förslag efter matlagning); full panel klar (ADR-0045).

# Aktiv plan (2026-11-24): BUT-2494 allergipåminnelse på inköpslistan

Se `tasks/but-2494-plan.md` (gällande spec överst). Malin valde B (delade val i hushållet) och godkände mockupen; koordinatorn gav klartecken 2026-11-24; intressentgranskning (full panel) och /review-plan utan röda fynd. Öppet hos Malin: barnprofiler och rutans text (kort), policytexten före merge.

# Aktiv plan (2026-11-24): BUT-2486 matlådor, del 1 (datadelen)

Se `tasks/but-2486-del1-plan.md` (kopia i /mnt/project-files/plans/but-2486-del1-plan.md). Malin godkände mockupen och bygget (via koordinatorn 2026-11-24).
# Aktiv plan (2026-11-23): BUT-2522 veckomall, del 1 (hela veckor)

Se `tasks/but-2522-plan.md` (kopia i /mnt/project-files/but-2522/bygg-del1-plan.md). Malin godkände bygget 2026-11-23 ("låt en fable kolla på planen sedan bygg"), mockupen godkänd samma dag.

# Aktiv plan (2026-11-22): byt serverns AI-bibliotek till `@google/genai`

Se `tasks/genai-migration-plan.md` (kopia i /mnt/project-files/ocr/genai-bytesplan.md). Beslut av Malin via kort 2026-11-22 23:27 ("Ja, som eget steg nu"); panelen (sex roller) godkände med villkor 2026-11-22, villkoren står i planen.

# Aktiv plan (2026-11-22): omfråga när ett fotorecept saknar ingredienser

Se `tasks/ocr-ingredient-retry-plan.md` (kopia i /mnt/project-files/ocr/ingrediens-omfraga-plan.md). Beteendet och kostnaden godkända av Malin via kort 2026-11-21 14:29 ("Ja, i ett senare steg"); panelen (sju roller) godkände med villkor 2026-11-22, villkoren står i planen.

# Aktiv plan (2026-11-21): BUT-2512, misslyckat borttag vid kontoradering ska aldrig vara tyst

Se `tasks/but-2512-plan.md` (kopia i /mnt/project-files/lansering/but-2512-plan.md). Godkänd av Malin via kort 2026-11-21 13:05 UTC ("Ja, bygg enligt planen").

# Aktiv plan (2026-11-12): BUT-2329, spara textkopian längre i allvarliga ärenden

Se `tasks/but-2329-plan.md`. Godkänd av Malin via kort 2026-11-12.

# Aktiv plan (2026-11-12): BUT-2110, ta bort chattens extra deltagarlista

Se `tasks/but-2110-plan.md`.

# Aktiv plan (2026-11-12): BUT-1517, skydd mot fusk i Butlery-betyget (C9)

Se `tasks/but-1517-plan.md`. Godkänd av Malin 2026-11-12 ("kör"); korten om röstborttagning och titlar körs på rekommenderat svar tills hon väljer.

# Aktiv plan (2026-11-07): BUT-2399, dela inköpslista = alltid inbjudan

Se `tasks/but-2399-plan.md`.

# Aktiv plan (2026-11-04): BUT-2502 fel 4, falskt fel efter Google-inloggning

Se `tasks/but-2502-google-plan.md`.

# Aktiv plan (2026-11-02): BUT-1508 dataexport, kontoradering, taggredigering

Se `tasks/but-1508-gdpr-plan.md`. Grupp 3-planen nedan är mergad (#1155).

# BUT-1508 svepet, grupp 3: familj, hushåll och allergidata (2026-11-02)

Del av Malins godkända svep ("Gör hela svepet", 2026-10-21) och gruppindelningen i
`/mnt/project-files/svepet/grupper-efter-omgang-30.md`. Router: tier single (kört 2026-11-02).
Granskare: code-reviewer, testing-specialist, integration-reviewer, plus
firebase-backend-security eftersom stigen bär barns allergidata.

Regel för allt nedan: beteendet ska vara EXAKT som i dag. Varje `tryGet` (får saknas) blir
en closure som läses vid anropet, inte vid konstruktion, så "inte kopplad" ger samma utfall
som nu. Varje `get` blir ett konstruktorargument som DI-modulen fyller.

- [x] 1. Ny `HouseholdLinks` (lib/services/family/household_links.dart): closures för
      flaggtjänsten, hushållsrepot, matgästrepot, rostern, HouseholdService,
      allergendelningsrepot och inloggad användares id (PermissionService-handtaget).
      `householdLinksFromLocator()` i lib/core/di bygger den av `ServiceLocator.tryGet`
      (samma mönster som `ServiceLocator.tryGet<UserService>` i collaboration_module).
- [x] 2. `ActiveHousehold.resolve`, `PresentDinerPrefsResolver`, `MealDislikesResolver` tar
      länkarna. Anropare (menygeneratorn, måltidens allergenomfång, veckomenyn,
      placering, manuell tillägg, hushållsfiltrets ruta) skickar `householdLinksFromLocator()`.
- [x] 3. `HouseholdService`, `HouseholdRosterService`, `FamilyRatingService` får sina
      beroenden i konstruktorn (social_module bygger dem); `NutritionService` får en
      obligatorisk `currentUserId`-closure.
- [x] 4. Ratchet-raderna sänks/tas bort; tester byggs om med lockbete i lokatorn och ett
      vittnestest per konstruktionsställe (förstörningskoll: ta bort överlämningen, testet blir rött).
- [ ] 5. `own_allergen_share_mirror` kräver ändring i `user_service.dart` (grupp 2:s fil):
      görs bara om grupp 2 är mergad när resten är klart, annars lämnas raden till sista omgången.
- [x] 6. format, analyze, bred testkörning, granskare en i taget, PR med auto-merge.

Sammanfattning för Malin: ingenting syns i appen. Koden för familj, hushåll och barnens
allergier får sina delar skickade till sig i stället för att leta upp dem själv, så den kan
testas säkert. Allergifiltret ska bete sig exakt som i dag, och testerna bevisar det.

# Malins svar 2026-10-31: rad utan mängd mot skafferiet, och portioner som källan inte anger

Malin svarade på beslutskort i tråden 2026-10-31 07:54 (frågorna 2 och 4 i
`/mnt/project-files/steg3/fragor-till-malin.md`).

- [x] 1. Fråga 2 = B: en rad utan mängd ("salt") räknas som täckt av skafferiet när varan
      finns och inte gått ut. En ändring i `MenuShoppingMergePlanner._deduct`, som både
      veckolistan och receptknappen (`toBuy`) går igenom. Utgången vara ger fortfarande
      "Kolla datum".
- [x] 2. Fråga 4 = A: parsningsnivåerna (schema.org, sajtkonfig, regelbaserad, AI-nivån)
      sparar inga portioner när källan inte anger några, i stället för en gissad 4:a. De
      returnerar `FieldResult.failed` som de redan gör för tid. `kDefaultPortions` tas bort.
      Risk: kvalitetspoängen sjunker med portionsfältets vikt (0,10 × låg säkerhet) för sådana
      recept. Golden-testerna för parsning körs för att se om nivåvalet ändras.
- [ ] 3. Tester per punkt, `flutter analyze`, grindarna, PR med auto-merge.

Utanför: kalkylarksimporten (`spreadsheet_recipe_mapper`) sätter fortfarande 4. Den är en egen
importväg som frågan inte gällde.

Sammanfattning för Malin: har du salt hemma och receptet bara säger "salt" hamnar det inte på
listan. Ett recept från en sajt eller inklistrad text som inte säger hur många portioner det
ger sparas med tomma portioner, så du fyller i dem själv om du vill.

# Kärnflöde steg 5D: täckningskrav, osäkra taggar och omtaggning

Del av den godkända steg 5-planen (`/mnt/project-files/steg5/plan.md`, 5D; Malins beslut 5
2026-10-30, "kör" 21:45). Bygger på 5C (#1077). Regeln följer Drive-arket "Butlery TagRules
v1.0", fliken CoverageConfig, kolumnen `vid_osäkerhet`, och testfallen COV-05/COV-06.

- [x] 1. Protein under 80 % täckning: bara proteintaggar som en huvudingrediens ger
      ("sätt ändå om tydlig huvudingrediens"). Över gränsen som i dag.
- [x] 2. Kök under 60 %: ingredienserna ger inga poäng; titel och receptets eget kök
      (schema.org) räcker fortfarande ("italiensk sätts ej" vid pasta + tomat + två okända).
- [x] 3. Stämning/praktiskt under 60 %: taggar som bygger på att något SAKNAS bland
      ingredienserna (frysbar, meal-prep: inget som inte tål frysning) sätts inte. Taggar som
      bygger på något som FINNS sätts på tillgänglig info, som Drive säger.
- [x] 4. Receptdetaljens taggruta visar "Osäkra taggar, X ingredienser okända" när täckningen
      är under 80 % och minst en ingrediens är okänd. Bara i detaljen.
- [x] 5. `kTagGeneratorVersion` 2.3.0 → 2.4.0, en gång, så appen taggar om alla recept med
      steg 5A–5D.
- [x] 6. Tester per punkt, `flutter analyze`, grindarna, PR med auto-merge.

Sammanfattning för Malin: när appen inte känner igen alla ingredienser i ett recept blir den
försiktigare. Under 80 % kända ingredienser sätts bara proteintaggar för det receptet faktiskt
är byggt på, och under 60 % gissar appen inte kök utifrån ingredienserna eller lovar "frysbar".
Receptet visar då "Osäkra taggar, 3 ingredienser okända" vid taggarna. Till sist taggas alla
dina recept om automatiskt med allt nytt från steg 5.

# Kärnflöde steg 3B-2b: receptrader och inköpsrader får ingrediens-id

Del av den godkända steg 3-planen (`/mnt/project-files/steg3/plan.md`, 3B punkt 2–4; Malin "kör"
2026-10-30 21:00). Bygger på #1073. Ingen omskrivning av lagrade recept eller listor.

- [x] 1. `IngredientRepository.idsForKey`: alla ingrediens-id vars namn eller alias har den
      nyckeln. Indexet behåller dagens vinnare (taggningen ändras inte) men minns krockarna.
- [x] 2. `IngredientIdResolver` (ny, `lib/services/ingredients/`): id till en receptrad bara när
      radens namn, eller namnet utan märke, är exakt ett namn eller alias för exakt EN global
      ingrediens. Tvetydigt, okänt, sammansatt ("salt och peppar") eller bara likt → inget id.
      Användarens egna ingredienser används inte: ett recept kan delas, ett privat id ska inte följa med.
      Läser ingrediensernas minnescache, ingen extra Firestore-läsning.
- [x] 3. `RecipeIngredient.ingredientId` (valfritt fält, sparas bara när det finns). Sätts när ett
      personligt recept skapas, redigeras eller kopieras, före taggningen.
- [x] 4. `UnifiedShoppingItem.ingredientId`. Veckolistan bär id:t från receptraderna (raderna som
      slås ihop behåller id:t bara när alla som har ett är överens); receptknappen likaså.
      GDPR-exportens fältlista får fältet.
- [x] 5. Skafferiet räknar en rad som samma vara när id:na är lika ELLER namnen är samma som i dag:
      veckolistans avdrag, receptknappens avdrag och "köpt" till skafferiet.
- [x] 6. Tester per punkt, `flutter analyze`, grindarna, PR med auto-merge.

Sammanfattning för Malin: varje ingrediensrad i ett recept, och varje rad på inköpslistan, kommer
ihåg vilken vara i ingrediensdatabasen den är, när det går att avgöra säkert. Då vet skafferiet att
"gul lök" du har hemma räcker till receptets "lök" även när namnen skiljer sig. När ett namn kan
betyda två saker ("bringa" kan vara nöt eller lamm) gissar appen inte. Befintliga recept får
kopplingen nästa gång de sparas; inget skrivs om i bakgrunden.

# Kodhygien: tre duplicerade kluster i lib/ (Malin 2026-10-29)

Malins uppdrag: en delad hjälpare per kluster som `node tools/code_hygiene.mjs` pekar ut,
inget mer. Fortsättning på c53bc2f13 och 4aae2ac42, samma form: hjälparen tar rena värden
(dialogerna har olika vy-modeller) och parsarhjälparna ligger på `RecipeSiteParser`.
Beteendet ändras inte. Fas 2-planen nedan är en annan sessions och lämnas orörd.

- [x] 1. `RecipeShareDialogFrame` (ny fil i `recipe_selection/`): AlertDialog-ramen med
      titel, innehåll, Avbryt och Dela-knappen. Vän- och gruppdialogen bygger den med
      värden ur sin vy-modell. Widgettest för ramen.
- [x] 2. `RecipeSiteParser.cleanCirkaFormatting`: Köket och Recept har samma
      `_clean…Formatting`; båda anropar basklassens. Enhetstest i basklassens svit.
- [x] 3. `RecipeSiteParser.extractPortions(doc, siteSelector:)`: Arla, ICA, Köket och Recept
      har samma `_extractPortions` utom en egen selektor på andra plats (ICA ingen), som
      `extractImage`. Enhetstest som låser selektorordningen.
- [x] 4. Bevis: `flutter analyze`, parsartesterna + dialogtesterna + nya tester,
      `node tools/code_hygiene.mjs` visar att de tre klustren är borta (och inget nytt
      kluster i filerna), `--update-baseline`, commit genom grindarna, push till main.

Sammanfattning för Malin: ställen där samma kod låg kopierad får en gemensam version var. Appen beter sig likadant; nästa ändring görs på ett ställe.

# Fas 2 (BUT-2430): repot byter till `butlery-prod`

Genomför fas 2 i den godkända planen `tasks/new-prod-project-plan.md` (B, "Fas 2 — Repot";
Malin godkände planen 2026-10-20 och sa "Ja, starta Fas 2" 2026-10-21). Inga nya beslut här;
det här är bara körlistan. Mätta fakta från fas 1: BUT-2429-kommentarerna.

No architecture-changing unknowns — assumptions: the plan's literal list plus a repo-wide grep is
the universe; butlery.app ownership is unverified, so nothing new depends on it and the CORS
lists are left as they are.

## Commits, en per grind-familj
- [x] Arbetsflöden (inga grindar): WIF i alla sju prod-flöden (`measure-production.yml` är
      det sjunde, saknas i planens lista), taggtriggern bort, `_EU`-hemligheten i
      build-validation + emulator-lane, `patch_live_files.py` tar token från gcloud.
- [x] functions (cloud-functions-specialist): `require-project.ts` (+ test),
      `deploy-project-guard.test.ts` (WIF-kontroller), övriga literaler under functions/src.
- [x] Regler (firestore-rules-tester + cloud-functions-specialist): chattbildens
      bucket-regex i `firestore.rules` släpper bara `butlery-app-(1|staging)` — saknas i
      planens lista; utan bytet nekas varje offline-chattbild på butlery-prod.
- [x] Dart (code-reviewer, testing-specialist, integration-reviewer; max 3 filer per runda):
      `firebase_options.dart`, `firebase_env.dart`, `main.dart`, `admin_main.dart`
      (reCAPTCHA Enterprise), tester, `scripts/crf/*.dart`.
- [x] Native + konfig (inga grindar): `.firebaserc`, `firebase.json`, `build.gradle.kts`,
      `Info.plist`, entitlements, `security.txt`, skript, `check_model_versions.py`.
- [x] Docs och runbooks.

## Bevis
- [x] Repo-vid grep på `butlery-app-1` (utom `.dart_tool`, `__pycache__`,
      `functions/fnlist.tmp.json`, `.claude/state`): bara avsiktliga träffar kvar.
- [x] `flutter analyze --fatal-infos`, functions unit-svit, `flutter build apk --flavor prod`
      med oförändrad signatur (F12).
      Lokalt rött i `test:reset-analytics-prune` och `test:erasure-export-coverage`,
      inga fas 2-filer; CI cloud-functions-unit grönt på main.
- [x] F4: `firebase use production` → `butlery-prod`; vakttestet grönt.
- [x] F15a: avkodad `GOOGLE_SERVICES_JSON_BASE64_EU` innehåller `butlery-prod`.
- [ ] Push, sedan Malins byte av miljövariablerna i `production` steg för steg.
- [ ] Bevis på BUT-2430, kort svensk rapport.

# Aktiv plan (2026-12-23): receptsidan R-50 till R-62

Se `tasks/receptsidan-r50-plan.md`.

# Aktiv plan (2026-12-23): U-12 till U-24 gemensamma delar

Se `tasks/dialoger-falt-plan.md`.

# Aktiv plan (2026-12-24): vem tar vad även på fliken Inköp

Malin 2026-12-24, kortet i projektchatten: "Ja, visa det även där".

1. Delad del `shopping_claim_trailing.dart` ur den delade listans kort ("Du tar", "Alex tar",
   "Tar jag", köparen på köpt rad). Båda vyerna ritar med den.
2. `UnifiedShoppingViewModel.claimItem/unclaimItem` går genom samma regler som den delade vyn
   (`ShoppingItemOperationsManager`), samma skrivning, inga nya läsningar.
3. Bara delade listor. Hushållslistan och egna listor är oförändrade.
4. "Lämna tillbaka" ligger i radens långtryck, eftersom svep på Inköp redigerar och tar bort.
5. Radcachen på Inköp ser även en ändring av vem som tar raden.

Router: nivå "single", inga högriskträffar; arkitekt- och produktvillkoren (samma delar, inte
plottrigt) är punkt 1 och 3, ingen panel kallad.

För Malin: du ser på Inköp vem som tar vad i en delad lista, och kan trycka "Tar jag" där.

# Aktiv plan (2026-12-26): BUT-2699, ingredienser som försvinner vid import

Se `tasks/but-2699-plan.md`.
