# "Grädde (L)" är inte vanlig grädde (BUT-2760)

## Orsak (mätt på main, 788c34ea)
- `FreeFromMarks.of` slänger en parentes den inte känner igen, så `grädde (L)` får nyckeln `gradde`
  och `sojasås (G)` nyckeln `sojasas`. Samma sak med `(V)`, `(VG)`, `(VE)`, `(M)`, `(DF)`, `(VL)`,
  `(EF)`, `(NF)`, `(glutenfree)`, `(non-dairy)` och `(no lactose)`.
- `sameId` läser bara märkena. När raderna bär samma register-id slås därför också de här ihop:
  `grädde, L`, `grädde L`, `L-grädde`, `DF pasta`, `pasta,glutenfri`, `pasta/glutenfri`,
  `gluten free-pasta`.
- Radtolken gör namnet till gemener, så "L" och "l" går inte att skilja åt på skiftläget.

## Ändring
1. `free_from_marks.dart`: korta märken skrivs ut som ord innan namnet delas upp, i parentes, efter
   komma eller snedstreck, sist, först och med bindestreck. Hopskrivna engelska ord och
   "non-dairy"/"no lactose" läses också.
2. `functions/src/family/pantry-identity.ts`: samma ändring, i samma PR.
3. `pantry-identity-vectors.json`: nya par från Dart-koden. `pantry-identity.test.ts`: den nya
   ordlistan jämförs med Dart-listan.

## Val
- `(L)` = laktosfri, `(G)` = glutenfri, `(M)` = mjölkfri, `(DF)` = mejerifri, `(VL)` = låglaktos.
- `(V)` och `(VG)` betyder vegansk hos en del och vegetarisk hos andra. De får egna märken och slås
  varken ihop med den vanliga, den veganska eller den vegetariska varan. `(VE)` är vegansk.
- En siffra eller ett mängdord före bokstaven gör den till en enhet: `mjölk (1 l)`, `smör (500 g)`,
  `mjölk 1 (l)`, `kr/l`. Radtolken har redan tagit mängden ur namnet, så ett ensamt `(l) mjölk` eller
  `g mjöl` räknas som märke. Pris: "150 gram (g) smör" och "2 (l) mjölk" får en egen rad.
- `ägg (L)` och `ägg (M)` är storlekar, liksom `strl L`. `innehåller G` är inget fritt-från-märke.
- I tveksamma fall räknas bokstaven som märke: en rad för mycket kostar en blick.

## Router
`python3 tools/stakeholder_router.py --json lib/services/ingredients/free_from_marks.dart
lib/services/ingredients/ingredient_identity.dart functions/src/family/pantry-identity.ts`: tier single
(DPO, Vendor), inga high-stakes-träffar. Villkor: inga nya personuppgifter, inga nya läsningar eller
skrivningar, ingen ny leverantör, inget varunamn i loggar.

## Klart när
- Test genom `IngredientIdentity` och veckans lista som faller på den gamla koden.
- Varje märke provas i varje skrivsätt, med och utan samma register-id.
- Registrets namn och testreceptens rader jämförs före och efter: bara märkta rader byter nyckel.
- Serverns paritetstest och bygge, `flutter analyze` och de tester som använder nyckeln är gröna.

## Data och driftsättning
Nyckeln sparas inte som fält i skafferiet, så ingen flytt behövs. Funktionen
`mergeOwnPantryIntoHousehold` behöver driftsättas om för att läsa märkena som appen.

## För Malin
I finlandssvenska recept betyder "grädde (L)" laktosfri grädde och "sojasås (G)" glutenfri sojasås.
Inköpslistan läste inte bokstaven och la ihop varan med den vanliga. Nu får den märkta varan en egen
rad, och vanlig grädde hemma räknas inte som laktosfri. Det gäller också "(V)", "(M)", "GF",
"dairy-free" och liknande, hur de än är skrivna. Ibland kan det bli en rad för mycket.
