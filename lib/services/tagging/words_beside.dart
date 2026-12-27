/// Words after "med", "i" and "på" that name no food besides the row's own.
/// Any other word there that the registry does not know leaves the row not
/// fully known, so a missing word costs a question mark and one too many can
/// hide a food. Data for `FoodsBeside`.
abstract final class WordsBeside {
  static bool sayNothing(String word, {required bool afterMed}) =>
      word.length < 2 ||
      _anywhere.contains(word) ||
      _measure.hasMatch(word) ||
      (!afterMed && (_vessels.contains(word) || leavesOpen(word)));

  /// Words that say how a food is cut or packed. After "med" they stand for
  /// something the row does not say what it is: "yoghurt med bitar", "glass med
  /// kulor", "nudlar med påse".
  static bool leavesOpen(String word) =>
      _pieces.contains(word) || _piece.hasMatch(word);

  /// Whether [word] is a shape any food can be cut to, and never one of its
  /// own, as "spray", "mix" and "kulor" are.
  static bool isShape(String word) =>
      _shape.hasMatch(word.trim().toLowerCase());

  static final _shape = RegExp(
    '^(?:små|tunna |grova )?(?:bitar|skivor|tärningar|kuber|klyftor|stavar|'
    r'strimlor|slantar|halvor)$',
  );

  /// Whether all of [part] is the shape a food is cut to: "cut into 4 slices".
  static bool isCutInto(String part) =>
      _cutInto.hasMatch(part.trim().toLowerCase());

  static final _cutInto = RegExp(
    r'^(?:cut|sliced|chopped|torn|broken|diced)\s+(?:in|into)\s+'
    r'(?:(?:\d+|[-–/]|inch|cm|thick|thin|small|large|big|bite|sized?|even|'
    r'equal|long|rough|medium)\s*)*'
    r'(?:slices|pieces|strips|cubes|chunks|wedges|rounds|halves|quarters|half|'
    r'matchsticks|coins|rings|sticks|bits)$',
  );

  /// "Småbitar", "tunna skivor", "kokpåse". Only with these first parts: in
  /// "ostskivor" and "lökringar" the first part is a food.
  static final _piece = RegExp(
    '^(?:små|mun|muns|stor|grov|tunn|halv|centimeter|portions|gryt|kok|frys|plast|'
    'glas|konserv|plåt|mini|ugns|rums)?(?:bit|bitar|skivor|skiva|tärningar|'
    'kuber|klyftor|stavar|strimlor|ringar|slantar|halvor|månar|buketter|'
    r'klickar|flarn|delar|del|burk|burkar|glas|påse|påsar|paket|kartong|pack|'
    r'flaska|flaskor)$',
  );
  static final _measure = RegExp(
    '^(?:[a-zåäö]*(?:temperatur|storlek|form)|centimeterstora|'
    r'(?:fett|salt|kakao|socker|protein|alkohol)halt(?:en)?)$',
  );

  // dart format off
  /// Its state and amount, and tools.
  static const _anywhere = {
    'kvar', 'lag', 'lagen', 'lake', 'saltlake', 'saltlag', 'sockerlag', //
    'cm', 'mm', 'små', 'smala', 'stora', 'lagom', 'lika', 'portioner', //
    'centimetertjocka', 'diagonalen', 'längden', 'mitten', 'hål', 'gröna',
    'folie', 'plast', 'vakuum', 'termos', 'is', 'isbitar', 'kokvatten',
    'kokvattnet', 'pastavattnet', 'vattnet', 'isvatten', 'folien',
    'rumstemperatur', 'rumsvärme', 'skick', 'smält', 'smak', 'smaken', 'doft',
    'konsistens', 'karaktär', 'innehåll', 'mognad', 'tuggmotstånd', 'styck',
    'vardera', 'procent', 'max', 'min', 'minst', 'högst', 'mest', 'ungefär',
    'mild', 'god', 'fyllig', 'kraftig', 'tydlig', 'låg', 'hög', 'bra', 'fin',
    'timme', 'timmar', 'minut', 'minuter', 'dygn', 'dag', 'dagar', 'natten',
    'förväg', 'säsong', 'sin', 'sitt', 'sina', 'egen', 'eget', 'egna', 'den',
    'det', 'de', 'dess', 'detta', 'denna', 'dem', 'själv', 'hand', 'handen',
    'händerna', 'fingrarna', 'gång', 'gången', 'omgångar', 'köpet', 'vikt',
    'kniv', 'kniven', 'gaffel', 'sked', 'visp', 'elvisp', 'mandolin',
    'osthyvel', 'rivjärn', 'rivjärnet', 'potatisskalare', 'stavmixer', 'pensel',
    'press', 'vitlökspress', 'mortel', 'morteln', 'sil', 'durkslag', 'fryst',
    'kyl', 'kylen', 'kylskåp', 'kylskåpet', 'frys', 'frysen', 'ugn', 'ugnen',
    'gård', 'gården', 'bondgård', 'sverige', 'grillen', 'grill', 'mindre',
    'större', 'styckade', 'krispigt', 'krispig', 'knaprigt', 'knaprig', 'en',
    'ett', 'två', 'tre', 'fyra', 'fem', 'sex', 'sju', 'åtta', 'nio', 'tio',
    'tolv', 'flytande', 'blöt', 'blötläggning', 'skinnsida', 'knivsudd',
    'knivspets', 'tungan', 'huden', 'längd', 'bredd', 'tjocklek', 'rå', 'råa',
    'rått', 'mjukt', 'hårt', 'torkat', 'fast', 'råvikt', 'nettovikt',
    'kvalitet', 'mycket', 'lite', 'späda', 'spröda', 'grova', 'fina', 'rad',
    'mitt', 'kylrum', 'skafferi', 'skafferiet', 'luften', 'solen', 'ursprung',
    'märkning',
  };

  static const _pieces = {
    'spån', 'filé', 'filéer', 'remsor', 'rosor', 'trianglar', 'rutor', //
    'fjärdedelar', 'kvartar', 'flagor', 'smulor', 'grytbitar', 'kolv', 'kolven',
    'blommor', 'blomma', 'topp', 'toppar', 'toppen', 'botten', 'ytan', 'kant',
    'kanter', 'tetra', 'tetrapack', 'tub', 'tuber', 'burken', 'ask', 'spray',
    'hink', 'dunk', 'konserv', 'konserver', 'kruka', 'krukan', 'glaset', 'nät',
    'plattor',
    'nystan', 'ark', 'åttondelar', 'sjättedelar', 'tredjedelar', 'batonger',
    'block', 'fyrkanter', 'kulor', 'knippe', 'knippa', 'bunt', 'bunten', 'sida',
    'sidor', 'klase', 'klasen', 'klasar', 'valfri', 'valfritt', 'lösvikt',
    'pulverform', 'stångform', 'snitt', 'kors', 'spad', 'spadet', 'vätska',
    'vätskan', 'juicen', 'stam', 'stammen', 'stjälken', 'rot', 'roten',
    'rötter', 'krona', 'kronor', 'kvist', 'kvisten', 'kvistar', 'kärnhus',
    'kappa', 'fettkappa', 'skalen', 'blasten', 'valfria', 'mix', 'special',
    'extra', 'garnering', 'garnityr', 'dekor', 'dekoration', 'blandat',
    'blandad', 'blandade', 'mer',
  };

  /// What a food lies in, and the parts of the recipe it goes into: "räkor i en
  /// skål", "grädde i såsen". After "med" some are dishes.
  static const _vessels = {
    'panna', 'pannan', 'stekpanna', 'stekpannan', 'kastrull', 'kastrullen', //
    'gryta', 'grytan', 'wok', 'woken', 'skål', 'skålen', 'bunke', 'bunken',
    'formen', 'långpanna', 'långpannan', 'plåt', 'plåten', 'mixer', 'mixern',
    'matberedare', 'matberedaren', 'kanna', 'kopp', 'koppen', 'fat', 'fatet',
    'tallrik', 'tallriken', 'spett', 'pinne', 'pinnar', 'bordet', 'brickan',
    'såsen', 'smeten', 'degen', 'fyllningen', 'soppan', 'salladen', 'röran',
    'gratängen', 'pajen', 'dressingen', 'marinaden', 'glasyren', 'krämen',
    'bakbordet', 'bakplåten', 'bakplåt', 'bakplåtspapper', 'sil', 'skärbräda',
    'skärbrädan', 'serveringsfat', 'mixerskål', 'blender', 'blendern',
    'kaffebryggare',
  };
  // dart format on
}
