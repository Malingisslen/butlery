/// Words on an ingredient row that name no food, folded to ASCII. Data for
/// `MatchCertainty`.
abstract final class DescribingWords {
  /// Words that say how much, how or for what, beside those
  /// [IngredientAlternatives.describesOnly] knows.
  static const all = {
    'akta', 'kopt', 'kopta', 'fardig', 'fardiga', 'fardigt', 'fardigkopt', //
    'fardigkopta', 'fardiglagad', 'fardiglagade', 'hemgjord', 'hemgjorda',
    'hemgjort', 'hemlagad', 'hemlagat', 'koncentrerad', 'koncentrerat',
    'medelstark', 'medelstarkt', 'het', 'heta', 'hett', 'svensk', 'svenska',
    'svenskt', 'italiensk', 'italienska', 'italienskt', 'fransk', 'franska',
    'franskt', 'ekologisk', 'ekologiska', 'ekologiskt', 'glutenfri',
    'glutenfria', 'glutenfritt', 'laktosfri', 'laktosfria', 'laktosfritt',
    'mjuk', 'mjuka', 'mjukt', 'hard', 'harda', 'hart', 'tunn', 'tunna',
    'tjock', 'tjocka', 'tjockt', 'rund', 'runda', 'runt', 'avlang', 'avlanga',
    'fyrkantig', 'fyrkantiga', 'torr', 'torra', 'torrt', 'dagsgammal',
    'dagsgammalt', 'delad', 'delade', 'delat', 'skuren', 'skuret', 'skurna',
    'kantskuren', 'kantskurna', 'forkokt', 'forkokta', 'flagad', 'flagade',
    'osockrad', 'osockrat', 'lattsockrad', 'lattsockrat', 'lag', 'lagt',
    'hog', 'hogt', 'salthalt', 'fetthalt', 'kvalitet', 'konsistens',
    'valfria', 'blandad', 'blandade', 'blandat', 'ragad', 'ragat', 'ragade',
    'struken', 'strukna', 'dryg', 'drygt', 'knapp', 'knappt', 'sats',
    'satser', 'handfull', 'burk', 'burkar', 'paket', 'pase', 'pasar',
    'forpackning', 'sid', 'sida', 'sidan', 'se', 'recept', 'varje',
    'vardera', 'skiva', 'skivor', 'bit', 'bitar', 'strimlor', 'klyftor',
    'kvistar',
    'samt',
    'mer',
    'fler',
    'mix',
    'special',
    'extra',
    'riktigt',
    'kryddad',
    'kryddat', 'mald', 'siktat', 'siktad', 'klippt', 'klippta',
    'magert', 'mager', 'magra', 'repad', 'plockad', 'farskriven',
    'farskrivet', 'farskrivna', 'farskpressad', 'farskpressat',
    'farskmalen',
    'farskmald',
    'raskalad', 'raskalade', 'medelstor', 'medelstora', 'medelstort',
    'stark', 'starka', 'starkt', 'ljummen', 'ljummet', 'syrlig', 'syrliga',
    'syrligt',
    'skallad',
    'skallade',
    'oskallad',
    'cirka',
    'ca',
    'till',
    'servering',
    'dekor',
    'dekoration',
    'garnering', 'garnityr', 'stekning', 'pensling', 'dek', 'kan',
    'uteslutas', 'utan', 'kant', 'kanter', 'eller', 'och', 'med', 'av', 'fran',
    'for', 'som', 'om', 'pa', 'att', 'per', 'mot', 'efter', 'fore', 'gott',
    'alt', 'alternativt', 'ex', 'resp', 'plus', 'ocksa', 'funkar', 'gar',
    'passar',
    'racker',
    'laggs',
    'behov',
    'behovs',
    'ar',
    'garna',
    'eventuellt',
    'ev',
    'helst',
    'en',
    'ett',
    'st',
    'gr',
    'gram',
    'kg',
    'dl', 'cl', 'ml', 'msk', 'tsk', 'krm', 'liter',
    ...english,
  };

  /// Without "and", which is also a Swedish duck.
  static const english = {
    'teaspoon', 'teaspoons', 'tablespoon', 'tablespoons', 'tbsp', 'tsp', //
    'cup', 'cups',
    'ounce', 'ounces', 'pound', 'pounds', 'lb', 'lbs', 'oz', 'inch', 'can',
    'cans', 'clove', 'cloves', 'sprig', 'sprigs', 'bunch', 'pinch', 'slices',
    'pieces', 'cubes', 'large', 'small', 'medium', 'thick', 'thin', 'chopped',
    'finely', 'roughly', 'sliced', 'diced', 'minced', 'grated', 'shredded',
    'crushed', 'crumbled', 'peeled', 'drained', 'rinsed', 'cooked', 'steamed',
    'frozen', 'fresh', 'freshly', 'dried', 'ground', 'whole', 'low', 'fat',
    'full', 'boneless', 'skinless', 'organic', 'unsalted', 'salted',
    'softened', 'melted', 'firm', 'optional', 'garnish', 'serving', 'taste',
    'leaves', 'the', 'or', 'of', 'to', 'into', 'about', 'more',
    'divided', 'room', 'temperature', 'cold', 'warm', 'hot', 'packed',
    'beaten', 'lightly', 'whisked', 'separated', 'boiled', 'toasted',
    'sifted', 'cubed', 'halved', 'quartered', 'seeded', 'pitted', 'trimmed',
    'thinly', 'coarsely', 'at', 'dusting', 'greasing', 'needed', 'as',
  };

  /// Those of the English words that are Swedish words too.
  static const alsoEnglish = {'and', 'for', 'plus', 'extra', 'a'};

  /// What says which leaf a salad is, so "isbergs sallad" is still the leaf.
  static const leaves = {
    'isbergs', 'isberg', 'romaine', 'roman', 'huvud', 'krisp', 'krispig', //
    'ruccola', 'rucola', 'spenat', 'babyspenat', 'mache', 'frise', 'frisee',
    'blad', 'ekblad', 'ekblads', 'ekbladig', 'plock', 'spets', 'mixed',
    'valfri', 'mixad', 'babyleaf', 'leaf', 'rosso', 'lollo', 'knaprig',
    'knapriga', 'skoljd', 'skoljda', 'lite', 'mycket', 'hjart', 'frillice',
  };

  static const dishHeads = {
    'sallad', 'rora', 'soppa', 'gryta', 'gratang', 'paj', 'pudding', //
    'stuvning', 'cocktail', 'pastej', 'tarta', 'risotto', 'lasagne',
  };

  /// First parts that name a kind of the same food ("fiberhavregryn").
  static const kindStems = {
    'fiber', 'raror', 'ror', 'lant', 'mat', 'form', 'hushalls', //
  };
}
