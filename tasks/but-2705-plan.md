# Ett recept som hamnar utanför de 100 senaste försvinner inte (BUT-2705, 2026-12-26)

## Felet, bekräftat

Appen lyssnar på de 100 senast ändrade recepten. När ett recept utanför fönstret ändras, eller
ett nytt skapas, faller det äldsta ut. Firestore rapporterar det som `removed`, precis som en
radering, och `RecipeCacheModule` tar bort det ur listan och ur enhetens cache. Mätt mot
Firestore-emulatorn med riktiga JS-SDK:n, och med ett rött test genom hela kedjan.

Mätningen visade också:
- Raderas ett recept i ett fullt fönster fylls fönstret på underifrån. Det raderade låg då före
  det nya sista receptet. Ett recept som trängts ut ligger efter det sista.
- Ett recept vars tid flyttas bakåt rapporteras med sin nya tid, så samma regel håller.
- Undantag: raderas det sista receptet i samma omgång som ett nytt kommer (en enhet som varit
  avstängd), ser raderingen ut som en utträngning. Även Firestores egen cache tror då att
  receptet finns.

## A. Val som kan ändras

1. **Platsen i fönstret avgör, utan läsning.** Fönstret inte fullt, eller receptet före det
   sista: raderat. Annars: utträngt, och inget rapporteras.
   Alternativ: läsa varje `removed` mot servern. Kostnad: en läsning per utträngt recept.
2. **Papperskorgen pekar ut raderingar utanför fönstret, servern avgör.** Appen raderar alltid
   genom `users/{uid}/trash/{recipeId}`, i samma skrivning. När fönstret är fullt lyssnar vi
   också där, med samma fråga som papperskorgens vy, och tar bara serverbekräftade svar. En rad
   räcker inte: ett skapande som skickas om (`createOnce`) kan ge ett levande recept bredvid
   sin rad. Därför slås raderna upp på servern, 30 id per fråga, även efter en omstart. När en
   rapporterad rad försvinner slås receptet upp igen, eftersom en återställning behåller
   receptets gamla tid och då inte syns i fönstret.
   Alternativ: ta bort gränsen på 100. Det löser allt, men läser hela biblioteket vid varje
   kallstart. Det är Malins kostnadsbeslut.

**Kostnad:** under 100 recept ingenting. Från 100 recept: upp till 200 läsningar per kallstart <!-- claim-lint:ok Firestore read bounds from TrashRepository.listLimit and the 30-id whereIn chunk, not a repo count -->
(en per rad i papperskorgen, minst en), plus en läsning per 30 rader för uppslaget. Därefter en <!-- claim-lint:ok Firestore read bounds from TrashRepository.listLimit and the 30-id whereIn chunk, not a repo count -->
till två läsningar per radering eller återställning. Ingen läsning per utträngt recept.

**Luckor:**
- Ett recept utanför fönstret som raderas på en annan enhet ligger kvar i den här enhetens
  lista om papperskorgens rad är borta när enheten öppnas: tömd, äldre än 30 dagar, eller
  aldrig kvar (öppen anmälan). Detsamma gäller en rad som inte är bland de 200 senaste.
  Ett sådant recept kan inte sparas, eftersom servern inte har det.
- Återställs ett recept på en annan enhet medan den här är stängd syns det inte här förrän det
  ändras, om det ligger utanför fönstret. Så var det också före ändringen.

## B. Ordning

- [x] Rött test genom förråd, synk och cache.
- [x] `lib/repositories/firebase/modules/recipe_live_window.dart` (ny): regeln och lyssnarna.
- [x] `firebase_recipe_repository.dart`: `subscribeToUserRecipes` går genom den.
- [x] `interfaces/recipe_repository.dart`: kommentaren säger vad `removed` betyder.

Rörs inte: `firestore.rules` (ägaren får redan läsa sin papperskorg), ingen data raderas eller
skrivs, synkhanteraren, cachemodulen och inköpslistorna.

## C. Så vet vi att det är klart

- Testet ovan grönt; gränserna i regeln fästa (fullt/inte fullt, före/efter/samma tid).
- Radering syns: i fönstret, utanför fönstret, sist i samma omgång som ett nytt recept.
- Ett levande recept med rad i papperskorgen ligger kvar, även efter omstart. En återställning
  utanför fönstret kommer tillbaka. En trasig rad stoppar inte de andra.
- Ett bibliotek under 100 recept öppnar ingen extra lyssnare.
- `flutter analyze`, `test/architecture`, `node tools/code_hygiene.mjs --check`, mutationsproben.

Intressentrouter: se huvudtrådens körning på de tre produktionsfilerna (`single`, Software
Architect). Villkor: läsningar noll per utträngt recept
(FinOps, prestanda); bara ägarens egna sökvägar, ingen ny lagring (säkerhet, integritet);
en radering får inte bli liggande på en annan enhet (integritet), med luckan ovan utskriven.

## För Malin

Har man fler än 100 recept kunde ett gammalt recept försvinna ur appen när man sparade ett
annat. Receptet fanns kvar på servern, men syntes inte. Nu ligger det kvar. Raderar man ett
recept på en annan enhet försvinner det fortfarande här. Kostnad: ingenting för den som har
under 100 recept, annars en läsning per recept i papperskorgen vid varje appstart, högst 200.
