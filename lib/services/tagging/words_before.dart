import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/services/tagging/words_beside.dart';

/// Words right before the food of a recipe row. One that is neither a food the
/// app knows nor known to describe one can be a food itself ("zhoug mjölk"), so
/// the row then proves nothing free (BUT-2779). A word missing here costs a
/// question mark, one too many can hide a food.
abstract final class WordsBefore {
  /// Whether [word] says how the food is, how much or whose. [line] is the row
  /// it stands in, where "®" marks a brand. Plant-based brands are rejected so
  /// an unstated plant product ("alpro mjölk", "alpro® mjölk", "planti grädde")
  /// is never treated as a plain maker of cow's dairy.
  static bool describe(String word, String line) {
    if (_isPlantBrand(word) ||
        word.endsWith('s') &&
            _isPlantBrand(word.substring(0, word.length - 1))) {
      return false;
    }
    return MatchCertainty.describes(word) ||
        WordsBeside.sayNothing(word, afterMed: false) ||
        _how.hasMatch(word) && !_foodEnding.hasMatch(word) ||
        _others.contains(word) ||
        _isBrand(word) ||
        word.endsWith('s') && _isBrand(word.substring(0, word.length - 1)) ||
        RegExp(
          '(?<!\\p{L})${RegExp.escape(word)}\\s?[®™]',
          unicode: true,
        ).hasMatch(line.toLowerCase());
  }

  static bool _isBrand(String word) =>
      GroceryBrands.isBrand(word) || _makers.contains(word);

  static bool _isPlantBrand(String word) =>
      GroceryBrands.isPlantBrand(word) || _plantBrands.contains(word);

  static const _plantBrands = {
    'alpro',
    'oatly',
    'planti',
    'violife',
    'naturli',
    'sproud',
    'oddlygood',
  };

  /// "Skalade", "ugnsstekt", "kokande", "japansk", "mogna": Swedish endings of
  /// what was done to a food or what it is like.
  static final _how = RegExp(
    '(?:ad|ade|at|ed|[jlv]d|rd|[jlr]da|dda?|gda|[kpls]t|[kp]ta|fr[yä]sta|'
    '(?:rus|riv|skur|klyv|mog|mal|bliv)(?:en|et|na)|[gt]gt|stött|md|heta?|iga?|igt|ande|ende|aste|'
    '[ilnrt]sk[at]?|(?:kall|varm|rik)a?|(?:tj|t|l|gr|m)[eöu]nt|fint|hårt|torrt|'
    'surt|stort|smorta?|rört|kört|mört|svarta?|korta?|färg|formbar|'
    r'fri|fria|fritt|lösa?)$',
  );

  /// Foods that end like the words above: "mandelchoklad", "räkost",
  /// "äppelmost", "krokant".
  static final _foodEnding = RegExp(
    '(?:marinad|marinade|choklad|limonad|lemonade|remoulad|roulad|tapenad|'
    'sallad|salad|orangead|spenat|tomat|salat|muskat|nougat|succat|suckat|'
    'granat|mat|sprat|ost|most|jäst|rost|toast|roast|yeast|breast|wurst|salt|'
    'malt|sylt|frukt|extrakt|konfekt|fisk|torsk|fläsk|läsk|paste|paprika|'
    r'gädda|seed|weed|bröd|bread|ård|ard|oat|wheat|krydda|chocolat|crust|'
    r'curd|kurd|flathead|goat|'
    r'griljerad|griljerade|griljerat|lindad|lindade|lindat|'
    r'creamed|floured|crusted|battered|breaded|buttered|'
    r'smörad|smörade|smörat|gräddfärsk|gräddfärskt|ostad|'
    r'panerad|panerade|panerat)$',
  );

  // dart format off
  static const _others = {
    'active', 'added', 'additional', 'aged', 'ahead', 'all', 'alla', 'allmoge', 'allt', 'alltför', 'american', 'aning', 'använd',
    'använda', 'any', 'approx', 'approximately', 'ark', 'aromatic', 'asian', 'authentic', 'baby', 'barista', 'bag',
    'bags', 'bakad', 'basic', 'besk', 'beska', 'best', 'big', 'bite', 'bitter', 'black', 'block', 'blocks',
    'blue', 'boiling', 'bold', 'bone', 'bottle', 'bottles', 'bottom', 'bought', 'box', 'boxes', 'bra', 'bred', 'bricka',
    'breda', 'bright', 'broken', 'brown', 'brunt', 'bunches', 'bunt', 'buntar', 'bägare', 'bäst', 'bästa',
    'canned', 'cans', 'carton', 'cartons', 'caster', 'center', 'centimeter', 'chilled', 'chinese', 'choice',
    'chunk', 'chunks', 'cl', 'classic', 'clean', 'clear', 'coarse', 'concentrated', 'container', 'cook',
    'cooking', 'cool', 'cooled', 'cored', 'couple', 'cracked', 'creamy', 'crisp', 'crispy', 'crosswise',
    'crunchy', 'crusty', 'cube', 'cup', 'cups', 'cut', 'dagens', 'danish', 'danska', 'dark', 'dash', 'dashes',
    'day', 'de', 'deciliter', 'deep', 'den', 'denna', 'dense', 'deseeded', 'dessa', 'det', 'deveined', 'din',
    'dina', 'djup', 'dl', 'dm', 'dollop', 'double', 'drizzle', 'drops', 'dry', 'dubbel', 'dubbla', 'dutch', 'each',
    'ear', 'ears', 'egen', 'eget', 'egna', 'eko', 'enda', 'english', 'enkel', 'enkla', 'equal', 'european',
    'even', 'everyday', 'extra', 'extremt', 'family', 'fancy', 'farm', 'fast', 'fasta', 'fatty', 'favorite',
    'favourite', 'fed', 'fet', 'feta', 'few', 'fine', 'finely', 'finest', 'flaked', 'flaky', 'flat',
    'flavorful', 'floury', 'fluffy', 'fragrant', 'free', 'french', 'fried', 'frisk', 'friska', 'frp', 'förp',
    'förpackningar', 'g', 'gallon', 'gamla', 'gammal', 'gammalt', 'ganska', 'garnera', 'generous', 'german', 'glug',
    'glugs', 'gluten', 'gnutta', 'golden', 'good', 'gooey', 'gott', 'grade', 'grain', 'gram', 'grams',
    'grass', 'greek', 'green', 'grön', 'grönt', 'grövre', 'gult', 'gäng', 'gång', 'gårdagens', 'half', 'halva',
    'halvt', 'handful', 'handfuls', 'head', 'headless', 'heads', 'heaped', 'heaping', 'heavy', 'heirloom',
    'hekto', 'hel', 'hela', 'helt', 'hemma', 'hetare', 'hink', 'hjälp', 'homemade', 'hos', 'huvud', 'hård', 'hårda', 'höga',
    'iced', 'indian', 'inner', 'instant', 'irish', 'italian', 'japanese', 'jar', 'jars', 'juiced', 'juicy',
    'jul', 'jumbo', 'just', 'jämna', 'jämnstor', 'kapsyl', 'kapsyler', 'kg', 'kilo', 'klass', 'klassisk', 'klick',
    'klyfta', 'knob', 'kokhett', 'korean', 'kort', 'korta', 'kosher', 'krav', 'krm', 'kruka', 'krukor', 'kula', 'kupa',
    'kupor', 'kuvert', 'kvarts', 'l', 'lb', 'lbs', 'leaf', 'lean', 'lebanese', 'leftover', 'len', 'lena', 'lengthwise',
    'level', 'light', 'liten', 'liter', 'litet', 'little', 'ljum', 'ljust', 'local', 'lokal', 'lokala', 'long',
    'loose', 'loosely', 'lowfat', 'lukewarm', 'lätta', 'låda', 'lådor', 'lång', 'långa', 'långsmala', 'långt', 'made',
    'massa', 'massor', 'matsked', 'matskedar', 'mature', 'megafräsch', 'mellan', 'mellow', 'mexican',
    'middle', 'mild', 'min', 'mina', 'mini', 'ml', 'mogen', 'moget', 'moroccan', 'msk', 'mycket', 'mäktig',
    'mör', 'möra', 'mörkt', 'natural', 'naturella', 'naturellt', 'neutral', 'new', 'nice', 'no', 'nonfat',
    'norsk', 'norwegian', 'ny', 'nya', 'nypa', 'nypor', 'nyss', 'nystötta', 'nytt', 'några', 'nät', 'nävar', 'näve', 'off', 'old',
    'on', 'original', 'our', 'outer', 'oval', 'ovala', 'overnight', 'own', 'oz', 'pack', 'package',
    'packages', 'packet', 'packets', 'packs', 'part', 'parts', 'pasture', 'per', 'perfect', 'persian',
    'picked', 'piece', 'pinches', 'pint', 'pints', 'plain', 'platt', 'platta', 'plockgod', 'plump', 'portion',
    'portioner', 'pot', 'pots', 'pre', 'precooked', 'preferred', 'premium', 'prepared', 'prima', 'pure',
    'purpose', 'påsk', 'quality', 'quart', 'quarts', 'quick', 'raising', 'range', 'raw', 'ready', 'real',
    'really', 'red', 'reduced', 'regional', 'regular', 'rejäl', 'rejäla', 'ren', 'rena', 'rent', 'resten',
    'rester', 'resterande', 'rich', 'riktigt', 'ring', 'ripe', 'ripened', 'rising', 'room', 'rosé', 'rot', 'roughly',
    'round', 'rounded', 'rullar', 'rulle', 'runny', 'råriven', 'röd', 'rött', 'saftig', 'scant', 'scoop', 'scottish',
    'scrubbed', 'seasonal', 'sega', 'select', 'self', 'semi', 'servera', 'several', 'sharp', 'shaved', 'sheet', 'sheets',
    'shelled', 'short', 'side', 'silken', 'simmering', 'simple', 'single', 'sized', 'skal', 'skalet', 'skalremsor', 'skim', 'skimmed',
    'skinny', 'skvätt', 'skålpund', 'slice', 'slurk', 'slät', 'släta', 'slätt', 'smal', 'smala', 'smooth',
    'sodium', 'soft', 'some', 'sommar', 'sort', 'sour', 'spanish', 'spansk', 'spicy', 'splash', 'spring',
    'sprinkle', 'sprinkling', 'späd', 'späda', 'spänstig', 'square', 'squeeze', 'squeezed', 'stale', 'stalk', 'stalks',
    'standard', 'starchy', 'stem', 'stemmed', 'stems', 'stick', 'sticks', 'sticky', 'stjälk', 'stjälkar',
    'store', 'storkok', 'stort', 'strip', 'strips', 'strong', 'strut', 'strån', 'styck', 'style', 'stänk', 'stånd', 'summer',
    'super', 'sur', 'sura', 'surt', 'sval', 'svala', 'swedish', 'sweet', 'swiss', 'sött', 'tablespoon',
    'tablespoons', 'tail', 'tailless', 'tangy', 'tart', 'tbsp', 'teaspoon', 'teaspoons', 'tender', 'tepid',
    'tesked', 'teskedar', 'tetra', 'thai', 'thailändsk', 'thickened', 'thickly', 'thinly', 'tightly', 'tin', 'tins', 'tiny',
    'top', 'topp', 'toppar', 'torn', 'traditional', 'tray', 'trekvarts', 'true', 'tråg', 'tsk', 'tsp', 'tub',
    'tubs', 'tung', 'turkish', 'tuva', 'tuvor', 'type', 'tysk', 'tärning', 'tärningar', 'tät', 'täta',
    'unbleached', 'uncooked', 'under', 'undrained', 'ung', 'unga', 'unpeeled', 'unsmoked', 'unsweetened',
    'unwaxed', 'uppbunden', 'vacker', 'vackra', 'valfri', 'vardaglig', 'variety', 'very', 'vietnamese', 'vine', 'vinter',
    'virgin', 'vispbar', 'vitt', 'väl', 'välj', 'vår', 'våra', 'warm', 'warmed', 'washed', 'waxy', 'wedge', 'wedges',
    'white', 'wide', 'wild', 'winter', 'yellow', 'yngre', 'young', 'your', 'ytter', 'ytterligare', 'yttersta',
    'zesty', 'äldre', 'över',
  };

  /// Dairies, mills and other makers beside those of [GroceryBrands], whose
  /// names the lookup does not need to cut away.
  static const _makers = {
    'allerum', 'apetina', 'axa', 'axfood', 'barilla', 'berio', 'bertolli', 'bosarp',
    'bravo', 'caj', 'castello', 'cecco', 'citygross', 'dafgårds', 'de', 'ekströms',
    'eldorado', 'elide', 'falbygden', 'falköpings', 'familjefavoriter', 'felix', 'filippo', 'first',
    'fjällbrynt', 'fontana', 'frebaco', 'galbani', 'garant', 'garofalo', 'gb', 'gefleborgs', 'gogreen',
    'gooh', 'gotlands', 'guldfågeln', 'hatting', 'heinz', 'hellmanns', 'hellmans', 'hemköp', 'hälsans',
    'johnnys', 'kee', 'kelda', 'kesella', 'kikkoman', 'kum', 'kungsörnen', 'kvarn', 'köket', 'larsa', 'lee',
    'leksands', 'lidl', 'lurpak', 'maizena', 'maldon', 'maria', 'mathem', 'mcvities', 'monini', 'nestle',
    'nestlé', 'nonna', 'nordic', 'norrlands', 'norrmejerier', 'pastella', 'philadelphia',
    'polarbröd', 'president', 'price', 'pärsons', 'pågens', 'risenta', 'rummo', 'rydbergs', 'saltå', 'santa',
    'santamaria', 'scan', 'selection', 'sevan', 'skogaholm', 'skärgårdens', 'skånemejerier', 'skånska',
    'slotts', 'tabasco', 'tan', 'tra', 'triumf', 'värmlands', 'västerhavets', 'västkustens', 'wasa',
    'willys', 'xtra', 'yeos', 'yoggi', 'zeinas', 'zeta', 'zetas', 'östgöta',
  };
  // dart format on
}
