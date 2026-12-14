# Inbakade delrecept, del 4: baka in för hand (BUT-2518/2519)

Huvudplan: `tasks/lankade-recept-plan.md` (del 4). Del 2: `tasks/lankade-recept-del2-plan.md`,
del 3: `tasks/lankade-recept-del3-plan.md`. Mockupen (skärm 2–4) godkänd av Malin 5 dec 2026;
koordinatorn gav klartecken för del 4 samma dag.
Router (körd 5 dec på del 4:s filer): `single`, panel Creative Director / Brand Lead, inga
högriskträffar. Panelens villkor från del 3 gäller här också och står som krav nedan.

## A. Arket "Lägg till del från recept"

1. Knappen "Lägg till del från recept" står under ingredienserna i båda redigerarna
   (redigera, skriv själv/import).
2. Söklistan visar bara egna recept ur den redan laddade listan
   (`UnifiedRecipeService.recipes`, `isPersonal` och `createdBy` = inloggad), ingen ny läsning.
   Receptet som redigeras visas inte. Ett recept som redan är inbakat, eller som självt har en
   del som saknas, visas avstängt med skälet.
3. Andra arket: mängd ½ sats, 1 sats, 2 satser (1 förvald), "1 sats = hela receptet, N portioner",
   ingrediensraderna med kryssrutor (alla ikryssade) och "Baka in"/"Avbryt".

## B. Vad inbakningen gör

1. Delen läggs först bland ingredienserna och stegen, efter delar som redan ligger först, under en
   rubrik med originalets namn (högst `IngredientSectionState.maxHeadingLength` tecken; finns
   rubriken redan får den " 2").
2. Rader som stod utan rubrik direkt efter får en rubrik med rättens namn, annars skulle de
   hamna under delens rubrik (rubrikerna är positionella).
3. Originalets egna underrubriker försvinner: allt hamnar under delens rubrik, en nivå.
   Originalets egna delar följer med som vanliga rader; länkarna till dem följer inte med.
4. Mängden räknas om med appens portionsräknare (`PortionScalerLogic.scaleEntries`); raden
   som skrivs läses tillbaka till samma mängd när receptet sparas.
5. `EmbeddedPart` får originalets id och namn, mängden, alla originalets rader och steg som de
   var (även bortvalda) och ett avtryck av ingredienser, steg och portioner, status `klar`.
6. Taket hålls före ändring: högst 20 rubriker och radtaket i båda listorna. Går det inte
   ändras ingenting och appen säger varför.

## C. Menyn på en del

Bara på en del med status `klar` (en saknad del rörs inte här; den hör till del 5).
- Ändra mängd: raderna räknas om från gammal till ny mängd.
- Uppdatera från originalet: bara när originalet finns i den laddade listan. Trevägsjämförelse
  mellan originalet då (radkopian), originalet nu och delen nu: originalets ändringar läggs in,
  rader användaren tagit bort förblir borta, egna tillägg står kvar. Avtrycket och radkopian
  uppdateras. Samma funktion används av del 6.
- Ta bort delen: rubrik, rader och steg tas bort efter en bekräftelse.
- Gör till vanlig rubrik: länken glöms, rader och rubrik står kvar.

## D. Formuläret

- Varje del knyts till sin ingrediensrubrik (och stegrubrik) med radens id, inte med texten.
  Byter man namn på rubriken följer delen med, och stegrubriken får samma namn vid sparning.
  Tas rubriken bort glöms delen. Delar som inte är knutna (saknade) sparas orörda.
- Utkast sparar även ingrediensrubrikerna, så att en del överlever ett återställt utkast.
- "Osparade ändringar" räknar också ändrade delar och ingrediensrubriker.
- Ny logik ligger i nya filer (`embedded_part_baker.dart`, `embedded_part_form_state.dart`,
  arken och menyn); de stora formulärfilerna får bara anrop.

## Spärrar

- Ett recept kan inte bakas in i sig självt.
- En del kan inte bakas in i en annan del: delen läggs alltid på översta nivån, och originalets
  egna delar plattas ut.
- Ett original med en saknad del kan inte bakas in (annars skulle "ej kontrollerat" tvättas bort).

## Byggs inte här

Förslag vid import, "senare"/saknad del och bandet (del 5), frågan "originalet har ändrats" när
rätten öppnas (del 6), recepttyperna (del 7), enheten "sats" i tolken.

## Bevis

Tester: inbakning (placering, rättens rubrik, utplattning, bortvalda rader, mängd ½ och 2 läses
tillbaka till rätt `amount`), spärrarna, taket, namnbyte, borttagen rubrik, utkast, osparat,
alla fyra menyval, trevägsjämförelsen, att en saknad del aldrig blir klar eller försvinner, och att
inget nytt hämtas från Firestore. `flutter analyze` på ändrade filer. Webbläsarkoll i ljust och
mörkt mot mockupens skärm 2–4. Granskning enligt commit-grindarna, en i taget.

## Sammanfattning för Malin

- I redigeringen finns nu "Lägg till del från recept" under ingredienserna.
- Du söker bland dina egna recept, väljer mängd och kan kryssa bort rader. Delen hamnar först med
  egen rubrik, både bland ingredienserna och stegen.
- Delen har en meny: ändra mängd, uppdatera från originalet, ta bort delen eller gör till vanlig
  rubrik.
- Ett recept kan inte bakas in i sig självt, och ett recept som saknar en del kan inte bakas in.
- Inga nya hämtningar från databasen. Risk: liten, allt sker i redigeringen innan du sparar.
