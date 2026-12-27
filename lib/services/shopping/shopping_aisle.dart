import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/ingredient_categorizer.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// BUT-2744: the aisle a row on the shopping list goes under, for Swedish and
/// English names. Pure: no Firebase.
///
/// [IngredientCategorizer] answers in between [_first] and [_rest]. It is not
/// extended here, since the import reads "not other" from it as "this is an
/// ingredient" and the pantry reads freshness from it.
///
/// In both lists the first match decides, so a compound stands above the
/// shorter word it holds.
abstract final class ShoppingAisle {
  static const _loanLetters = 'éèêëáàâíîóôúûüçñ';
  static final _before = SwedishWordBoundary.beforeWith(_loanLetters);
  static final _after = SwedishWordBoundary.afterWith(_loanLetters);

  static RegExp _part(String pattern) => RegExp(pattern);
  static RegExp _word(String pattern) => RegExp('$_before(?:$pattern)$_after');
  static RegExp _start(String pattern) => RegExp('$_before(?:$pattern)');
  static RegExp _end(String pattern) => RegExp('(?:$pattern)$_after');

  /// [ShoppingCategory.other] when nothing is recognised.
  static String of(String name) {
    name = name.replaceAll(_instruction, ' ').trim();
    final lower = name.toLowerCase();
    final exception = _match(_first, lower);
    if (exception != null) return exception;
    // The base form finds a plural like "morötter". It can keep the wrong
    // half of a compound ("vin" of "vindruvor"), so the name goes first.
    final base = IngredientProcessor.normalizeIngredientName(name).normalized;
    for (final form in [lower, base]) {
      final category = IngredientCategorizer.categorize(form);
      if (category != ShoppingCategory.other) return category;
    }
    return _match(_rest, lower) ?? ShoppingCategory.other;
  }

  /// What to do with the food: "bönor som du själv blötlägger" holds "ägg".
  static final _instruction = RegExp(
    r'\s+som\s+(?:du|ni|man|jag|vi)\s.*$|blötlägg\S*',
    caseSensitive: false,
  );

  static String? _match(List<(String, RegExp)> rules, String name) {
    for (final (aisle, pattern) in rules) {
      if (pattern.hasMatch(name)) return aisle;
    }
    return null;
  }

  static const _herbs =
      'basilika|timjan|rosmarin|oregano|persilja|dill|mynta|koriander|salvia|'
      'dragon|mejram|gräslök|körvel|örter';

  /// Names [IngredientCategorizer] puts in another aisle, by the word they
  /// begin with or by a shorter word inside them.
  static final List<(String, RegExp)> _first = [
    // "färska eller frysta" leaves the choice to the shopper.
    (
      ShoppingCategory.frozen,
      RegExp('^(?!.* eller ).*$_before(?:(?:djup)?frysta?|frozen)$_after'),
    ),
    // Spices named after the food they are made of or go on.
    (
      ShoppingCategory.spices,
      _end('krydd(?:a|or|mix|blandning)|(?:lök|selleri|ört)s?salt'),
    ),
    (
      ShoppingCategory.spices,
      _part(
        '(?:lök|chili|paprika|ingefärs|senaps|curry|koriander)s? ?pulver|'
        'lökgranulat|citronpeppar|chili ?fl(?:akes|ingor)|curry ?past|'
        '(?:fänkåls|senaps|koriander|selleri|dill)frö|'
        '(?:garlic|onion|chili|curry|mustard) powder|(?:pepper|chilli) flakes',
      ),
    ),
    (
      ShoppingCategory.spices,
      _start(
        '(?:torkad|malen|mald)[et]?a? (?:$_herbs|chili|ingefära|paprika)|'
        'rökt paprika|(?:$_herbs|chili|ingefära),? (?:torkad|malen)|enbär',
      ),
    ),
    (ShoppingCategory.veg, _part('färska? (?:$_herbs)')),
    (ShoppingCategory.meat, _end('(?:fläsk|gris|kalv|ox|lamm)lägg')),
    (
      ShoppingCategory.dryGoods,
      _start(r'torkade (?:\S+ ){0,2}\S*bön'),
    ),
    (
      ShoppingCategory.spices,
      _word('(?:ground|dried) coriander|coriander (?:seeds?|powder)'),
    ),
    // Seasoned with the animal, sold with the sauces.
    (
      ShoppingCategory.pantry,
      _part(
        'bul[jg]ong?|fond(?!ue|ant)|harissa|chutney|ketchup|majonn?äs|'
        '(?:fisk|ostron|vitlöks|peppar|svamp|citron|sallads|grill|hamburger|'
        'kebab) ?(?:sås|dressing)|[a-zåäö]marinad|(?:chili|miso|sardell|'
        'ansjovis)pasta|(?:fish|oyster) sauce|'
        '(?:chicken|beef|fish|vegetable) (?:stock|broth)',
      ),
    ),
    (ShoppingCategory.snacks, _part('marabou|mjölkchoklad|polkagris')),
    (ShoppingCategory.snacks, _start('pepparkak|smörgåskex')),
    (
      ShoppingCategory.pantry,
      _part(
        '(?:nöts?|mandel|cashew)smör|(?:peanut|almond|cashew|nut|cookie) butter|'
        '(?:smörgås|salt|ättiks|boston)gurk|äpp[el]{2}mos|[a-zåäö]gelé$_after|'
        'marmelad',
      ),
    ),
    (
      ShoppingCategory.pantry,
      _start(r'(?:inlagd|syltad|picklad)[ea]? (?!\S*(?:sill|strömming))'),
    ),
    (
      ShoppingCategory.canned,
      _part(
        'kokos(?:grädd|kräm|creme)|coconut (?:milk|cream)|smörbön|kondenserad mjölk|'
        'condensed milk|(?:tomat|tomar|paprika)puré?e?$_after|'
        'tomatsås|(?:krossade|passerade|soltorkade) (?:$_before\\S+ )?'
        '\\S*tomat|passata|(?:crushed|canned|diced|sun-dried) tomato|'
        'tomato (?:paste|sauce|pur)',
      ),
    ),
    (
      ShoppingCategory.dryGoods,
      _part(
        'nudl|noodle|stärkelse|maizena|arrowrot|arrowroot|starch|kakaosmör|'
        '(?:potatis|kikärts|mandel)mjöl(?!k)|corn ?flakes',
      ),
    ),
    (ShoppingCategory.dryGoods, _start('flax ?seed')),
    (ShoppingCategory.fish, _start('kolja|fiskkött|ostron(?!skivling)')),
    // The oil itself, not what lies in it or is fried in it.
    (
      ShoppingCategory.dryGoods,
      RegExp(r'^(?!.*(?:smör| i | och | eller |,)).*olja$'),
    ),
    (
      ShoppingCategory.pantry,
      RegExp(r'^(?!.*(?:chips| i | och | eller |,)).*(?:vinäger|vinegar)$'),
    ),
    (
      ShoppingCategory.dairy,
      _part(
        'cr[eèé]me? ?fr[ae][iî]che|(?:havre|soja|mandel|ris|kokos)dryck|'
        'salted butter',
      ),
    ),
    (
      ShoppingCategory.veg,
      _part(
        's[ck]h?ar?lott|citrongräs|citronmeliss|limeblad|lemongrass|'
        'äggplant|ostronskivling|pepparrot|sockerärt|sugar ?snap|snap pea|snow pea|'
        'smörgåskrasse|plommontomat|chilipeppar|haricots? verts?|'
        '(?:gröna?|bryt|vax|bond) ?bön|green bean',
      ),
    ),
    (ShoppingCategory.fruit, _part('(?:citron|lime)juice')),
  ];

  /// Names [IngredientCategorizer] does not recognise.
  static final List<(String, RegExp)> _rest = [
    // Baking, and what is made from another aisle's food.
    (
      ShoppingCategory.dryGoods,
      _part(
        'bakpulver|bikarbonat|kakao|cacao|vanilj|(?:torr|snabb|närings)jäst|'
        '(?:instant|inaktiv) jäst|${_before}b-?jäst|mandel ?extrakt|'
        'mandelmassa|mandelspån|strössel|gelatin|marsipan|russin|nyponpulver|'
        '(?:karamell|livsmedels|mat)färg|pizzamix|sötningsmedel|stevia|melass|'
        'muscovado|demerara|natron|pektin|korint|vetegrodd|psyllium|'
        '(?:solros|pumpa|pinje)k[äa]rn|'
        'kokos(?!nöt)',
      ),
    ),
    (
      ShoppingCategory.dryGoods,
      _word(
        'baking (?:soda|powder)|flour|sugar|cocoa(?: powder)?|oats|yeast|'
        '(?:vanilla|almond) extract|chick ?peas?|black[ -]eyed peas|'
        'dried (?:[a-z-]+ )?peas|cream of tartar',
      ),
    ),
    (
      ShoppingCategory.dryGoods,
      _start(
        'couscous|bulgur|quinoa|polenta|matvete|tagliatelle|rigatoni|penne|'
        'lasagn|fusilli|farfalle|linguine|fettuc|makaron|macaroni|gnocchi|'
        'orzo|cannelloni|tortellini|ravioli|cous cous|linguini|pappardelle|'
        'orecchiette|spagetti|vermicelli|udon|ramen|bovete|dinkel|hirs|'
        'granola|musli|sesam|farin$_after',
      ),
    ),
    (ShoppingCategory.dryGoods, _end('gryn|sikt|kli')),
    // Condiments, above the vegetable or fruit they are made of.
    (
      ShoppingCategory.pantry,
      _part(
        'sweet chili|chili ?sås|sriracha|sambal|gochujang|ketjap|pesto|tahini|'
        'dijon|aioli|tabasco|worcester|hoisin|teriyaki|(?<!r)ättik|sirap|syrup|'
        'liquid smoke|kapris|cornichon|pickles|kimchi|ajvar|guacamole|'
        r'soya(?=\s*(?:[,(]|$))|wasabi|remoulad|b[eé]arnaise|balsamico|tapenad|tamari|mirin',
      ),
    ),
    (
      ShoppingCategory.pantry,
      _end('sås(?:er)?|dressing|${_before}salsa|${_before}miso|sauce|vinegar'),
    ),
    (ShoppingCategory.pantry, _word('(?:gröna |svarta )?oliver|olives|agave')),
    (
      ShoppingCategory.spices,
      _part(
        'kanel(?!gif|snäck)|kardemumma|kummin|gurkmeja|muskot(?!pump)|lagerblad|saffran|cayenne|'
        'masala|ras el hanout|kryddnejlik|stjärnanis|gochugaru|mejram|'
        'bockhornsklöver|chipotle|tandoori|örtblandning',
      ),
    ),
    (
      ShoppingCategory.spices,
      _word(
        'nejlik(?:a|or)|torkade örter|berbere|baharat|dukkah|'
        'anis(?:frön?)?|sumak|sumac|zaatar|msg|vegeta|seasoning|spices?|cumin|cinnamon|'
        'turmeric|nutmeg|paprika powder|thyme|bay lea(?:f|ves)|chili powder',
      ),
    ),
    (ShoppingCategory.dryGoods, _end('frön?')),
    (
      ShoppingCategory.frozen,
      _part(
        'pommes|isbitar|filodeg|filo pastry|wonton|quorn|'
        r'vego\S*färs|ice cream|ice cubes',
      ),
    ),
    // Named after a vegetable, a herb or milk.
    (ShoppingCategory.drinks, _word('ginger (?:ale|beer)')),
    (
      ShoppingCategory.snacks,
      _word('after eight|chocolate(?! milk)|crackers?|cookies?'),
    ),
    (
      ShoppingCategory.veg,
      _part('salladsärt|ärtskott|färska? (?:gröna )?ärt|fresh (?:green )?peas'),
    ),
    (
      ShoppingCategory.dryGoods,
      _start('(?:gula|torkade) ärt|split peas'),
    ),
    (ShoppingCategory.frozen, _word('ärt(?:a|or|er)|(?:green )?peas')),
    (
      ShoppingCategory.dairy,
      _part(
        'halloumi|grana padano|parmigiano|pecorino|gruy[eè]re|manchego|'
        'gorgonzola|burrata|mozarella|philadelphia|kefir|margarin|matfett|'
        'pajdeg|pizzadeg|matlagningsbas|hummus|tzatziki|gouda|edamer|'
        'emmental|herrgård|västerbotten|svecia|havarti|camembert|ch[eè]vre|'
        'blåmögel|provolone|roquefort|paneer|långfil|skyr|smetana|labneh|'
        'kesella|bregott',
      ),
    ),
    (ShoppingCategory.dairy, _word('jäst')),
    // Meat and fish. "färs" is not the start of "färsk".
    (ShoppingCategory.fish, _word('fiskfärs|fisk')),
    (
      ShoppingCategory.meat,
      _end(
        r'färs|stek|ox(?:filé|file|bringa|kind|svans|rulle)|högrev|'
        '(?:inner|ytter)fil[eé]|innanlår|schnitzel|wurst',
      ),
    ),
    (
      ShoppingCategory.meat,
      _start(
        'kalv(?!dans)|älg(?!ört)|renskav|hjort(?!ron)|rådjur|vilt|lever(?!ans)|'
        'revben|chorizo|salami|salsiccia|prosciutto|pancetta|pastrami|'
        'mortadella|pepperoni|kassler|isterband|karr[eé]|spare ?ribs|'
        'blodpudding|kanin|vaktel|ank(?:bröst|lår|lever)|'
        'gås(?:bröst|lever|filé)?$_after|chicken|beef|pork|turkey|sausage',
      ),
    ),
    (ShoppingCategory.meat, _word('steaks?|ham')),
    (
      ShoppingCategory.fish,
      _start(
        'strömming|sardell|ansjovis|sardin|kummel|öring|röding|spätta|'
        'rödspätt|abborr|gös|gädd|flundra|hälleflundr|piggvar|marulk|tilapia|'
        'pangasius|kaviar|(?:löj|stenbits|sik|forell)rom|forell|'
        '(?:flod|havs|signal|insjö)?kräft|scampi|surimi|regnbåg|'
        '(?:sjö|röd)tunga|'
        'skaldjur|calamari|anchov|salmon|shrimp|prawn|tuna',
      ),
    ),
    (
      ShoppingCategory.fish,
      _word('(?:sej|sik|ål|stenbit)(?:filé(?:er)?)?|cod|fish'),
    ),
    // Vegetables and herbs. "chilifrukt" stands before "frukt".
    (
      ShoppingCategory.veg,
      _word(
        '(?:kron)?dill(?:kvist(?:ar)?|vippor|kronor)?|mynta(?:blad)?|'
        '(?:silkes)?tofu|temp(?:eh|é)|krasse|dragon|salvia|körvel|okra|'
        '(?:färska |blandade )?örter|libbsticka|'
        'chili(?:n|er|es|frukt(?:er)?)?(?! con carne)|chilli(?:es)?(?! con carne)|squash|rovor|rova|'
        'garlic|onions?|parsley|cilantro|coriander|cauliflower|mint|ginger|carrots?|potato(?:es)?|'
        'mushrooms?|spinach|lettuce|cabbage|celery|cucumber|bell peppers?|'
        'eggplants?|butternut',
      ),
    ),
    (
      ShoppingCategory.veg,
      _part(
        'persilj|koriander|ingefära|jalape[nñ]o|böngrodd|rättik|rädis|'
        'romanesco|palsternack|pumpa|purjo|ru[c]+ola|kronärtskock|minimajs|'
        'majskolv|groddar|kantarell|karl-?johan|murkl|tryffel|stensopp|'
        'portabell|shiitake|ärtskock|endiv|svartrot|haverrot|rotabagga|daikon|'
        'polkabet|gulbet|bambuskott|isberg|pak ?choi|bok ?choy|edamame|rotsak|rotfrukt|'
        'grönsak(?!sburg|ssopp)|ätbara blommor',
      ),
    ),
    (
      ShoppingCategory.canned,
      _word('(?:socker)?majs(?:korn)?|(?:sweet)?corn|beans'),
    ),
    // Dairy in English, below the foods with "butter" or "cream" in the name.
    (
      ShoppingCategory.dairy,
      _word('butter|buttermilk|cream|milk|cheese|yogh?urt|eggs?'),
    ),
    (
      ShoppingCategory.snacks,
      _word(
        '(?:söt|bitter)?mand(?:el|lar)|pekan|pistage|kastanj(?:er)?|maräng(?:er)?|'
        'digestive(?:kex)?|[a-zåäö]+nöt(?<!kokosnöt)|nuts?|almonds?|'
        'cashews?|peanuts?|walnuts?|pecans?',
      ),
    ),
    (
      ShoppingCategory.fruit,
      _end(
        'bär|frukt(?:er)?|persik(?:a|or)|[ck]lementin(?:er)?|satsumas?|'
        'physalis|guava|litchi|pomelo|moreller|bigarråer|kvitten|lingon|kokosnöt|rabarber|fikon|dadlar|'
        'mandarin(?:er)?|nektarin(?:er)?|aprikos(?:er)?|'
        'granatäppelkärnor|papaya|hjortron|smultron|${_before}apples?|'
        '${_before}bananas?|${_before}oranges|berries|${_before}lemons?|'
        '${_before}limes?|pineapple|${_before}peach(?:es)?|mango(?:es)?',
      ),
    ),
    (
      ShoppingCategory.breadGrain,
      _start(
        'kanelgif|kanelsnäck|crostini|pinsa|baguette|ciabatta|focaccia|krutong|skorp|panko|'
        'pizzabott|tacoskal|(?:pita|naan)$_after|kavring|bread|buns?$_after|breadcrumbs',
      ),
    ),
    (
      ShoppingCategory.drinks,
      _word(
        'tepåsar?|teblad|tea|coffee|cognac|konjak|whiske?y|vodka|gin|rom|'
        'brandy|calvados|vermouth|punsch|glögg|snaps|akvavit|sake|matcha|'
        '(?:jul|påsk|äppel)?must|[a-zåäö]+(?:likör|saft)|'
        'likör|sherry|prosecco|champagne|tonic|(?:fläder)?saft|wine|beer|water',
      ),
    ),
  ];
}
