/// Words of a step that the food lists read as food and that cannot be one
/// where they stand: "tills köttet är mört" is no roach, and "stora som
/// valnötter" adds no nuts (BUT-2609).
///
/// A missed food would let a recipe read as free from it, so a word that could
/// still be one there ("stock pot" is sold as stock) stays food.
abstract final class WordsAsNoFood {
  /// [text] with a clause break in place of those words.
  static String removedFrom(String text) => text.replaceAll(_any, ' – ');

  static final _any = RegExp(
    [
      for (final pattern in _patterns) '(?<!\\p{L})(?:$pattern)(?!\\p{L})',
    ].join('|'),
    caseSensitive: false,
    unicode: true,
  );

  static const _size =
      r'(?:storlek(?:en)?\s+(?:som|av)\s+en|stor[at]?\s+som(?:\s+en)?)\s+';
  static const _shaped =
      r'(?:rulla|forma)(?:\s+(?:ut|ihop|sedan|sen|den|det|dem|varje|degen|'
      r'degbiten|degbitarna|biten|bitarna|delen|delarna)){0,3}\s+till\s+'
      r'(?:en|små|lång|långa|smal|smala|tunn|tunna|jämn|jämna)'
      r'(?:\s+(?:lång|långa|smal|smala|tunn|tunna|jämn|jämna))?\s+';
  static const _rolled =
      r'roll(?:\s+(?:out|up|it|them|each|the|dough|pieces?|mixture)){0,3}\s+'
      r'into\s+(?:an?|long|thin)(?:\s+(?:long|thin|even))?\s+';
  static const _tools =
      r'(?:och\s+torr\s+|torr\s+)?(?:ugnsplåt|plåt|bunke|kastrull|handduk|'
      r'kökshandduk|trasa|glasburk|flaska|arbetsyta)';
  static const _glassware =
      r'(?:jars?|bowls?|bottles?|containers?|lids?|baking\s+dish(?:es)?)';
  static const _tenderMeat =
      r'(?:köttet|fläsket|tills\s+det)\s+(?:är|blir|blivit|har\s+blivit|'
      r'känns)\s+(?:(?:riktigt|helt|alldeles|väldigt|så|'
      r'(?:mjukt|saftigt|genomkokt)\s+och)\s+){0,2}';
  static const _ground =
      r'(?:(?:ner|ned)\s+)?(?:mandeln|mandlarna|nötterna|kaffet|kryddorna|'
      r'kardemumman|pepparn|köttet|fröna)';

  static String _after(String before, String word) =>
      '(?<=(?<!\\p{L})$before)$word';
  static String _before(String word, String after) =>
      '$word(?=\\s+$after(?!\\p{L}))';

  static final _patterns = [
    // "Grädda" and its forms are about the oven; cream is "grädde".
    r'grädda(?:s|r|t|ts|d|de|des)|gräddningstid(?:en)?',
    // Tools.
    r'brödgall(?:er|ret)',
    _after(r'en\s+', _before('ren', _tools)),
    _before('glass', _glassware),
    _before('dough', 'hooks?'),
    _before('bread', '(?:tins?|machine|maker)'),
    // How big or in what shape.
    _after(_size, '(?:valnöt(?:ter)?|hasselnöt(?:ter)?)'),
    r'(?:val|hassel)nötss?tor[at]?',
    _after(
      r'size\s+of\s+an?\s+(?:(?:large|small)\s+)?',
      '(?:walnut|hazelnut|almond)',
    ),
    r'(?:walnut|hazelnut|almond)(?=[\s-]sized(?!\p{L}))',
    _after(_shaped, 'korv(?:ar)?'),
    _after(_rolled, r'sausages?(?=\s+shapes?(?!\p{L})|\s*(?:[.,;!)]|$))'),
    // Tender, long and grind, which are also three fishes.
    _after(_tenderMeat, 'mört'),
    _before('långa', '(?:strimlor|remsor|trådar|längder)'),
    _before('mal', _ground),
  ];
}
