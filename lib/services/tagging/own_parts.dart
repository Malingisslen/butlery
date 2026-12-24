/// The parts a food has of its own: "med skinn och ben", "med kärnor". Such a
/// word may only go unread when the food before it has that part, since the
/// same word names something else beside another food: "kärnor" on a crispbread
/// are seeds, "shells" with a taco are shells of dough.
abstract final class OwnParts {
  static const _before = '(?<![a-zåäöéèü])';
  static const _after = '(?![a-zåäöéèü])';

  static const _fish =
      'lax|torsk|sej|kolja|fisk|makrill|strömming|sill|abborre|gös|gädda|spätta|'
      'röding|öring|sik|flundra|sardin|ansjovis|böckling|piggvar|sjötunga|'
      'havskatt|marulk|karp|braxen|dorado?|tilapia|salmon|trout|cod|fish|'
      'haddock|mackerel|herring';
  static const _bird =
      'kyckling|höna|höns|kalkon|anka|ank|(?<!smör)gås|fågel|vaktel|tupp|duva|fasan|'
      'chicken|turkey|duck|goose|hen';
  static const _meat =
      'fläsk|gris|griskött|kotlett|karré|revben|revbensspjäll|kött|lamm|kalv|'
      'högrev|entrec[oô]te|skinka|bog|lägg|oxsvans|rådjur|älg|hjort|vildsvin|'
      'hare|kanin|kassler|bacon|biff|pork|lamb|beef|veal|ham|ribs?|'
      'steak|chop';
  static const _shellfish =
      'räk|räka|kräft|kräfta|hummer|humr|krabb|krabba|mussl|mussla|languster|'
      'ostron|snigel|snigl|scampi|shrimp|prawn|lobster|crab|mussel|clam|oyster|'
      'scallop';
  static const _egg = 'ägg|egg';
  static const _nut =
      'nöt|nött|mandel|mandl|kastanj|kastanje|pistage|almond|nut|chestnut';
  static const _fruit =
      'oliv|aprikos|persik|persika|plommon|nektarin|körsbär|druv|druva|avokado|'
      'dad(?:el|l)|mango|melon|citron|lime|apelsin|clementin|mandarin|grapefrukt|'
      'äpple|päron|paprik|paprika|chili|chilifrukt|peppar|tomat|gurk|gurka|pump|'
      'pumpa|squash|zucchini|aubergin|aubergine|papaya|kiwi|fikon|russin|'
      'korint|jalapeño|olive|apricot|peach|plum|cherr(?:y|i)|grape|avocado|'
      'date|prune|lemon|orange|apple|pear|pepper|chil[ei]|tomato|cucumber|'
      'raisin|vaniljstång|vaniljstäng|kardemummakaps(?:el|l)';
  static const _vegetable =
      'potatis|morot|moröt|rot|röt|bet|beta|rödbet|rödbeta|rädis|rädisa|rov|rova|'
      'kålrabbi|selleri|palsternack|palsternacka|fänkål|lök|vitlök|ingefära|'
      'dill|persilj|persilja|koriander|basilika|mynta|timjan|rosmarin|salvia|'
      'oregano|gräslök|spenat|mangold|kål|broccoli|sparris|champinjon|svamp|'
      'kronärtskock|kronärtskocka|jordgubb|rabarber|citrongräs|majskolv|banan|'
      'ananas|ärt|ärta|bön|böna|kikärt|kikärta|potato|carrot|beet|radish|onion|'
      'garlic|ginger|parsley|cilantro|coriander|basil|mint|thyme|rosemary|'
      'spinach|celery|cauliflower|asparagus|mushroom|pea|bean|banana|chickpea';
  static const _canned =
      'tonfisk|kapris|majs|lins|fruktcocktail|tuna|capers?|lentil|corn|'
      'pineapple';

  /// "Laxfilé" and "kycklinglår" are still salmon and chicken.
  static const _cut =
      '(?:s?(?:filé|file|fillet|bit|skiv|skiva|sid|sida|lår|bröst|klubb|klubba|'
      'ving|vinge|ben|rygg|stek|kött|portionsbit|kotlett|karré|halv|halva|rack|'
      'mitt|stjärt|thigh|breast|leg|wing|drumstick|loin|chop))*';
  static const _ending =
      '(?:t?er|r|or|ar|a?rna|orna|erna|e?n|e?t|na|s|es|a|n)?';

  static RegExp _named(List<String> foods, {bool cut = false}) =>
      RegExp('(?:${foods.join('|')})${cut ? _cut : ''}$_ending\$');

  static const _flesh = [_fish, _bird, _meat];
  static const _plant = [_fruit, _vegetable];

  /// Each part with the foods that have it.
  static final _has = <(String, RegExp)>[
    for (final (part, foods, cut) in [
      ('skinn(?:et)?|skin|ben(?:en|et)?|bones?', _flesh, true),
      ('svål(?:en)?', const [_meat], true),
      ('fjäll', const [_fish], true),
      ('huvud(?:et|en)?', const [_fish, _shellfish], false),
      ('stjärt(?:en|ar)?', const [_fish, _shellfish], false),
      ('fett(?:et)?|(?:fett)?kappan?', const [_bird, _meat], true),
      (
        'skal(?:et|en)?|peel',
        const [_shellfish, _egg, _nut, _fruit, _vegetable],
        false,
      ),
      ('shells?', const [_shellfish, _egg, _nut], false),
      ('kärnor(?:na)?|kärna|kärnhus|pits?', const [_fruit], false),
      (
        'blast(?:en)?|blad(?:en)?|stjälk(?:ar|en)?|rot|rötter|kvist(?:ar)?|blommor|blomma|'
            'kron(?:a|or)|stems?|leaves',
        _plant,
        false,
      ),
      (
        'spad(?:et)?|juices?|juicen|liquid|vätskan?',
        const [_fish, _shellfish, _fruit, _vegetable, _canned],
        false,
      ),
    ])
      (part, _named(foods, cut: cut)),
  ];

  /// Every word that can be such a part, as one alternation.
  static final words =
      '$_before(?:${[for (final (part, _) in _has) part].join('|')})$_after';

  /// Whether [food], the last word that names one, has [part].
  static bool has(String food, String part) => _has.any(
    (h) => RegExp('^(?:${h.$1})\$').hasMatch(part) && h.$2.hasMatch(food),
  );
}
