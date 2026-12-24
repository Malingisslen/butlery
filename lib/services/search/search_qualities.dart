import 'package:butlery/services/search/search_meaning.dart';

/// How a dish is, when it is eaten and how it is made. Data only.
const searchQualities = <SearchMeaning>[
  // How long.
  SearchMeaning(
    'snabb|snabbt|jäkt|jäktigt|ruschigt|tidsbrist|svischigt|på språng|hungrig nu|akut|snabba|snabbmat|snabblagat|kvick|kvickt|rask|raskt|fort|'
    'hinner|stressad|stressigt|stress|bråttom|brådis|blixtsnabb|supersnabb|'
    'jättesnabbt|express|ont om tid|lite tid|kort tid|inte så lång tid|'
    'tar inte lång tid|går fort|går snabbt|på nolltid|i en hast|quick|sista minuten|kommer hem sent|sent hemma|innan träningen',
    tags: {'snabblagat', 'under-15-min', 'under-30-min'},
    maxMinutes: 30,
  ),
  SearchMeaning(
    'långkok|långkokt|långkokta|slowcook|slow cooked|mustig|mörkokt|'
    'puttra|puttrande|puttrat|får ta tid|gott om tid|lång tid|hela dagen',
    tags: {'långkokt', 'slow-cooker'},
    minMinutes: 120,
  ),
  SearchMeaning(
    'göra i förväg|laga i förväg|över natten|overnight|kvällen innan|dagen innan|dagen före|kvällen före|göras dagen före|förberedelse|förberedelser|förbereda|förbered|'
    'förberett|förberedas|i förväg|preppa',
    tags: {'över-natten', 'meal-prep', 'frysbar'},
    foods: 'overnight',
  ),

  // How hard.
  SearchMeaning(
    'latmans|latmansmat|idiotsäker|idiotsäkert|barnsligt enkelt|lättfixat|lättfixad|inte krånglig|inte krångel|'
    'inte avancerat|inte svår|misslyckas inte|går inte att misslyckas|enkel|enkelt|enkla|lättlagad|lättlagat|lättlagade|lätt att laga|lätta|'
    'lätt|busenkelt|superenkelt|jätteenkelt|okomplicerat|simpel|simpelt|'
    'nybörjare|nybörjarrecept|inte så svårt|inte svårt|inte krångligt|'
    'inget krångel|noll krångel|noll pyssel|inget pyssel|utan pyssel|utan krångel|krångelfritt|slippa krångla|orkar inte laga|'
    'orkar inte|orkar knappt|orkar|bakis|bakfull|campingmat|camping|stugan|husvagnen|båten|trött|trötta|lat|latmat|lite jobb|göra sig själv|sköter sig själv|minsta möjliga jobb|lättgjort|lättgjord|'
    'minimalt med jobb|easy|simple|beginner|effortless',
    tags: {'enkel', 'lite-jobb', 'få-ingredienser'},
    not: {'avancerad'},
  ),
  SearchMeaning(
    'stå länge i köket|stå länge vid spisen|länge i köket|tidskrävande|köksprojekt|från grunden|lägga tid|lägga tid på|lägga ner tid|matlagningsprojekt|projekt|pyssel|'
    'pyssligt|pysslig|pyssla|matnörd|avancerad|avancerat|avancerade|svår|svårt|svåra|utmaning|utmanande|'
    'krånglig|krångligt',
    tags: {'avancerad'},
  ),
  SearchMeaning(
    'medelsvår|medelsvårt|medelsvåra|lagom svårt|lagom svår|medium',
    tags: {'medel'},
  ),
  SearchMeaning(
    'nästan inget hemma|inget hemma|ingenting hemma|nästan tomt|tomt i kylen|tom kyl|tomt kylskåp|'
    'kort lista|kort recept|handfull saker|en handfull saker|minsta möjliga att köpa|köpa lite|'
    'få grejer|få varor|minimalistiskt|slippa åka och handla|orkar inte handla|inte åka och handla|få ingredienser|få råvaror|få saker|några få ingredienser|'
    'kort ingredienslista|superkort ingredienslista|kort inköpslista|'
    'lite att handla|inte handla|slippa handla|minimalt med ingredienser|'
    'inte många ingredienser|bara några ingredienser|few ingredients|lite ingredienser|inte så många ingredienser',
    tags: {'få-ingredienser'},
    maxIngredients: 6,
  ),

  // What it costs.
  SearchMeaning(
    'kostar inte skjortan|krisekonomi|krismat|kris|spara|spara in|dra ner på matkostnaden|matkostnad|'
    'januari|fattigmansmat|inte dyr|inte kosta|låg kostnad|lågpris|kostnadseffektivt|snål|snålt|sparsam|sparsamt|billig|billigt|billiga|budget|budgetvänlig|budgetvänligt|budgetmat|'
    'prisvärd|prisvärt|ekonomisk|ekonomiskt|spara pengar|sparmat|studentmat|'
    'student|studenter|slutet av månaden|slutet på månaden|innan lön|slut på pengar|inga pengar|ont om pengar|'
    'före lön|fattig|fattigt|pank|inte så dyrt|inte dyrt|inte för dyrt|'
    'kostar lite|kostar inte mycket|cheap|budget friendly|low budget',
    tags: {'budgetvänlig'},
  ),
  SearchMeaning(
    'klimatsmart|klimatsmarta|klimatvänlig|klimatvänligt|miljövänligt|'
    'miljövänlig|klimat',
    tags: {'klimatsmart'},
  ),

  // For whom and when.
  SearchMeaning(
    'barnvänlig|barnvänligt|barnvänliga|barn|barnen|barnens|barnfamilj|'
    'barnmat|barnkalas|ungarna|ungar|unge|kids|kidsen|barnbarn|barnbarnen|'
    'småbarn|bebis|tonåring|tonåringar|kräsna|kräsen|dotter|dottern|son|'
    'sonen|familjen|familj|familjevänligt|familjevänlig|förskolan|kid friendly|'
    'family friendly|for kids|skolmat|sportlov|påsklov|sommarlov',
    tags: {'barnvänlig'},
  ),
  SearchMeaning(
    'fest|festmat|festlig|festligt|festliga|bjuda|bjudmat|bjudning|'
    'middagsbjudning|gäster|gästerna|gäst|vänner|kompisar|svärmor|'
    'svärföräldrar|svärföräldrarna|dejt|dejtmiddag|date|romantisk|'
    'romantiskt|alla hjärtans dag|alla hjärtans|valentin|valentines|'
    'imponera|kalas|studentfest|studentskiva|dop|bröllop|konfirmation|'
    'skolavslutning|jubileum|party|dinner party|tillställning|födelsedag|födelsedagsmiddag|nyår|'
    'nyårsafton|nyårsmiddag|nyårsmeny|bröllopsdag|trerätters|finmiddag',
    tags: {'helgmat', 'lyxig', 'middagsbjudning'},
  ),
  SearchMeaning(
    'helg|helgen|helgmat|lördag|lördagsmiddag|lördagsmat|'
    'weekend',
    tags: {'helgmat', 'middagsbjudning', 'söndagsmiddag', 'fredagsmys'},
  ),
  SearchMeaning(
    'unna|unna mig|unna oss|unna sig|lyx|lyxig|lyxigt|lyxiga|exklusiv|exklusivt|flott|vräkig|'
    'gourmet|finmat|restaurang|restaurangmat|fancy',
    tags: {'lyxig', 'middagsbjudning'},
  ),
  SearchMeaning(
    'söndag|söndagsmiddag|söndagsmat|söndagsstek',
    tags: {'söndagsmiddag'},
  ),
  SearchMeaning(
    'fredag|fredagsmys|fredagsmat|fredagsmiddag|mys|mysa|filmkväll|'
    'spelkväll|fredagskväll|tacofredag|myskväll|soffan|i soffan|framför tvn|tv kväll|tvmys|serietittande',
    tags: {'fredagsmys'},
  ),
  SearchMeaning(
    'efter jobbet|efter skolan|vardag|vardagar|vardagen|vardagsmat|vardagsmiddag|vardagsmiddagar|'
    'vardagsrätt|vardagskväll|måndag|tisdag|onsdag|torsdag|mitt i veckan|'
    'veckomiddag|weekday|weeknight',
    tags: {'vardagsmiddag'},
  ),
  SearchMeaning(
    'laga en gång|en gång äta|äta flera dagar|flera dagar|många|många personer|stor familj|storfamilj|gäng|hela gänget|stort sällskap|storkok|storkoka|stor sats|'
    'stor gryta|hela släkten|släkten|släktkalas|många gäster|buffé|buffe',
    tags: {'storkok'},
    minPortions: 8,
  ),
  SearchMeaning(
    'bara jag|bara mig|ensam|singel|singelportion|för mig själv|en portion|'
    'till en person|enpersons',
    maxPortions: 2,
  ),
  SearchMeaning(
    'portionera|portionsvis|matlåda|matlåde|matlådor|matlådan|lunchlåda|lunchlådor|mealprep|meal prep|'
    'matlådevänlig|matlådevänligt|jobblunch|ta med till jobbet|jobbet|'
    'picknick|utflykt|ta med|håller sig|räcker flera dagar',
    tags: {'meal-prep', 'storkok'},
  ),
  SearchMeaning(
    'göra i förväg och frysa|frysa|frysa in|frysbar|frysbart|fryser|infrysning|till frysen|'
    'i frysen|frysen|frysvänlig|frysvänligt|går att frysa|freezer',
    tags: {'frysbar'},
  ),

  // Taste, texture and mood.
  SearchMeaning(
    'höstmys|vintermys|mysig|mysigt|mysmat|comfort|comfort food|comfortfood|tröstmat|tröst|'
    'det är kallt|när det är kallt|blir kallt|kall kväll|kyligt|regnig|'
    'regnigt|ruskigt|värmande|värma|värmer|varmande|höstmat|höst|höstig|höstrusk|höstigt|'
    'vinter|vintermat|vintrig|kallt ute|kalla dagar|sjuk|förkyld|förkylning|snö|snöstorm|ruggigt|regn|regnar|soul food|cozy|warming|husmanskost|husman|'
    'rejäl|rejält|mastig|mättande',
    tags: {'comfort-food', 'värmande', 'långkokt'},
  ),
  SearchMeaning(
    'husmanskost|husman|klassiker|klassisk|klassiskt|traditionell|'
    'traditionellt|gammaldags|som mormor|mormors|farmor|farmors|farfar|morfar|riktig mat|hederlig mat|vanlig mat|husmors',
    tags: {'svensk'},
  ),
  SearchMeaning(
    'stark|starkt|starka|het|hett|heta|hetta|spicy|chilistark|kryddstark|'
    'kryddstarkt|bränner|eldig|rivig|sting',
    tags: {'stark'},
  ),
  SearchMeaning(
    'mild|milt|milda|inte stark|inte starkt|inte för stark|'
    'inte för starkt|inte så stark|inte så starkt|inte kryddig|'
    'inte kryddigt',
    tags: {'mild'},
    not: {'stark'},
  ),
  SearchMeaning(
    'kryddig|kryddigt|kryddiga|smakrik|smakrikt|kryddor|mycket smak',
    tags: {'kryddrik', 'stark'},
  ),
  SearchMeaning('örter|örtig|örtigt|färska örter', tags: {'örtig'}),
  SearchMeaning(
    'krämig|krämigt|krämiga|gräddig|gräddigt|gräddiga|creamy',
    tags: {'krämig'},
  ),
  SearchMeaning(
    'krispig|krispigt|krispiga|knaprig|knaprigt|krasig|krasigt|frasig|'
    'frasigt|crispy|crunchy|crunch',
    tags: {'krispig', 'friterad'},
  ),
  SearchMeaning(
    'ostig|ostigt|ostiga|mycket ost|cheesy|gratinerad|gratinerat',
    tags: {'ostig'},
  ),
  SearchMeaning(
    'fräsch|fräscht|fräscha|frisk|friskt|somrig|somrigt|sommar|sommaren|'
    'sommarmat|sommarkväll|sommarlunch|varm dag|varmt ute|vårig|vårigt|vår|'
    'lätt mat|lätt middag|lätt lunch|fresh|summer',
    tags: {'fräsch', 'sallad', 'kall-rätt', 'grillad'},
  ),
  SearchMeaning(
    'nyttig|nyttigt|nyttiga|hälsosam|hälsosamt|hälsosamma|hälsa|'
    'hälsokost|banta|bantar|bantning|diet|viktminskning|healthy|fettsnål|fettsnålt|mager|magert|kalorisnål|kalorisnålt|lågkalori|vitaminer|light',
    tags: {'grönsaksrik', 'fräsch', 'fiberrik', 'fullkorn'},
  ),
  SearchMeaning(
    'proteinrik|proteinrikt|proteinrika|protein|proteiner|mycket protein|'
    'träning|tränar|träningsmat|gym|gymmet|bygga muskler|styrketräning|efter träningen|high protein',
    tags: {'proteinrik'},
  ),
  SearchMeaning(
    'fiberrik|fiberrikt|fiber|fibrer|mycket fiber|fullkorn|fullkorns',
    tags: {'fiberrik', 'fullkorn'},
  ),
  SearchMeaning(
    'grönsaksrik|grönsaksrikt|grönsaker|grönsak|grönsakerna|grönt|gröna|'
    'veggies|mycket grönsaker|mycket grönt|vegetables',
    tags: {'grönsaksrik', 'sallad'},
  ),
  SearchMeaning(
    'kall|kallt|kalla|kallrätt|kallskänk|kall mat|serveras kall|cold|svalka|svalkande',
    tags: {'kall-rätt', 'sallad'},
  ),
  SearchMeaning('varm mat|varmrätt|varmrätter', tags: {'varm-rätt'}),
  SearchMeaning(
    'söt|sött|söta|sötsaker|sötsug|sötsugen|godis|godsaker|nåt sött|sweet',
    tags: {'dessert', 'fika', 'kaka'},
    meals: {'Dessert', 'Fika', 'Bakning'},
  ),

  // Meals.
  SearchMeaning(
    'frukost|frukosten|frukostar|brunch|morgon|morgonmål|morgonen|'
    'breakfast',
    meals: {'Frukost', 'Brunch'},
    tags: {'frukost'},
  ),
  SearchMeaning(
    'lunch|lunchen|luncher|lunchrätt|lunchtips',
    meals: {'Lunch'},
    tags: {'meal-prep'},
  ),
  SearchMeaning(
    'middag|middagen|middagar|middagsmat|middagsrätt|middagstips|kvällsmat|'
    'kvällsmål|kvällsmaten|huvudrätt|huvudrätter|supper|dinner',
    meals: {'Middag', 'Huvudrätt', 'Kvällsmat'},
  ),
  SearchMeaning(
    'dessert|desserter|desserten|efterrätt|efterrätter|efterrätten|'
    'något till kaffet|pudding',
    meals: {'Dessert'},
    tags: {'dessert'},
  ),
  SearchMeaning(
    'fika|fikabröd|fikat|kaffebröd|bakverk|konditori|till kaffet|kafferep|'
    'med kaffe|kaffe till|eftermiddagsfika|kaffekalas|kyrkkaffe|baka|bakar|bakat|bakning|bak|baking|bake|bakelse|bakelser',
    meals: {'Fika', 'Bakning'},
    tags: {'fika', 'kaka', 'bröd'},
  ),
  SearchMeaning(
    'mellanmål|mellis|mellanmålet|snack|snacks|tilltugg|plock|plockmat|'
    'nattamat|småhungrig|smårätter|smårätt',
    meals: {'Mellanmål', 'Förrätt', 'Snacks'},
    tags: {'dipp', 'smoothie'},
  ),
  SearchMeaning(
    'börja med|innan varmrätten|före varmrätten|före maten|innan maten|entré|förrätt|förrätter|förrätten|aptitretare|starter|appetizer',
    meals: {'Förrätt'},
  ),
  SearchMeaning(
    'tillbehör|tillbehöret|sidorätt|sidorätter|sideorder|vid sidan av|'
    'att ha till|side dish',
    meals: {'Tillbehör'},
  ),
  SearchMeaning(
    'dryck|drycker|drink|drinkar|dricka|cocktail|cocktails|mocktail|bål|'
    'saft|juice|läsk|glögg|drinks',
    meals: {'Dryck'},
    tags: {'dryck', 'smoothie'},
  ),

  // Occasions with food of their own.
  SearchMeaning(
    'jul|julen|julmat|julbord|julbordet|julafton|julig|juligt|juldagen|'
    'christmas|advent|lucia',
    foods:
        'jul julskinka jansson prinskorv köttbull pepparkak lussekatt glögg '
        'griljer rödkål brunkål knäck saffran sill revben risgrynsgröt '
        'lutfisk vörtbröd dopp',
  ),
  SearchMeaning(
    'påsk|påsken|påskbuffé|långfredag|påskmat|påskbord|påskmiddag|påskafton|easter',
    foods: 'påsk lamm sill lax ägghalv jansson gravad',
  ),
  SearchMeaning(
    'midsommar|midsommarmat|midsommarbord|midsommarafton|midsommarlunch',
    foods: 'midsommar sill jordgubb matjes färskpotatis gravad gräslök',
  ),
  SearchMeaning(
    'kräftskiva|kräftskivan|augustifest',
    foods: 'kräft västerbottensost',
  ),
  SearchMeaning(
    'halloween|höstlov|alla helgona',
    foods: 'pumpa halloween butternut',
  ),
  SearchMeaning(
    'fettisdag|fettisdagen|fastlagsbulle|fastlagsbullar|semmeldag|semla|semlor|semlan',
    foods: 'seml fastlagsbull hetvägg',
  ),
  SearchMeaning('kanelbullens dag|kanelbullar|kanelbulle', foods: 'kanelbull'),
  SearchMeaning(
    'grill|grilla|grillar|grillen|grillat|grillad|grillade|grillmat|valborg|'
    'grillkväll|grillfest|bbq|barbecue|utegrill|grilled',
    tags: {'grillad'},
    foods: 'grill bbq',
  ),

  // How it is made.
  SearchMeaning(
    'ugn|ugnen|ugnsbakad|ugnsbakat|ugnsrätt|ugnsrätter|ugnsstekt|oven|'
    'i ugnen',
    tags: {'ugnsbakad', 'gratäng', 'plåtmat'},
  ),
  SearchMeaning(
    'airfryer|airfry|varmluftsfritös|air fryer',
    tags: {'airfryer'},
  ),
  SearchMeaning(
    'slow cooker|slowcooker|crockpot|crock pot|slow-cooker|lergryta',
    tags: {'slow-cooker'},
  ),
  SearchMeaning(
    'tryckkokare|instant pot|instantpot|pressure cooker',
    tags: {'tryckkokare'},
  ),
  SearchMeaning('mikro|mikron|microugn|mikrovågsugn', tags: {'microugn'}),
  SearchMeaning(
    'en gryta|one pot|onepot|allt i ett|allt i en gryta|en kastrull|'
    'lite disk|minimal disk|utan disk|slippa diska|minst disk|en panna|'
    'en stekpanna|allt i en',
    tags: {'one-pot', 'plåtmat'},
  ),
  SearchMeaning(
    'plåt|plåtmat|plåten|på plåt|en plåt|sheet pan|långpanna|traybake',
    tags: {'plåtmat'},
  ),
  SearchMeaning(
    'steka|stekt|stekpanna|stekpannan|stekta|fried|stekspade|gjutjärnspanna',
    tags: {'stekt'},
  ),
  SearchMeaning('koka|kokt|kokta|kokas', tags: {'kokt'}),
  SearchMeaning(
    'friterad|friterat|friterade|fritera|friterat|deep fried|frityr|frityren|frityrgryta|fritös',
    tags: {'friterad'},
  ),
  SearchMeaning('rökt|rökta|smoked', tags: {'rökt'}),
  SearchMeaning(
    'mixer|mixern|mixad|mixat|blender|matberedare|stavmixer|blandare',
    tags: {'smoothie', 'dipp'},
    foods: 'smoothie hummus',
  ),
  SearchMeaning(
    'utan spis|utan att sätta på spisen|utan att använda spisen|inte sätta på spisen|'
    'slippa spisen|utan att laga|ingen spis',
    tags: {'no-bake', 'kall-rätt', 'smoothie', 'sallad', 'dipp'},
  ),
  SearchMeaning(
    'utan ugn|no bake|nobake|no-bake|kylskåpskaka|utan att baka',
    tags: {'no-bake'},
  ),
  SearchMeaning('raw|raw food|rawfood|rå', tags: {'rå'}),

  // What the person has said about the recipe.
  SearchMeaning(
    'gillar mest|gillar bäst|tycker bäst om|tycker mest om|favvo|favvisar|favorit|favoriter|favoriterna|favoritrecept|favoriträtt|favoriträtter|'
    'älsklingsrätt|älskar|bästa recepten|mina bästa|hjärtmärkta|favorite|'
    'favorites|favourite|favourites',
    favorite: true,
  ),
  SearchMeaning(
    'bäst betyg|högst betyg|högt betyg|höga betyg|bra betyg|toppbetyg|'
    'högst betygsatt|högst betygsatta|bästa|bäst|bäst rankade|topplista|'
    'fyra stjärnor|4 stjärnor|populära|populärast|best rated|top rated|'
    'poppis|omtyckt|omtyckta',
    minRating: 4,
    favorite: true,
  ),
  SearchMeaning('fem stjärnor|5 stjärnor|femstjärnig', minRating: 5),
  SearchMeaning(
    'aldrig lagat|aldrig lagad|aldrig lagade|aldrig gjort|aldrig testat|'
    'aldrig provat|inte lagat|inte testat|inte provat|inte gjort|'
    'inte lagat än|ej lagat|ej lagad|ej testat|ej testad|ej provat|olagat|'
    'olagade|oprövad|oprövade|otestat|otestade|otestad|testa nytt|'
    'prova nytt|något nytt|nåt nytt|nytt recept|nya recept|ny rätt|'
    'nya rätter|never cooked|never made|not tried',
    uncooked: true,
  ),
  SearchMeaning(
    'beprövade|beprövat|beprövad|säkra kort|säkert kort|gamla vanliga',
    safeCard: true,
  ),
  SearchMeaning(
    'flest gånger|oftast|mest lagade|lagat mest|gjort mest|lagar mest|lagar jämt|gjort flest gånger|lagat förut|lagat innan|lagat ofta|lagar ofta|brukar laga|vi brukar|'
    'lagat många gånger|laga igen',
    minCooked: 5,
    favorite: true,
  ),

  SearchMeaning(
    'restfest|överblivet|överbliven|överblivna|kylskåpsrensning|rensa kylen|rensa kylskåpet|tömma kylen|restmat|'
    'resträtt|använda rester|leftovers|leftover|laga på rester|matsvinn|tömma skafferiet',
    tags: {'pytt', 'omelett'},
    foods: 'pytt',
  ),
];
