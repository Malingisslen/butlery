/// Names that say a food was made of several others ("räksallad", "currysås",
/// "panerad torsk"). The household can say one ingredient is in it, which adds
/// what that one contains, but never that nothing else is (BUT-2483).
///
/// Read from a line's `HouseholdMeaningKey` alone, so two lines stored under
/// one key always get the same answer. A stem that is too wide costs a
/// question mark; one that is missing hides an allergen.
abstract final class CompositeFood {
  static const _stems = [
    // Mixtures, fillings and spreads.
    'sallad|salad|slaw|rör|cocktail|pastej|pate|paste|terrin|mix|blandning',
    'blend|topping|toppning|fyllning|smet|deg|tapenad|hummus|guacamole',
    'pasta|bas|tärning|pulver',
    'krydd|curry|fond|buljong|kräm|majonnäs|mayo|chutney|relish|ajvar|kimchi',
    // Sauces.
    'sås|sauce|dressing|dip|dipp|salsa|sals|pesto|raita|rait|tzatziki|aioli',
    'marinad|glaze|glasyr|vinägrett|vinaigrett',
    // Pots and plates.
    'sopp|soup|gryt|stew|casserol|stuvning|wok|risotto|paell|lasagn|gratäng',
    'gratin|låd|omelett|mos|mash|gröt|pudding|suffle|pytt|pyttipann|kebab',
    'spett|bowl|brick|tallrik|fräs|frittat|moussak|stroganoff|stroganov|tagin',
    'kalops|frestels|biryani|pad|ramen|bibimbap|bolognes|carbonar|barnmat',
    'färdigmat|pålägg',
    // Shaped and filled.
    'biff|burgar|burger|bull|järp|rull|roll|wrap|taco|burrito|quesadill',
    'dolm|dumpling|gyoz|sushi|ravioli|tortellini|nugget|krokett|falafel',
    'schnitzel|enchilad|fajit|calzon|blini|palt|gnocch|boll|pinn|fingr|limp',
    // Baked, sweet and breakfast.
    'paj|pie|quich|pirog|pizz|mack|smörgås|sandwich|tårt|cake|kak',
    'våffl|plätt|crepe|bakels|dessert|granol|musli|müsli|smoothie',
    'muffin|scon|brownie|bar|pralin|glass|chips',
  ];

  static final _dish = RegExp(
    '(?:${_stems.join('|')})'
    r'(?:n|en|et|t|a|an|e|er|erna|ar|arna|or|orna|r|rna|es)?s?$',
  );

  /// Something was put on or in the food.
  static final _madeWith = RegExp(
    r'(?:(?:paner|gratiner|mariner|glaser|friter|krydd|bland|inbak)'
    r'(?:ad|at|ade)|fyll(?:d|t|da)|smaksatt|smaksatta|'
    r'breaded|battered|stuffed|filled|marinated|flavou?red|seasoned|mixed)$',
  );

  static bool isNamedIn(String key) => key
      .split('_')
      .any((word) => _dish.hasMatch(word) || _madeWith.hasMatch(word));
}
