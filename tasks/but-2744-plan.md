# BUT-2744: rätt avdelning och rena namn på inköpslistan

## Beslut
- **Egen klass för avdelningen** (`lib/services/shopping/shopping_aisle.dart`): undantag först, sedan
  `IngredientCategorizer`, sedan ord för det som blev "Övrigt". Alternativet, att bygga ut
  `IngredientCategorizer`, ändrar också importens bedömning av vad som är en ingrediens och
  skafferiets färskhet. (Beslut av leadtråden.)
- **Var varorna läggs** (går att byta med en rad): tofu och färska örter bland grönsakerna, ärtor och
  allt som heter fryst i frysen, majs, tomatpuré och krossade tomater bland konserverna, mandel bland
  nötterna, jäst i kylen.
- **"frp" räknas som förpackning**, annars blir "1 frp tomater" och "3 tomater" fyra tomater.
- **Svagaste punkten:** ordlistor täcker det vi har sett. Ett kort ord kan sitta inne i ett annat
  livsmedel, så korta ord har ordgräns och egna test.

## Ordning
1. `shopping_aisle.dart`, använd av `menu_shopping_aggregator.dart` och `shopping_item_dialogs.dart`.
2. `shopping_line_cleaner.dart`: tomma parenteser och parenteser med bara en enhet, "of", "med", "frp"
   och "förp" först i namnet tas bort. "(burk)", "laktosfri", "havre-" och "almond" står kvar.
3. `english_ingredient_names.dart`: sweet chili och några bakvaror på engelska.
4. Raden i `lib/services/CLAUDE.md`.

## Router
`python3 tools/stakeholder_router.py --json <filerna ovan>`: tier single (Software Architect, Product
Manager), inga high-stakes-träffar. Villkor: ingen AI, inga nya läsningar eller skrivningar, och två
varor som en allergiker måste skilja på blir aldrig en rad.

## Klart när
- `test/unit/services/shopping/shopping_line_cleaner_test.dart` är rött på gammal kod och grönt nu.
- `test/unit/services/shopping/shopping_aisle_test.dart` är grönt, med test för korta ord.
- Testerna för inköpslistan, skafferiet och varudialogen går igenom.
- `flutter analyze` på ändrade filer är rent.

## För Malin (What this means in plain language)
- Vanliga varor som blandfärs, halloumi, persilja, tofu och bakpulver hamnar i rätt avdelning i
  stället för under Övrigt.
- Jordnötssmör, kokosgrädde, äggnudlar och buljongtärningar ligger inte längre bland mejeri och kött.
- Konstiga namn som "(g) shredded mozzarella", "of Butter" och "frp saffran" visas rent.
- Sweet chili och sweet chilisås blir en rad.
- Laktosfritt, glutenfritt och växtbaserat blir fortfarande egna rader.
- Risk: en ovanlig vara kan hamna i fel avdelning. Den går att flytta, och listan minns det.
