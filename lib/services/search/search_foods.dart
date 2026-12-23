import 'package:butlery/services/search/search_meaning.dart';

/// Foods, kinds of dish, kitchens and diets. Data only.
///
/// Cuisines, diets and dish shapes come from the menu's lexicon as well, so a
/// word the week's wish understands is understood here too.
const searchFoods = <SearchMeaning>[
  // Foods with many names.
  SearchMeaning(
    'fisk|fisken|fiskar|fiskrätt|fiskrätter|fiskmiddag|fish',
    tags: {'fisk', 'lax', 'torsk', 'sill'},
    foods:
        'lax torsk sej kolja röding tonfisk makrill strömming abborre gös '
        'hoki sill rödspätta hälleflundra forell',
    descriptive: false,
  ),
  SearchMeaning(
    'skaldjur|skaldjuren|shellfish',
    tags: {'skaldjur', 'räkor', 'fisk-och-skaldjur'},
    foods: 'räk krabb mussl kräft hummer scampi bläckfisk ostron',
    descriptive: false,
  ),
  SearchMeaning(
    'seafood|havets|fruits de mer|från havet|hav|havet|fisk och skaldjur|sjömat',
    tags: {'fisk', 'lax', 'torsk', 'sill', 'skaldjur', 'räkor'},
    foods:
        'lax torsk sej kolja tonfisk strömming sill räk krabb mussl kräft '
        'hummer scampi bläckfisk',
    descriptive: false,
  ),
  SearchMeaning(
    'fågel|fågeln|poultry',
    tags: {'fågel', 'kyckling', 'kalkon', 'anka'},
    foods: 'kyckling kalkon anka',
    descriptive: false,
  ),
  SearchMeaning(
    'kött|köttet|kötträtt|kötträtter|meat|rött kött|köttig|köttigt',
    tags: {'nötkött', 'fläskkött', 'lamm', 'vilt'},
    descriptive: false,
  ),
  SearchMeaning(
    'nötkött|beef|biff|biffar|stek|steak|nötfärs|oxkött',
    tags: {'nötkött'},
    descriptive: false,
  ),
  SearchMeaning(
    'fläsk|grisen|fläskkött|gris|griskött|pork|fläsket',
    tags: {'fläskkött'},
    foods: 'fläsk bacon skinka kassler karré',
    descriptive: false,
  ),
  SearchMeaning('lamm|lammkött|lamb', tags: {'lamm'}, descriptive: false),
  SearchMeaning(
    'vilt|viltkött|älg|ren|rådjur|vildsvin|game',
    tags: {'vilt'},
    descriptive: false,
  ),
  SearchMeaning(
    'färs|färsen|färsrätt|färsrätter|minced|mince|minced meat|ground beef',
    foods:
        'köttfärs nötfärs blandfärs lammfärs fläskfärs kycklingfärs '
        'hushållsfärs viltfärs högrevsfärs älgfärs',
    descriptive: false,
  ),
  SearchMeaning(
    'baljväxter|baljväxt|legumes',
    tags: {'baljväxter'},
    foods: 'lins bönor kikärt edamame',
    descriptive: false,
  ),
  SearchMeaning('bönor|böna|beans', foods: 'bönor kikärt', descriptive: false),
  SearchMeaning(
    'svamp|svampar|svampen|mushroom|mushrooms',
    foods: 'svamp champinjon kantarell karljohan shiitake portabello',
    descriptive: false,
  ),
  SearchMeaning(
    'bär|bären|berries',
    foods: 'blåbär hallon jordgubb lingon björnbär vinbär hjortron',
    descriptive: false,
  ),
  SearchMeaning(
    'frukt|frukter|frukten|fruit',
    foods: 'äpple päron banan mango ananas apelsin melon persik nektarin kiwi',
    descriptive: false,
  ),
  SearchMeaning(
    'rotfrukter|rotsaker|rotfrukt|root vegetables',
    foods: 'morot morötter palsternacka rotselleri rödbet kålrot rotfrukt',
    descriptive: false,
  ),
  SearchMeaning(
    'kål|cabbage',
    foods: 'vitkål blomkål grönkål rödkål brysselkål savojkål spetskål',
    descriptive: false,
  ),
  SearchMeaning(
    'ost|osten|ostar|cheese',
    tags: {'ostig'},
    foods:
        'ost parmesan mozzarella halloumi feta cheddar chèvre ricotta '
        'mascarpone västerbotten',
    descriptive: false,
  ),
  SearchMeaning(
    'korv|korvar|korven|sausage|hot dog|hot dogs|korv med bröd|varmkorv',
    foods: 'korv chorizo salsiccia bratwurst',
    descriptive: false,
  ),
  SearchMeaning(
    'pasta|pastan|pastarätt|pastarätter|spaghetti|spagetti|spagetthi|makaroner|makaron|macaroni|snabbmakaroner',
    tags: {'pasta-dish', 'pastabaserad', 'lasagne'},
    foods:
        'pasta spaghetti penne tagliatelle makaron lasagne fusilli rigatoni '
        'linguine gnocchi tortellini ravioli',
    descriptive: false,
  ),
  SearchMeaning(
    'ris|riset|risrätt|risrätter|rice',
    tags: {'rice-dish', 'risbaserad', 'risotto'},
    foods: 'jasminris basmatiris arborioris',
    descriptive: false,
  ),
  SearchMeaning(
    'potatis|potatisen|potatisar|potatisrätt|potatisrätter|pommes|potäter|'
    'plugg|pärer|potato|potatoes',
    tags: {'potato-dish', 'potatisbaserad'},
    foods: 'potatis pommes',
    descriptive: false,
  ),
  SearchMeaning(
    'nudlar|nudel|nudelrätt|noodles|noodle|ramen',
    tags: {'noodle-dish', 'nudelbaserad'},
    foods: 'nudlar ramen',
    descriptive: false,
  ),
  SearchMeaning(
    'bröd|brödet|limpa|frallor|fralla|matbröd|bullar|bulle|bread|brödbak|'
    'surdeg|surdegsbröd',
    tags: {'bröd', 'bread-dish'},
    foods: 'bröd frall limpa bull',
    descriptive: false,
  ),
  SearchMeaning(
    'macka|mackor|smörgås|smörgåsar|sandwich|sandwiches|toast|mackan|'
    'varma mackor|varm macka|wrap|wraps',
    tags: {'smörgås', 'brödbaserad', 'bread-dish'},
    foods: 'macka smörgås toast sandwich wrap',
    descriptive: false,
  ),
  SearchMeaning(
    'soppa|soppor|soppan|soup|soups|buljong',
    tags: {'soppa'},
    foods: 'soppa',
    descriptive: false,
  ),
  SearchMeaning(
    'gryta|grytor|grytan|stew|stews|gryträtt|gryträtter|chili con carne',
    tags: {'gryta', 'curry'},
    foods: 'gryta',
    descriptive: false,
  ),
  SearchMeaning(
    'curry|curryn|currygryta',
    tags: {'curry'},
    foods: 'curry masala korma',
    descriptive: false,
  ),
  SearchMeaning(
    'sallad|sallader|salladen|salad|salads',
    tags: {'sallad'},
    foods: 'sallad',
    descriptive: false,
  ),
  SearchMeaning(
    'gratäng|gratänger|gratängen|låda|ugnsgratäng|casserole|gratin',
    tags: {'gratäng', 'lasagne'},
    foods: 'gratäng',
    descriptive: false,
  ),
  SearchMeaning(
    'paj|pajer|pajen|quiche|pie|matpaj',
    tags: {'paj'},
    foods: 'paj quiche',
    descriptive: false,
  ),
  SearchMeaning(
    'hamburgare|hamburgaren|burgare|burgaren|burger|burgers|hamburger',
    tags: {'hamburgare'},
    foods: 'burgare burger',
    descriptive: false,
  ),
  SearchMeaning(
    'köttbullar|köttbulle|köttbullarna|meatballs|bullar i sås',
    tags: {'köttbullar'},
    foods: 'köttbull',
    descriptive: false,
  ),
  SearchMeaning(
    'taco|tacos|tacon|tacomys|tex mex|texmex|tex-mex|burrito|burritos|'
    'quesadilla|quesadillas|nachos|fajitas|enchiladas|tortilla|tortillas',
    tags: {'taco', 'mexikansk'},
    foods: 'taco tortilla nacho',
    descriptive: false,
  ),
  SearchMeaning('pizza|pizzor|pizzan', tags: {'pizza'}, descriptive: false),
  SearchMeaning(
    'wok|wokat|wokad|woka|wokrätt|wokrätter|stir fry|stirfry',
    tags: {'wok', 'wokad'},
    foods: 'wok',
    descriptive: false,
  ),
  SearchMeaning(
    'bowl|bowls|poke|pokebowl|poké|skål|buddha bowl',
    tags: {'bowl'},
    foods: 'bowl poke',
    descriptive: false,
  ),
  SearchMeaning(
    'pannkaka|pannkakor|plättar|pancake|pancakes|crepes|crêpes',
    tags: {'pannkaka'},
    foods: 'pannkak plättar crêpe',
    descriptive: false,
  ),
  SearchMeaning(
    'våffla|våfflor|våfflan|waffles|waffle',
    tags: {'våffla'},
    foods: 'våffl',
    descriptive: false,
  ),
  SearchMeaning(
    'omelett|omeletter|frittata|äggröra|omelette|äggrätt|äggrätter|eggs',
    tags: {'omelett', 'ägg'},
    foods: 'omelett frittata äggröra',
    descriptive: false,
  ),
  SearchMeaning(
    'gröt|gröten|porridge|havregrynsgröt|oatmeal',
    foods: 'gröt oats havregryn',
    descriptive: false,
  ),
  SearchMeaning(
    'kaka|kakor|kakan|tårta|tårtor|tårtan|muffins|muffin|cupcakes|sockerkaka|'
    'småkakor|cookies|cookie|cake|mjuk kaka',
    tags: {'kaka'},
    foods: 'kaka kakor tårta muffins cookie brownie',
    descriptive: false,
  ),
  SearchMeaning(
    'sås|såsen|såser|sauce|dressing|röra|röror|pesto|'
    'marinad',
    tags: {'sås', 'dipp'},
    foods: 'sås dipp dressing pesto aioli hummus guacamole',
    descriptive: false,
  ),
  SearchMeaning(
    'dipp|dippsås|dippa|dip|dippor',
    tags: {'dipp'},
    foods: 'dipp hummus guacamole aioli tzatziki',
    descriptive: false,
  ),
  SearchMeaning(
    'smoothie|smoothies|shake|milkshake',
    tags: {'smoothie'},
    foods: 'smoothie',
    descriptive: false,
  ),
  SearchMeaning(
    'glass|glassar|glassen|sorbet|ice cream|parfait',
    foods: 'glass sorbet parfait',
    descriptive: false,
  ),
  SearchMeaning(
    'choklad|chokladen|chocolate|chokladig|chokladigt',
    foods: 'choklad kakao brownie',
    descriptive: false,
  ),
  SearchMeaning(
    'vegokött|köttersättning|sojafärs|vegofärs|quorn|växtbaserat protein',
    tags: {'quorn', 'växtfärs', 'växtprotein', 'oumph', 'seitan', 'tempeh'},
    foods: 'vegofärs sojafärs quorn',
    descriptive: false,
  ),

  // Kitchens by place, beside the adjectives of the menu's lexicon.
  SearchMeaning(
    'asiatisk|asiatiskt|asiatiska|asien|asian|österländsk|österländskt',
    tags: {
      'asiatisk', 'japansk', 'kinesisk', 'thailändsk', 'vietnamesisk', //
      'indisk', 'koreansk',
    },
  ),
  SearchMeaning('thailand|thai|thaimat|thailändskt', tags: {'thailändsk'}),
  SearchMeaning('indien|indian|indiskt', tags: {'indisk'}),
  SearchMeaning(
    'italien|italian|italiano|italienare|italiensk mat',
    tags: {'italiensk'},
  ),
  SearchMeaning('japan|japanese|sushi', tags: {'japansk'}),
  SearchMeaning('kina|kines|kinamat|chinese', tags: {'kinesisk'}),
  SearchMeaning('korea|korean', tags: {'koreansk'}),
  SearchMeaning('vietnam|vietnamese', tags: {'vietnamesisk'}),
  SearchMeaning('mexiko|mexico|mexican|mexikanskt', tags: {'mexikansk'}),
  SearchMeaning('frankrike|french', tags: {'fransk'}),
  SearchMeaning('grekland|greek', tags: {'grekisk'}),
  SearchMeaning('spanien|spanish|tapas', tags: {'spansk'}),
  SearchMeaning('usa|amerika|american', tags: {'amerikansk'}),
  SearchMeaning('sverige|swedish', tags: {'svensk'}),
  SearchMeaning('marocko|moroccan', tags: {'marockansk', 'nordafrikansk'}),
  SearchMeaning(
    'mellanöstern|libanesisk|libanesiskt|libanon|turkisk|turkiskt|turkiet|'
    'persisk|persiskt|iransk|iranskt|arabisk|arabiskt|syrisk|syriskt|'
    'israelisk|middle eastern',
    tags: {'mellanöstern'},
  ),
  SearchMeaning(
    'medelhavet|medelhavsmat|medelhavskost|mediterranean',
    tags: {'medelhavsmat', 'italiensk', 'grekisk', 'spansk'},
  ),
  SearchMeaning(
    'nordisk|nordiskt|nordiska|skandinavisk|skandinaviskt',
    tags: {'nordisk', 'svensk'},
  ),
  SearchMeaning(
    'latinamerikansk|latinamerikanskt|sydamerikansk|sydamerikanskt',
    tags: {'mexikansk', 'brasiliansk', 'peruansk', 'argentinsk'},
  ),

  // Kitchens the tagger has no tag for, by dishes that are theirs.
  SearchMeaning(
    'rysk|ryskt|ryska|ryssland',
    foods: 'borsjtj borscht blini stroganoff',
  ),
  SearchMeaning('polsk|polskt|polska|polen', foods: 'pierogi bigos'),
  SearchMeaning(
    'tysk|tyskt|tyska|tyskland|österrikisk|österrikiskt',
    foods: 'schnitzel bratwurst sauerkraut surkål spätzle brezel strudel',
  ),
  SearchMeaning(
    'engelsk|engelskt|engelska|brittisk|brittiskt|england|british|irländsk|'
    'irländskt|afternoon tea',
    foods: 'scones shepherd yorkshire crumble chips colcannon',
  ),
  SearchMeaning(
    'dansk|danskt|danska|danmark|norsk|norskt|norska|norge|finsk|finskt|'
    'finska|finland|isländsk|isländskt',
    tags: {'nordisk'},
    foods: 'smörrebröd smørrebrød rödgröt lefse karelsk',
  ),
  SearchMeaning('ungersk|ungerskt|ungern', foods: 'gulasch paprikash'),
  SearchMeaning(
    'karibisk|karibiskt|jamaicansk|jamaicanskt|kubansk|kubanskt',
    foods: 'jerk',
  ),
  SearchMeaning(
    'afrikansk|afrikanskt|afrikanska|afrika|african',
    tags: {'marockansk', 'etiopisk', 'nordafrikansk'},
  ),

  // Diets beside the lexicon's.
  SearchMeaning(
    'vego|veggo|veggie|vegetarian|vegetariska|vegetariskt|köttfri måndag|'
    'meatless|lakto-ovo',
    diet: 'vegetarisk',
  ),
  SearchMeaning(
    'växtbaserad|växtbaserat|växtbaserade|vegan|veganer|vegankost|plant based',
    diet: 'vegansk',
  ),
  SearchMeaning(
    'pescetarian|pescetariansk|pesco|fisk men inte kött|fisk men inget kött|'
    'fisk går bra men inget kött|fisk går bra men inte kött|fisk ja kött nej',
    diet: 'pescetarian',
  ),
  // Ways of eating the app cannot judge: only a recipe that says so is found,
  // never one that happens to have "carb" in "carbonara".
  SearchMeaning(
    'lchf|keto|ketogen|ketogent|low carb|lågkolhydrat|kolhydratsnål|'
    'kolhydratsnålt|kolhydratfattigt|paleo',
    foods: 'lchf keto paleo',
    descriptive: false,
  ),
  SearchMeaning(
    'fodmap|low fodmap|viktväktarna|weight watchers',
    foods: 'fodmap viktväktarna',
    descriptive: false,
  ),
  SearchMeaning('halal|halalmat', diet: 'halalanpassad'),
  SearchMeaning('kosher', diet: 'kosheranpassad'),
  SearchMeaning(
    'gravid|gravida|graviditet|gravidvänligt|gravidmat|pregnant',
    diet: 'graviditetssäker',
  ),
];
