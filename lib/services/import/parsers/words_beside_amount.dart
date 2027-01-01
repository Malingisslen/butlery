import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// The words beside an amount that are no food, for `FoodsBesideAmount`. Any
/// other word there is read as a food nobody knows, so that the recipe is
/// unknown and not free: a word missing here costs a warning.
abstract final class WordsBesideAmount {
  static bool opensStep(String word) => _step.hasMatch(word);

  /// "Drain the pasta" names a food, and is a step.
  static bool isStep(String part) {
    final words = part.trim().toLowerCase().split(' ');
    return words.length > 2 &&
        opensStep(words.first) &&
        const {'the', 'a', 'an', 'en', 'ett'}.contains(words[1]);
  }

  /// "En stor skål" and "blandningen", and not "en skål zhoug", "zhoug mixture"
  /// or "zhoug med en sked".
  static bool isThing(List<String> words) {
    if (words.length == 1 && _made.hasMatch(words.single)) return true;
    final parts = [<String>[]];
    for (final word in words) {
      _joins.contains(word.toLowerCase())
          ? parts.add([])
          : parts.last.add(word);
    }
    return parts.every((p) => p.isNotEmpty && _tool.hasMatch(p.last));
  }

  static const _joins = {'med', 'with'};

  /// What a step goes on with: "1 msk smör och flambera". No endings, since
  /// giardiniera is a food.
  static final _step = RunTogetherSigns.signOf(
    r'^(?:addera|arrangera|avglasera|balansera|blanchera|deglacera|dekorera|emulgera|'
    r'fermentera|filtrera|flambera|fritera|garnera|glasera|gratinera|'
    r'justera|karamelli?sera|kombinera|konservera|kontrollera|lackera|'
    r'legera|marinera|massera|montera|panera|passera|placera|pochera|'
    r'portionera|reducera|repetera|reservera|sautera|separera|servera|'
    r'temperera|tranchera|aromatisera|emulsionera|infusera|inkorporera|'
    r'macerera|marmorera|parera|sortera|carameli[sz]e|tenderi[sz]e|'
    r'sockra|sizzle|reserve|njut|njuta|ät|äta|avsluta|baka|bred|droppa|duka|fortsätt|'
    r'fyll|förbered|förvara|gnid|hetta|hoppa|klappa|klicka|knåda|krama|'
    r'kör|känn|mortla|mosa|mät|picka|platta|prova|puttra|putsa|ringla|rosta|'
    r'rulla|sikta|simma|skaka|skopa|skrapa|slå|stöt|hoppas|skumma|smula|snurra|spara|sprid|'
    r'spritsa|stoppa|svalna|testa|torka|tryck|täck|ugnsbaka|upprepa|vik|vila|'
    r'vrid|vänd|vänta|välj|väg|öppna|(?:blanda|koka|stek|vispa|servera|grädda|'
    r'steka|hälla|värma)s|hälls|läggs|'
    r'adjust|allow|arrange|beat|blend|blitz|broil|brown|brush|check|chill|chop|'
    r'coat|combine|continue|cool|cover|crush|cut|deglaze|devour|dice|dip|divide|'
    r'drain|drizzle|dust|eat|fill|finish|flip|fold|form|freeze|garnish|get|go|'
    r'grate|grill|grind|keep|knead|layer|leave|make|marinate|mash|melt|mince|'
    r'pat|peel|place|poach|preheat|press|process|pulse|reduce|refrigerate|'
    r'remove|repeat|rest|rinse|roast|roll|rub|saut[eé]|save|scramble|scrape|'
    r'sear|serve|set|shape|share|sift|slice|soak|spread|sprinkle|start|steam|'
    r'store|strain|sweat|swirl|taste|thicken|toast|top|toss|transfer|turn|use|'
    r'wait|warm|whisk|wipe|work|wrap|assemble|discard|dump|dunk|emulsify|'
    r'ensure|increase|invert|ladle|lay|lift|loosen|lower|measure|move|open|'
    r'pack|pop|prepare|prick|pull|push|raise|reheat|remember|return|scatter|'
    r'scoop|score|separate|shred|skim|smash|soften|squeeze|stretch|stuff|'
    r'submerge|tear|tilt|tip|trim|tuck|uncover|unwrap|weigh)$',
  );

  /// What a sentence sets beside an amount that nobody eats, or that the recipe
  /// has already made: "2 dl vatten och en visp", "1 dl grädde och smeten".
  static final _tool = RunTogetherSigns.signOf(
    r'^\p{L}*(?:visp|skål|kastrull|panna|form|bunke|slev|sked|spatel|'
    r'gaffel|kniv|ugn|plåt|papper|folie|mixer|durkslag|kavel|minut|sekund|'
    r'timm|grad|person|portion)(?:e?n|e?t|an|ar|er|or)?$|^(?:sil(?:en)?|grytan?)$|'
    r'^(?:bowl|pan|pot|skillet|spoon|spatula|fork|knife|oven|tray|foil|paper|'
    r'minute|second|hour|degree|serving|temperature)s?$',
  );

  static final _made = RunTogetherSigns.signOf(
    r'^(?:(?:blandning|smet|deg|rör|mass|fyllning|sås|spad)(?:en|et|an|a)|'
    r'soppan|smet|deg|mixture|batter|dough|filling)$',
  );

  /// "Knaprigt", "chilled", and not "seaweed".
  static bool describes(String word) => _describes.hasMatch(word);

  static final _describes = RunTogetherSigns.signOf(
    r'^\p{L}{3,}(?:igt?|[^\Weo]ed|[^\Wl]ly)$|^gyllen(?:e|brun[at]?)$|'
    r'^(?:golden|foaming|foamy|bubbly|bubbling|fluffy|smooth|tender|crisp|'
    r'crispy|warm|hot|cold|soft|nice|good|tasty|generous|best|bästa)$',
  );

  /// Before a food and never before a step: "a drizzle", "en rulle".
  static const article = {
    'a', 'an', 'the', 'some', 'my', 'your', 'our', 'en', 'ett', 'lite', //
    'min', 'mitt', 'mina', 'någon', 'något', 'några', 'litet',
  };

  /// What is said of a food or an amount.
  static const filler = {
    'lite',
    'litet',
    'några',
    'någon',
    'något',
    'en',
    'ett',
    'gärna',
    'helst', //
    'kanske', 'också', 'även', 'eventuellt', 'ev', 'skvätt', 'klick', 'nypa',
    'näve', 'handfull', 'rejäl', 'massor', 'mycket', 'min', 'mitt', 'mina',
    'av', 'a', 'an', 'the', 'some', 'of', 'little', 'bit', 'handful', 'pinch',
    'splash', 'my', 'also', 'maybe', 'eller', 'or', 'god', 'goda', 'gott',
    'klar', 'klart', 'klara', 'färdig', 'färdigt', 'färdiga', 'redo', 'ready',
    'smaklig', 'måltid', 'grov', 'grovt', 'fin', 'fint', 'allt', 'alltihop',
    'resten', 'annat', 'andra', 'snabbt', 'enkelt', 'billigt', 'nyttigt',
    'liknande',
    'dylikt',
    'mera',
    'typ',
    'ungefär',
    'everything',
    'anything',
    'else',
    'stuff',
    'easy',
    'quick',
    'simple',
    'delicious',
    'done',
    'more',
    'other',
    'things',
    'own',
    'few',
    'egen',
    'eget',
    'egna',
    'sin',
    'sitt', 'sina', 'din', 'ditt', 'dina', 'vår', 'vårt', 'våra', 'your',
    'our', 'den', 'det', 'de', 'this', 'that', 'voila', 'voilà',
  };

  /// "Senap och sen zhoug".
  static final next = RunTogetherSigns.signOf(
    r'^\s*(?:sen|sedan|därefter|then)\s+',
  );

  static final measured = RunTogetherSigns.signOf(
    r'^(?:(?:a|an|my|some|the|en|ett|lite)\s+)(?:\p{L}+\s+){1,3}(?:of|av)\s+(?!(?:my|our|your)\s+own)',
  );

  /// "Until foaming and golden": the state goes on.
  static final state = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:until|tills)(?!\p{L})',
  );

  /// "The pasta water" is not the pasta.
  static final itsWater = RunTogetherSigns.signOf(
    r'(?:pasta|spaghetti|noodles?|rice|ris|potato(?:es)?|potatis)\s+'
    r'(?:water|vatten|spad)(?!\p{L})',
  );

  static final opensPair = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:både|both)(?!\p{L})',
  );

  static final cookingWater = RunTogetherSigns.signOf(
    r'(?:pasta|kok|potatis)(?:vatten|spad)|water',
  );

  /// A line cut in two after its measure: "1 msk. Dijonsenap".
  static final measureLast = RunTogetherSigns.signOf(
    r'(?:\d|(?<!\p{L})(?:en|ett|två|tre|halv|one|a))\s*(?:msk|tsk|krm|dl|cl|ml|tbsp|tsp)\.?$',
  );

  static final unitFirst = RunTogetherSigns.signOf(
    r'^[\d½¼¾,./ -]+(?:msk|tsk|krm|dl|cl|ml|g|kg|cups?|tbsp|tsp|oz)(?!\p{L})',
  );

  static final verb = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:är|blir|ska|kan|får|måste|bör|finns|tar|har|gör|går|passar|'
    r'behöver|räcker|smakar|doftar|luktar|känns|ser|blev|var|was|smells|tastes|looks|använd(?:er)?|sedan|sen|därefter|medan|jag|du|vi|'
    r'man|det|den|then|it|you|we|is|are|can|will|add|stir|mix|cook|serve|'
    r'bake|boil|fry|let|bring|season|simmer|pour|put|enjoy|heat)(?!\p{L})',
  );

  static final participle = RunTogetherSigns.signOf(r'\p{L}{3,}(?:ad|ade|at)$');

  static final takes = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:jag|vi|i|we)\s+(?:\p{L}+\s+)?(?:tar|har|använder|take|use|'
    r'add)\s+(?:(?:alltid|gärna|bara|i|always)\s+)?',
  );

  static final forExample = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:t\.?\s?ex|bl\.?\s?a|e\.g|exempelvis)(?!\p{L})\.?',
  );

  static final spelledOut = RunTogetherSigns.signOf(
    r'^(?:(?:en|ett|två|tre|fyra|fem|sex|ett par|någon|något|några|a|an|a couple of|a few|one|two|three|four|'
    r'five|six|half a)\s+(?:\p{L}+\s+){0,2}'
    r'(?:(?:mat|te)?sked(?:ar)?|spoon(?:ful)?s?|deciliter|näve|nävar|handfull|skvätt|klick|klunk|'
    r'handfuls?|pinch|splash|dollop|knob|'
    '${RunTogetherSigns.unit})(?!\\p{L})(?:\\s+of(?!\\p{L}))?|'
    r'(?:(?:två|tre|fyra|fem|sex|two|three|four|five|six)\s+|'
    r'(?:ett|en|an|one)\s+(?=ägg|egg)))',
  );

  /// Where what is said of the food goes over into the rest of the sentence.
  static final goesOn = RunTogetherSigns.signOf(
    r'[.!?:]|(?:^|\s)(?:i|på|till|för|som|när|så|innan|tills|om|per|in|on|to|for|'
    r'into|when|until|as|if|ur|från|from|which|brukar)(?!\p{L})|\sthat(?!\p{L})',
  );

  static final refusal = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:utan|inte|ej|aldrig|ingen|inga|inget|men|istället|stället|'
    r'mot|without|not|no|never|but|instead)(?!\p{L})',
  );

  static final shortened = RunTogetherSigns.signOf(
    r'(?<!\p{L})(ca|ev|msk|tsk|krm|dl|cl|ml|st|kg|hg|g|gr|pkt|förp|tbsp|tsp|'
    r'oz|lbs?)\.(?=\s*[\p{L}\d(])',
  );

  static final addedLast = RunTogetherSigns.signOf(
    r'^((?:lite\s+)?\p{L}{3,}(?:\s\p{L}{3,})?)\s+(?:(?:allra\s|till\s)?sist|'
    r'till\s(?:servering|garnering|topping)|på\stoppen|efter\ssmak|'
    r'on\stop|to\sserve|to\staste|to\sgarnish)\.?$',
  );
}
