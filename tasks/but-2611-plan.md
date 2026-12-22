# BUT-2611: ihopslagna ingrediensrader och tyst stoppat sparande

## Orsaker (lästa mot originalsidorna 22 dec)
1. `recipe_scraper.dart` delar rader vid `<br>` bara för `itemprop="ingredients"`. Landleyskok
   har båda namnen på samma element, så `recipeIngredient` vinner och raderna klistras ihop.
2. Formulärets fält för titel och beskrivning har egna regler som sparspärren inte känner till.
   Pad thais beskrivning är längre än fältet tar: formuläret säger nej utan något synligt.

## Ändringar
- `utils/recipe_scraper.dart`: båda namnen delas vid `<br>`.
- `recipe_line_limits.dart`, `recipe_save_blocker.dart`, `recipe_save_blockers.dart`,
  `recipe_form_state.dart`, `save_blocked_hint.dart`, arb-filerna: spärr med text för titelns
  längd och ord, beskrivningens längd och ord.
- Där formuläret fylls från ett importerat recept: beskrivningen kortas vid meningsslut till 500.

## Verifiering
- Test: element med båda namnen och `<br>` ger en rad per ingrediens; Landleyskok-sidorna
  körda genom tolken.
- Test: varje ny spärr; kortningen. Inga golden-ändringar väntas.

## På svenska
Recept från Landleyskok får varje ingrediens på egen rad. Ett recept med för lång beskrivning går
att spara, och om något ändå stoppar sparandet står det varför ovanför Spara.
