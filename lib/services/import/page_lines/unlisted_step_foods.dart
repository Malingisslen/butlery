/// Foods with an allergen that the lists the steps are read with lack, though
/// the tagger doubts or knows them as a row: "stir in the kippers"
/// (BUT-2849). Each is read as a food of its group that the tagger knows.
///
/// Left out as words that are more often something else in a step: "char",
/// "pizzadeg" (made of the listed flour, gluten-free or not) and "chestnuts"
/// ("water chestnuts", "chestnut mushrooms").
abstract final class UnlistedStepFoods {
  /// Such foods of [text], each with the food it is read as. Ice cream is no
  /// other food than the rows make where the [dish] is one.
  static Iterable<({String word, String food})> namedIn(
    String text, {
    String dish = '',
  }) sync* {
    final said = text.toLowerCase();
    final isIceCream = dish.toLowerCase().contains('glass');
    for (final (:food, :names) in _groups) {
      for (final word in {for (final m in names.allMatches(said)) m[0]!}) {
        if (isIceCream && word.startsWith('glass')) continue;
        yield (word: word, food: food);
      }
    }
  }

  static final _groups = [
    for (final MapEntry(key: food, value: names) in _names.entries.followedBy([
      for (final (names, foods) in _mixed)
        for (final food in foods) MapEntry(food, names),
    ]))
      (
        food: food,
        names: RegExp(
          // "Solen" and "haken" are no sole and no hake.
          '(?<![\\p{L}-])(?!(?:solen|haken|piken|carpet)(?!\\p{L}))'
          '(?:$names)(?:s|es|n|en|et|na|arna|orna)?(?![\\p{L}-])',
          unicode: true,
        ),
      ),
  ];

  static const _driedFruit =
      'aprikoser|fikon|tranbär|plommon|äpplen|päron|persikor|mango|frukter|'
      'frukt|bär|körsbär|blåbär|apricot|fig|cranberr(?:y|ies)|plum|apple|pear|'
      'peach|mango|fruit|cherr(?:y|ies)|blueberr(?:y|ies)|currant';

  static const _names = {
    'torsk':
        'spätta|spättor|regnbåge|bonitoflak(?:es|or)|bonito flake|kipper|'
        'sea bass|sea bream|sole|plaice|flounder|hake|mahi[ -]mahi|turbot|eel|'
        'pike|perch|arctic char|carp|whitebait|john dory|branzino',
    'räkor': 'räksallad|räkchips|krill|prawn cracker',
    'blåmusslor':
        'sniglar|snail|escargot|cockle|abalone|whelk|periwinkle|calamares',
    'vetemjöl':
        'kruskakli|udonnudlar|wontonplattor|wontonark|lasagna sheet|'
        'lasagne sheet|wonton wrapper|gyoza wrapper|dumpling wrapper|'
        'b[eé]chamel(?:sås)?',
    'mjölk':
        'glassen|glassar|glassarna|philadelphiaost|half-and-half|quark|'
        'monterey jack|custard|'
        'b[eé]chamel(?:sås)?',
    'ägg': 'lemon curd|äggstanning|meringue nest|tartare? sauce|eggnog|custard',
    'mandel':
        'krokant|croquant|nut brittle|frangipane?|nötströssel|nötflingor|nötsmulor',
    'jordnötter': 'satésås|sataysås|groundnut oil|groundnut|monkey nut',
    'tofu':
        'natt[oō]|inari|[kc]ecap manis|ketjap manis|textured vegetable protein|'
        'bean curd|tvp',
    'sesamfrön': "za['’]?atar|gomasio|gomashio",
    'russin':
        'raisin|sultana|prune|(?:soft )?dried (?:$_driedFruit)|'
        'torka(?:d|de) (?:$_driedFruit)',
    'vitvin': r'(?<!\d )port',
    'balsamvinäger': 'balsamic|balsamico ?glaze',
  };

  /// Mixed foods that are bought ready-made, each with a food for every
  /// allergen it usually has (BUT-2839).
  ///
  /// Left out is what cooks often make of the rows and that need not have an
  /// allergen ("chermoula", "toum", "mole", "chimichurri"): a step names it as
  /// what they become.
  static const _mixed = <(String, List<String>)>[
    (
      'doubanjiang|toban djan|douban|chil+i bean paste|broad bean paste',
      ['vetemjöl', 'tofu', 'sesamfrön'],
    ),
    (
      'söt bönsås|gul bönsås|svart bönsås|sweet bean sauce|yellow bean sauce|'
          'tianmianjiang|chunjang|douchi',
      ['vetemjöl', 'tofu', 'sesamfrön'],
    ),
    (
      'xo[ -]sås|xo[ -]sauce',
      ['räkor', 'blåmusslor', 'tofu', 'torsk', 'vetemjöl'],
    ),
    ('mentsuyu|tsuyu', ['vetemjöl', 'tofu', 'torsk']),
    (
      'tonkatsu ?sås|tonkatsu sauce|okonomiyaki ?sås|okonomiyaki sauce|'
          'yakisoba ?sås|yakisoba sauce|unagi ?sås|unagi sauce|eel sauce|kabayaki sauce|katsu sauce',
      ['vetemjöl', 'tofu', 'torsk', 'blåmusslor', 'sesamfrön'],
    ),
    (
      'bulgogi ?sås|bulgogi sauce|bulgogi ?marinade?|yakiniku ?sås|'
          'yakiniku sauce',
      ['vetemjöl', 'tofu', 'sesamfrön', 'torsk'],
    ),
    (
      'soya|kecap asin|char siu(?: ?sås| sauce)?|black bean sauce|'
          'ferment(?:ed|erade) (?:black beans?|svarta bönor)|'
          'svarta bönor fermenterade',
      ['vetemjöl', 'tofu'],
    ),
    ('bagoong|terasi|trassi|belacan', ['räkor', 'torsk']),
    ('muhammara', ['valnötter', 'vetemjöl']),
    (
      'amba|ambasås|amba sauce|panch ph?or[ao]n|pickled mango sauce|panch puran',
      ['senap'],
    ),
    (
      'sambar ?pulver|sambar ?krydda|sambar powder|sambhar masala|sambar masala',
      ['senap', 'selleri'],
    ),
    ('asafo?etida|hing', ['vetemjöl']),
    (
      'tikka masala[ -]?paste?a?|tandoori[ -]?paste?a?|korma[ -]?paste?a?|'
          'vindaloo[ -]?paste?a?|madras[ -]?paste?a?|indisk kryddpasta|indian spice paste',
      ['senap', 'mjölk', 'selleri', 'vetemjöl', 'mandel'],
    ),
    (
      'tom ?yum[ -]?paste?a?|laksa[ -]?paste?a?|nam prik pao|'
          'thai chili paste|roasted chili paste|thailändsk chilipasta|rendang[ -]?paste?a?|'
          'pana?eng curry ?paste?a?|panang curry ?paste?a?',
      ['räkor', 'torsk', 'tofu', 'vetemjöl', 'jordnötter'],
    ),
    (
      '(?:green|red|yellow|massaman|thai) curry paste',
      ['räkor'],
    ),
    ('nam jim(?: jaew)?', ['torsk', 'tofu']),
    (
      'satay sauce|sate sauce|peanut sauce|jordnötssås|satésås|sataysås',
      ['jordnötter', 'tofu', 'vetemjöl'],
    ),
    (
      'chil+i crisp|crispy chil+i oil|krispig chiliolja|lao gan ma',
      ['tofu', 'jordnötter', 'sesamfrön', 'vetemjöl'],
    ),
    ('salsa macha', ['jordnötter', 'sesamfrön', 'mandel']),
    ('branston pickle|ploughman[’\']?s pickle', ['vetemjöl', 'senap']),
    ('marmite|vegemite|bovril', ['vetemjöl', 'selleri']),
    ('vegeta(?: ?krydda)?|aromat|sellerisalt|celery salt', ['selleri']),
    ('old bay(?:-krydda| seasoning)?|creole seasoning', ['selleri', 'senap']),
    (
      'shichimi(?: togarashi)?|togarashi|tarator|baba ganoush|'
          'bagelkrydda|everything bagel seasoning|everything seasoning|sesamsalt|'
          'sesame salt',
      ['sesamfrön'],
    ),
    (
      'ranch|ranch ?dressing(?:en)?|ranch ?krydda|ranch seasoning|ranchsås',
      ['mjölk', 'ägg'],
    ),
    ('blue cheese dressing|ädelostdressing', ['mjölk', 'ägg']),
    (
      'thousand island(?:[ -]dressing)?|rhode island(?:[ -]?(?:dressing|sås))?',
      ['ägg', 'senap'],
    ),
    (
      'comeback sauce|gribiche(?:sås)?|dijonnaise|dijonmajonn?äs',
      ['ägg', 'senap'],
    ),
    ('ravigote(?:sås)?|honungssenap|honey mustard|mostarda', ['senap']),
    ('mornay(?:sås)?|velout[eé](?:sås| sauce)?', ['mjölk', 'vetemjöl']),
    ('espagnole', ['vetemjöl']),
    (
      'beurre blanc|kajmak|kaymak|kefalotyri|kefalograviera|graviera|manouri',
      ['mjölk'],
    ),
    ('bagna c[aà][uo]da', ['torsk', 'mjölk']),
    (
      'romesco(?:sås)?|nocino|orgeat(?:sirap)?|mandelsirap|falernum|nougat',
      ['mandel'],
    ),
    (
      'soba|matz[ao]h?|speculoos|surdegsgrund|tteokbokki|salmorejo|piadina|khobz|khubz|kata[iy]?fi|kadayif|brick pastry|'
          'feuille de brick|brickdeg|phyllo|matzo meal|matzomjöl|tangzhong|fregola|'
          'somen(?:nudlar)?|saltine|oyster cracker|ritz ?kex|ritz cracker|'
          'malt ?vinäger|malt vinegar|ch?ing?kiang ?vin[aä]ger|'
          'chinkiang vinegar|zhenjiang vinegar|chinese black vinegar',
      ['vetemjöl'],
    ),
    (
      'hondashi|ansjovispasta|sardellpasta|colatura|garum|kamaboko|narutomaki',
      ['torsk'],
    ),
    ('taram[ao](?:salata)?', ['torsk', 'vetemjöl']),
    (
      'malted milk(?: powder)?|maltmjölkspulver|ovaltine|ovomaltine|'
          'vol[ -]au[ -]vents?|tarhana|feuilletine|royaltine',
      ['vetemjöl', 'mjölk'],
    ),
    ('amaretti(?:kex|kakor)?', ['mandel', 'ägg']),
    ('sp[aä]tzle|spaetzle|knöpfle|knoepfle', ['vetemjöl', 'ägg']),
    ('okara|yuba|tofu skin|aburaage|kinako|soy pulp', ['tofu']),
    ('lupini?(?: beans?|bönor)?', ['lupin']),
    ('daim(?:kross)?|dubbeldaim|gianduja', ['mjölk', 'mandel', 'tofu']),
    ('(?:nougat|krokant|daim|dumle)glass', ['mjölk', 'mandel']),
    ('dumle(?:kol(?:a|or))?', ['mjölk', 'tofu', 'vetemjöl']),
    ('skagenröra', ['räkor', 'ägg']),
  ];
}
