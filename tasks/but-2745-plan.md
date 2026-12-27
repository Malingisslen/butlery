# BUT-2745: fel kök på recept

## Orsak (mätt på 171 riktiga recept)
`cuisine_scoring.dart` räknar ingredienser, inte olika ledtrådar.
- Kardemumma i deg och fyllning ger "indisk" på semlor.
- Vardagsvaror räcker: vitlök + persilja ger "argentinsk" på 15 recept.
- Italienska köket räknar hela gruppen pasta och bröd: ströbröd + vitt bröd ger "italiensk".

## Ändring (`cuisine_scoring.dart`, så att den även gäller Firestore-kopian av inställningarna)
- [x] En ingrediens ger en ledtråd: ordet för köket som namnet innehåller, annars gruppen. Olika ledtrådar räknas.
      Innehåller namnet flera av kökets ord väljs ett särskiljande före ett vardagligt, sedan det kortaste
      ("feta" och "fetaost" är en vara; "majstortilla" är tortilla).
- [x] Minst en ledtråd måste vara särskiljande: inte en vardagsvara och inte bara en grupp. Gäller inte de breda
      köken (asiatisk, medelhavsmat). Titel och receptets eget kök fungerar som förut.
- [x] Gruppen pasta och bröd räknas bara för pasta och italienskt bröd, annars blir linssoppa med basilika och bröd
      italiensk.
- [x] `kTagGeneratorVersion` 2.4.31 och avvikelsefilerna.

## Klart när
- [x] Tester med påhittade listor faller på den gamla koden med fel svar, inte med kompileringsfel.
- [x] Pasta + parmesan, fisksås + koriander och sojasås + sesamolja behåller sitt kök.
- [x] Gammal och ny kod körd på de 171 recepten, varje ändrad tagg läst.
- [x] Taggningens tester och analyze gröna.

Router: tier single (Data/ML). Villkor: inga allergi- eller kosttaggar ändras, inget rätt kök tappas i mätningen.
Kostnad: ingen ny läsning eller AI. Versionshöjningen taggar om varje recept en gång, som vid varje höjning.

## För Malin
Appen satte fel kök på många recept: semlor blev indiska och kyckling med vitlök och persilja blev argentinsk.
Nu krävs minst två olika varor, och minst en av dem måste höra till just det köket. Står köket i receptets namn gäller
det som förut. En del recept får därför inget kök alls, i stället för fel. Sparade recept rättas av sig själva efter
uppdateringen.
