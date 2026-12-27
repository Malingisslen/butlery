/// The signs [RunTogetherSplitter] looks for: amounts, headings, and words that
/// begin, go on or end a row.
abstract final class RunTogetherSigns {
  static RegExp signOf(String s, {bool cs = false}) =>
      RegExp(s, caseSensitive: cs, unicode: true);

  static const maxLength = 5000;
  static const maxRow = 300;

  /// More numbers than any recipe has. Every one is tried as a new row.
  static const maxNumbers = 200;
  static final number = RegExp(r'\d+|[½¼¾⅓⅔⅛⅜⅝⅞]');

  static const gap = '\u241E'; // a line break, a double space or an emoji
  static final tags = signOf(r'(?:\s*(?:[#.]\S*|\u241E))+\s*$');

  static final emoji = signOf(
    r'(?:[\u{1F000}-\u{1FFFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}\u{2060}]\s*)+',
  );

  static const unit =
      r'(?:dl|cl|ml|liter|l|msk|matsk(?:ed(?:ar)?)?|tsk|tesked(?:ar)?|sked(?:ar)?|krm|kryddmått|kg|kilo|hg|g|gr|gram|st|stycken?|c|cups?|t|tbsps?|tbs|tablespoons?|tsps?|teaspoons?|oz|ounces?|lbs?|pounds?|qt|quarts?|pints?|sticks?|cans?|jars?|box(?:es)?|package|packages|pkgs?|packets?|bunch(?:es)?|cloves?|heads?|slices?|burk(?:ar)?|paket|pkt|pack|påsar?|påse|förp|frp|ask(?:ar)?|klyft(?:a|or)|näve|nävar|kruk(?:a|or)|knippen?|knippor|nypa|nypor|skiv(?:a|or)|bit(?:ar)?|tärning(?:ar)?)';

  static const frac = '½¼¾⅓⅔⅛⅜⅝⅞';

  static const num =
      r'(?:\d+\s+[' +
      frac +
      r']|\d+\s+[1-7]\s?/\s?[2-8](?!\d)|\d+\s*[–-]\s*\d+\s*[' +
      frac +
      r']|\d+(?:[.,/]\d+)?[' +
      frac +
      r']?|[' +
      frac +
      r'])(?:\s*(?:[-–]|to|till|eller|or)\s*(?:\d+\s+[1-7]\s?/\s?[2-8](?!\d)|\d+(?:[.,/]\d+)?[' +
      frac +
      r']?|[' +
      frac +
      r'])(?![\d°]))?';

  static const about =
      r'(?:(?:ca|cirka|circa|c:a|about|approx|drygt|knappt|ungefär|minst|around)\.?\s+)?';

  static final amount = signOf(
    '^$about$num'
    r'\s*(?:(?:stora?|små|liten|litet|large|small|medium|heaping|level|rågade?|strukna?|\(\s*\d+\s*oz\.?\s*\))\s+)?('
    '$unit'
    r'(?![\p{L}])\.?)?(?![\p{L}\d°%]|\s?-\p{L}|\s*(?:mån(?:ader)?|min(?:uter|utes?)?|tim(?:me|mar)?|hours?|hrs?|cm|mm|x|×|inch(?:es)?|grader|degrees)(?!\p{L}))',
  );

  static final innerAmount = signOf(
    r'(?<![\d.,/])(?:\d|[' + frac + r'])\s*' + unit + r'(?![\p{L}])',
  );

  /// Any amount with a unit, "1,5 dl" and "100 g" too, which [innerAmount]
  /// passes by.
  static final wholeAmount = signOf(
    r'(?<![\d.,/])(?:\d+(?:[.,/]\d+)?|[' +
        frac +
        r'])\s*' +
        unit +
        r'(?![\p{L}])',
  );

  static final listHead = signOf(
    r'(?<![\p{L}])(?:ingredienser(?: och mängder)?|ingredients?(?: list)?|(?:det )?du behöver(?: är)?|det här behövs|you(?:.ll| will)? need|what you need|i used|recept på såsen|recept|recipe)\s*(?:\([^)]*\)\s*)?(?:for [^:]{1,30}|till [^:]{1,30})?(?::|\.\.+)[\s\u241E]*|(?<![\p{L}#])(?:(?<caps>INGREDIENSER|INGREDIENTS|Ingredients|Ingredienser)|Recept(?=\s*\([^)]*\)))(?=[\s\u241E])[\s\u241E]*(?:\([^)]*\)[\s\u241E]*)?',
  );

  static final portions = signOf(
    r'^\(?(?:(?:portioner|servings|serves|antal)\s*:?\s*(?:ca\s*|cirka\s*)?\d+(?!\d)(?:\s*[-–]\s*\d+(?!\d))?(?:\s*(?:portioner|port|personer|pers|bitar|st))?|(?:ca\s*|cirka\s*)?\d+(?:\s*[-–]\s*\d+)?\s*(?:portioner|port|personer|pers|bitar|servings|people)(?!\p{L}))\.?\)?\s*:?[\s\u241E]*',
  );

  static final stepsHead = signOf(
    r'(?<=[\s\u241E.)])(?:(?:gör\s+så\s?här|gör\s+såhär|så\s?här gör (?:du|ni|jag)|så\s?här|tillagning|tillvägagångssätt|method|instructions?|how to(?: make(?: it)?)?|directions?|instruktioner|preparation|steps?)\s*[:.]+|(?:GÖR SÅ\s?HÄR|INSTRUCTIONS|DIRECTIONS|METHOD|STEPS|Instructions|Directions|Method|Gör så\s?här|Gör såhär|Tillagning|Så här gör du)(?=[\s\u241E]))[\s\u241E]*|(?<=[\s\u241E.)])(?=1[.)]\s*\p{Lu}\p{Ll})',
  );

  static final stepVerb = signOf(
    r'(?<=[\s\u241E])(?=(?:Sätt|Starta|Skiva|Krydda|Blanda|Tina|Värm|Koka|Stek|Hacka|Skär|Vispa|Rör|Lägg|Häll|Smält|Skala|Finhacka|Mixa|Dela|Bryn|Fräs|Börja|Pressa|Strimla|Riv|Klyfta|Knäck|Ansa|Skölj|Rensa|Torka|Gnid|Marinera|Grilla|Grädda|Baka|Tillsätt|Smörj|Hetta|Kavla|Knåda|Mät|Ta|Låt|Gör|Ugnen|Heat|Preheat|Cut|Place|Mix|Bake|Combine|Add|Put|Cook|Season|Bring|Beat|Blend|Melt|Pour|Stir|Whisk|Toss|Spread|Sift|Grease|Boil|Brown|Cream|Line|Using|Start|First|In an?)[\s])',
    cs: true,
  );

  /// A sentence of prose: a capital, no amounts, and a full stop.
  static final sentence = signOf(
    r'(?<=[\s\u241E])(\p{Lu}\p{Ll}+)(?=(?:\s\p{Ll}[\p{L}’-]*,?){2,}[^•.!(\d\u241E]*[.!](?:\s|$))',
    cs: true,
  );

  static final listStop = signOf(
    r'(?<=[\s\u241E.)])(?=\*?(?:pan size|tips?(?: för [^:]{1,30})?|notes?|obs|utrustning|equipment|nutrition|macros|näringsvärde)\s*[*:])',
  );

  static final joins = {
    'eller', 'or', 'och', 'and', 'à', 'á', 'a', 'med', 'with', 'av', 'of', //
    'plus', '+', '&', 'till', 'to', 'for', 'för', 'på', 'i', 'in', 'x', 'per',
    'motsv', 'motsv.', 'motsvarande', '=', '/', 'ca', 'ca.', 'cirka', 'about',
    'drygt', 'knappt', 'från', 'ungefär', 'minst', 'motsvarar', 'gärna',
    'eventuellt', 'ev', 'ev.', 'sidan', 's.', 'sid', 'sid.', 'sida', 'en',
    'ett', 'några', 'into', 'by', 'saft', 'saften', 'totalt', 'extra', 'typ',
    'the', 'an', 'from', 'är', 'x.', 'one', 'then', 'halv',
    'halva', 'hel', 'höns-', 'approx', 'around',
  };

  static final heading = signOf(
    r'^(?:(?:for|to|till|för)\s+(?:the\s+)?)?\p{Lu}[\p{L}’-]*(?:\s+(?!\d)[\p{L}&/’-]+){0,3}\s*:(?=[\s\u241E]|$)',
  );

  static final capsHeading = signOf(
    r'^\p{Lu}{4,}(?:\s+(?:\p{Lu}{2,}|&))*(?=[\s\u241E])',
    cs: true,
  );

  static final knownHeading = signOf(
    r'^(?:(?:for the|till|för|for)\s+\p{L}+(?:\s+\p{L}+)?|(?:\p{L}*deg|\p{L}*fyllning|topping|\p{L}*sås|\p{L}*marinad|glasyr|garnering|till servering|servering|tillbehör|dressing|botten|\p{L}*kräm|\p{L}*lag|smulor|seasoning(?: mix)?|marinade|sauce|filling|(?:\p{L}+ )?dough|crust|garnish|glaze|frosting|dessutom|övrigt))(?=[\s\u241E]+(?:[•*-]\s*|\u241E\s*)?(?:ca\s+|cirka\s+|about\s+)?[\d'
    '$frac])',
  );

  static final forServing = signOf(
    r'^(?:till servering(?:en)?|till garnering|for serving|to serve|for garnish)(?=[\s\u241E])',
  );

  static final talk = signOf(
    r'°|\d\s*min\b|\bugn(?:en)?\b|\boven\b|(?<!\p{L})(?:jag|du|vi|kör|har|gilla|spara|följ|enjoy|follow|like|save|your|you|i)(?!\p{L})',
  );

  static final wordStart = signOf(r'(?<=^|[\s\u241E])(?=[^\s\u241E])');

  static final lead = signOf(
    r'^(?:lite|en aning|(?:fin)?rivet (?:skal|zest)|skal(?:et)? av|(?:den )?(?:pressad )?saft(?:en)? (?:av|från)|en (?:nypa|klick|näve|skvätt|knippe|bit|hel|halv)|ett (?:knippe|kryddmått)|några (?:korn|strån|kvistar|blad|droppar|skivor|klyftor|färska)|eventuellt|ev\.?|(?:a )?(?:handful|pinch|dash|drizzle|splash|squeeze|juice|zest) of|valfri|salt (?:och|&|and|\+)|salt,)\s',
  );

  /// Words that need what follows, also over a line break.
  static const ties = {
    'eller',
    'or',
    'och',
    'and',
    '+',
    '&',
    'av',
    'of',
    'ca',
  };

  static final unitWord = signOf('^$unit\\.?\$');

  /// A describing word whose food is still to come: "2 gula | lökar".
  static final describes = signOf(
    r'^(?:annat|annan|andra|other|gula?|gul|röda?|röd|vita?|vit|gröna?|grön|svarta?|färska?|färsk|torra|torkade?|torkad|små|stora?|cream|hela?|mogna?|mjölig|fast|fasta|kryddade?|kryddad|klippt|vispad|flagat|nymalen|nymald|konserverad|rostade?|ångkokt|\S*(?:skuren|skurna|riven|rivna|rivet|hackade?|hackad|kokta?|rökta?|mald|malda?|malen|frysta?|salta|saltade?|pressade?|pressad|skalade?|strimlad|strimlade?)|shredded|chopped|grated|minced|fresh|freshly|ground|sliced|cooked|dried|diced|crushed|frozen|melted|red|green|white|black|large|small|medium|toasted|boiled|softened|beaten|canned|whole|dry|hot|sweet|sour)$',
  );

  static final prepared = signOf(
    r'^(?:\S*(?:skuren|skurna|riven|rivna|hackade?|hackad|skivade?|skivad|strimlade?|strimlad|kokta?|pressade?|pressad|skalade?|tärnade?|tärnad|delade?|delad|bitar|skivor|varma|smält|rumsvarmt?)|chopped|sliced|minced|diced|drained|rinsed|crushed|melted|beaten|optional|grated|shredded|sifted|softened|peeled|halved|quartered|cubed|cooked|crumbled|divided|cubes|pieces|frozen|thawed|juiced|toasted)\W?$',
  );

  static final purpose = signOf(
    r'(?:till|för|for|to)\s+(?:(?:the|en)\s+)?(?:formen|pensling|stekning|fritering|garnering|servering|utbakning(?:en)?|utbakning|kavling|dekor(?:ation)?|garnish|frying|serving|serve|taste|brushing|dusting|greasing|smak|formarna|plåten|pan)$',
  );

  static final swedish = signOf(
    r'(?<!\p{L})(?:dl|msk|tsk|krm|matsked(?:ar)?)(?!\p{L})',
  );

  static final alone = {
    'salt',
    'peppar',
    'svartpeppar',
    'vitpeppar',
    'pepper',
  };

  static final saltAnd = signOf(
    r'^(?:\p{L}*salt|havssalt)\s*(?:och|&|and|\+)\s*(?:\p{L}+\s)?\p{L}*pep',
  );

  static final saltAlone = signOf(
    r'^(?:(?:fling|havs|ört)?salt|svartpeppar|vitpeppar|peppar)(?=[\s,(]|$)(?!\s(?:pork|beef|fläsk|kött))',
  );

  static const saltKinds = {
    'garlic',
    'onion',
    'celery',
    'sea',
    'kosher',
    'table',
    'seasoned',
    'fine',
    'coarse',
    'grovt',
    'fint',
    'lite',
    'hela',
    'nymalen',
    'nymald',
    'mald',
  };

  static final adverb = signOf(
    r'(?:,|(?<!\p{L})(?:fint|grovt|tunt|och|and|&|eller|or|finely|thinly|roughly|coarsely|lightly|well|i|into|in|small|små))\s+\S+(?:\s\S*(?:bitar|skivor|cubes|pieces))?$',
  );

  static const nameEnds = {
    'salt',
    'pepper',
    'sugar',
    'flour',
    'soda',
    'powder',
    'eggs',
    'oregano',
    'paprika',
    'cinnamon',
    'oil',
    'parsley',
    'nutmeg',
    'cumin',
    'vanilla',
    'thyme',
    'margarine',
    'ketchup',
    'mayonnaise',
  };

  static final goesOn = signOf(
    r'^(?:sauce|jack|flakes|cheese|tortillas?|extract|essence|ice|pudding|wafers?|beans?|yog\w+|cookies?|snap|pork|spray|pastry|rolls?|noodles?|mix|cream|milk|steaks?|strips?)(?!\p{L})',
  );

  static final linked = signOf(
    r'(?:\+|&|/|=|(?<!\p{L})(?:eller|or|och|and|à|á|a|ca|per|motsvarande|plus|av|of|about|från|till|to|for|x|totalt|knappt|drygt|i|in|with|med)\.?|,)\s*(?:ca\.?\s*|drygt\s*|\d[\d.,/–-]*\s*)?$',
  );

  static final goesOnAfter = signOf(
    r',\s+(?:(?:finely|thinly|coarsely|roughly|fint|grovt|tunt)\s+)?(?:chopped|sliced|minced|diced|drained|rinsed|crushed|melted|beaten|grated|shredded|sifted|softened|peeled|halved|cubed|hackade?|skivade?|strimlade?|pressade|tärnade?)\s+(?!and|or|och|eller|into|in|i|to|for|till|if|with|med|fint|very|well|separately|finely|small|på)\p{L}{3,}(?:\s\p{L}+)*$',
  );

  static const notAFood = {
    'saft',
    'extra virgin',
    'mince',
    'minced',
    'mjölig',
  };
}
