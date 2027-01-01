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
    r'timm|grad|person|portion|ingrediens)(?:e?n|e?t|an|ar|er|erna|or)?$|^(?:sil(?:en)?|grytan?)$|'
    r'^(?:(?:gryt)?lock(?:et)?|fat(?:et)?|(?:eng[åa]ngs)?handsk(?:e|en|ar|arna)|'
    r'hand(?:en)?|händer(?:na)?|finger|fingrar(?:na)?|fingertopp(?:en|ar|arna)|'
    r'bit(?:en|ar|arna)?|värmen?|dag(?:en)?|tid(?:en)?|stund(?:en)?|kväll(?:en)?|'
    r'natt(?:en)?|morgon(?:en)?|lid|day|night|while|meantime|hands?|fingers?|fingertips?|gloves?|plate|heat)$|'
    r'^(?:bowl|pan|pot|skillet|spoon|spatula|fork|knife|oven|tray|foil|paper|'
    r'minute|second|hour|degree|serving|temperature|ingredient)s?$',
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
    r'^\s*(?:(?:och|and)\s+)?(?:sen|sedan|därefter|then|(?:om\s+(?:du|ni|man)\s+(?:vill|har)|'
    r'if\s+you\s+(?:like|want|have))(?!\s+(?:ha|to)(?!\p{L})))\s+',
  );

  /// What a sentence says between two foods: "om du vill ha", "och sedan".
  static final aside = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:om\s+(?:(?:du|ni|man)\s+(?:vill|har|gillar|önskar|tycker|orkar|kan)|så\s+önskas)'
    r'(?:\s+(?:ha|det|hemma|om)(?!\p{L}))*|'
    r'if\s+(?:you\s+(?:like|want|have|wish|prefer)|desired)(?:\s+(?:to|it|some|any)(?!\p{L}))*|'
    r'(?<!(?:ringla|klicka|skeda|blanda|vispa|strö|sprid|häll|lägg|rör|vänd|toppa)\s)sedan|sen|därefter|then)(?!\p{L})',
  );

  /// A step that puts in what it goes on with, wherever in the sentence:
  /// "toppa den gärna med", "ringla över", "dip them in".
  static final putsInLate = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:(?:toppa[srd]?|krydda|servera|avsluta|garnera|smaksätt|smaksätta|pensla|'
    r'fyll|blanda|rör|vispa|mixa|ät|njut|strö|bred|marinera|gnid|dekorera|gott|godast|bäst|perfekt|'
    r'good|great|best|serve|top(?:ped)?|season(?:ed)?|finish|garnish(?:ed)?|drizzled?|brush(?:ed)?|'
    r'fill(?:ed)?|mix(?:ed)?|stir|toss(?:ed)?|spread|rub|eat|sprinkled?)'
    r'(?:\s+\p{L}+){0,3}?\s+(?:med|with)|'
    r'(?:(?:ringla|klicka|skeda|blanda|vispa|tillsatt)(?:de|r)?|strö(?:dde|r)?|sprid(?:er)?|spred|häll(?:er|de)?|lägg(?:er)?|lade|rör(?:de)?|vänd(?:er|e)?|bred(?:er|de)?)(?:\s+(?:jag|vi|du|sedan|gärna))*'
    r'(?:\s+(?:i|ner|ned|ut|över|på|till))*|'
    r'tillsätt|addera|välj|add|(?:dip|dunk|doppa)(?:\s+\p{L}+)?\s+(?:in|into|i)|'
    r'(?:drizzle|sprinkle|stir|spoon|fold|mix|blend|whisk|spread|swirl)(?:ed)?(?:\s+(?:in|over|on))?)\s+(?!(?:om|noga|väl|helt|'
    r'länge|genast|runt|sakta|bort|fram|av|ut|upp|i|ner|ned|ihop|samman|till|på|över|'
    r'även|också|in|together|well|until|again|up|out|over|on|occasionally|gently)(?!\p{L}))',
  );

  static final withWord = RunTogetherSigns.signOf(r'\s+(?:med|with)\s+');

  /// Whether an "och" follows [word] in [said].
  static bool joins(String said, String word) => RegExp(
    '(?<!\\p{L})${RegExp.escape(word)}\\s+(?:och|and)\\s',
    unicode: true,
  ).hasMatch(said);

  /// "Vänd dem ibland", "håll koll", "låt stå och dra": no food is named.
  static final saysNoFood = RunTogetherSigns.signOf(
    r'(?:^|\s)(?:dem|dom|them|it|den|det)(?:\s+\p{L}+)?$|^(?:håll|ha)\s+koll(?!\p{L})|^(?:drar?|vilar?|kvar)$|'
    r'(?:\p{L}igare|(?<!jel)ly|\slika|water|vatten)$|sidan(?!\p{L})',
  );

  /// "Gjorde dubbelt recept": how much was made. "Gjorde halva" may be the food.
  static final madeMore = RunTogetherSigns.signOf(
    r'^\s*(?:gör|gjorde|bakade|lagade|körde|tog|made|baked)\s+(?:dubbelt?|dubbla|halvt?|trippelt?|tredubbelt?|double|triple|half)'
    r'(?:\s+(?:a\s+|the\s+)?(?:sats(?:en)?|recept(?:et)?|batch|recipe))?\s*[.!]?\s*$',
  );

  /// "Servera med", "serve the soup with".
  static final servesWith = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:servera[srd]?|server(?:as|at)|served?)(?:\s+[\p{L}\d]+){0,4}?\s+'
    r'(?:med|till|ihop|tillsammans|with|alongside)(?!\p{L})',
  );

  /// What tells that a food lies on the dish or in it: "på toppen",
  /// "strödda över", "fyllda med".
  static final onTheDish = RunTogetherSigns.signOf(
    r'(?<!\p{L})(?:(?:be)?(?:topp|strö|ringl|fyll|varv|garner|klick|skeda|blanda[dt]|rörd|'
    r'täck|pensl|marinera|glasera|gratinera|smaks|krydda|rulla|dränk|drizzl|'
    r'sprinkl|stirr|swirl|fill|stuff|garnish|mixed|layer|coated|toss|dress|spoon|'
    r'brush|spread)\p{L}*|ovanpå|över|over|on\s+top|'
    r'(?:i|in\s+the)\s+(?:såsen|grytan|soppan|röran|salladen|pannan|sauce|stew|soup|pan|pot))(?!\p{L})',
  );

  /// "Zhoug strödd över", "zhoug ovanpå": how the food is put there.
  static final lastOver = RunTogetherSigns.signOf(
    r'(?:\s+(?:strö|ringla|klicka|skeda)\p{L}*)?\s+(?:över|ovanpå)(?=\s*(?:[.,!]|$))',
  );

  /// Where a sentence can go on with a new step.
  static final goesToStep = RunTogetherSigns.signOf(
    r'[,;()]|(?<!\p{L})(?:och|samt|and|men|but|sedan|sen|därefter|then)(?!\p{L})',
  );

  /// "Till servering:", "to serve:": what the foods after it are for.
  static final label = RunTogetherSigns.signOf(r'^[^:\d]{1,40}:\s');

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

  /// A sentence that opens on putting a food in: "Blanda zhoug", "add zhoug".
  /// Not when it goes on with how: "blanda noga", "rör om".
  static final putsIn = RunTogetherSigns.signOf(
    r'^(?:(?:blanda|vispa|mixa|rör|häll|lägg|ha|klicka|strö)'
    r'(?:\s+(?:i|ner|ned|ihop|samman|till|på|över|även|också))*|'
    r'tillsätt|använd|ta|addera|'
    r'(?:stir|whisk|pour|mix|fold|toss|put)(?:\s+(?:in|together))?|add|use|combine)'
    r'\s+(?!(?:om|noga|väl|helt|länge|genast|runt|sakta|bort|fram|av|ut|upp|'
    r'i|ner|ned|ihop|samman|till|på|över|även|också|in|together|'
    r'well|until|again|up|out)(?!\p{L}))',
  );

  static final beside = RunTogetherSigns.signOf(r'\s(?:med|with)\s+');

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

  /// "Glöm inte grädden", "varför inte lite selleri".
  static const urges = {'glöm', 'missa', 'varför', 'why'};

  /// "Inte bara senap", "inte för mycket selleri".
  static const softens = {
    'bara', 'minst', 'för', 'så', 'mycket', 'glömma', 'only', 'just', 'too', //
    'much', 'forget',
  };

  static const no = {
    'inte', 'ej', 'aldrig', 'ingen', 'inga', 'inget', 'not', 'no', 'never', //
  };
  static const without = {'utan', 'without'};
  static const or = {'eller', 'or'};

  /// Not at "eller" and "/": a choice is one row, read as a choice.
  static final between = RunTogetherSigns.signOf(
    r'\s*[,;]\s+|\s*[()]\s*|\s+[+&]\s+|(?:^|\s+)(?:och|samt|and|plus)\s+',
  );

  /// A small letter after the full stop goes on from "el." or "inkl.".
  static final sentenceEnd = RunTogetherSigns.signOf(
    r'(?<=[\p{L})][.!?])\s+(?!\p{Ll})',
    cs: true,
  );
  static final partLabel = RunTogetherSigns.signOf(
    r'^\s*(?:till|för|for)\s+(?:the\s+)?\p{L}+\s*(?::|\s[–-])\s*(?!\d)',
  );

  static final onlyLetters = RunTogetherSigns.signOf(r'\p{L}{3}');
  static final word = RunTogetherSigns.signOf(r"\p{L}+(?:[-'’]\p{L}+)*");
  static final signs = RunTogetherSigns.signOf(r'^[^\p{L}]+');
  static final isCount = RunTogetherSigns.signOf(
    '^(?:${RunTogetherSigns.about}${RunTogetherSigns.num})\\s+(?!${RunTogetherSigns.unit}(?!\\p{L}))',
  );
  static final number = RegExp(r'\d+');
  static final spaces = RegExp(r'\s+');
}
