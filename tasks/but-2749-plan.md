# BUT-2749: link import got worse on two pages after #2106

Router (`tools/stakeholder_router.py --json`): tier single, no high-stakes hits.

## Cause

Both faults come from the rules #2106 added so that no food in a pasted list is lost.

1. **appelpaj**: a sentence that lists more food than the measured rows cut out of it is kept
   whole. The whole sentence REPLACES those rows, no row opens on an amount any more, and
   `RecipeEvidence` says that the page holds no recipe.
2. **kikartor**: a paragraph of the method with two numbers in it counts as a list nobody
   could cut. "kikärtorna" is not the word "kikärtor", so the paragraph was put among the rows.

## Change

- [ ] New `post_text/run_on_sentence.dart`, `rowsIn(line)`: "Till degen - 125 g smör, 3 msk
  socker och 1 krm salt." as its rows. No list knows every food, so a line is cut only when
  every word of it is a known food or stands in a closed set (leads as "till degen", words as
  "hackad"), and nothing follows the list. Otherwise it stays whole, as after #2106.
- [ ] `text_import_strategy.dart`: puts the cut rows in place of the sentence.
- [ ] `parsers/recipe_evidence.dart`: a sentence that lists several amounts and could not be cut
  counts as that many measured rows, as it did before #2106.
- [ ] `run_on_recipe_text.dart`: one helper made public.

Not in this change: the kikartor paragraph stays among the rows. Taking it out made a food that
only the paragraph names, and no word list knows, read as free. It is in BUT-2755.

## Safety conditions

- Nothing the unsplit reading shows may be lost: `run_on_keeps_every_food_test.dart` and
  `run_on_lost_food_test.dart` stay green, unchanged.
- A paragraph that #2106 keeps as a row is still a row, so nothing turns free.
- The chain check over the real recipes: FALSE FREE 0.
- No page text in the repo; the tests use invented text and fail before the fix.

## Sammanfattning för Malin

Två riktiga sidor lästes sämre efter gårdagens ändring. På den ena försvann hela receptet, och
det är rättat: en mening som räknar upp varor delas nu i en rad per vara. På den andra hamnar en
mening ur "gör så här" fortfarande bland ingredienserna. Att ta bort den kunde dölja en vara som
appen inte känner igen, så att receptet såg fritt ut från en allergen. Det får ett eget ärende.
