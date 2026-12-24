/// The ways a post says that its recipe is on a site, in a bio, in the
/// comments or in the video, in Swedish and English.
abstract final class RecipePlacePhrases {
  static bool isElsewhere(String line) =>
      _isPlaced(line) || _toThePlace.hasMatch(line) || _inVideo.hasMatch(line);

  /// "Full recipe below!" says that the text holds it.
  static final below = RegExp(
    r'(?<![a-zåäö])(?:nedan\w*|här\s+under|below|following)(?![a-zåäö])',
    caseSensitive: false,
  );

  static final _andHere = RegExp(
    r'^[\s,(&]*(?:and|or|och|eller)\s+(?:also\s+|även\s+|också\s+|right\s+)?'
    r'(?:here|below|här|nedan)(?![a-zåäö])',
    caseSensitive: false,
  );

  static bool _isPlaced(String line) => _placed
      .allMatches(line)
      .any(
        (m) =>
            !below.hasMatch(m.group(0)!) &&
            !_andHere.hasMatch(line.substring(m.end)),
      );

  static const _start = r'(?<![a-zåäö])';
  static const _end = r'(?![a-zåäö])';

  // The text under a video is the description, and the one being read.
  static const _place =
      r'(?:bio|bion|profil\w*|blogg?|bloggen|hemsida\w*|webbplats\w*|sajt\w*|'
      r'website|site|homepage|profile|patreon|substack|kokbok\w*|cookbook|book|'
      r'appen|app|nyhetsbrev\w*|newsletter|kommentar\w*|comments?|'
      r'videon|filmen|klippet|video)'
      '$_end'
      r'(?!\s+(?:description|beskrivning|text))';

  static const _whose =
      r'(?:(?:min|mitt|vår|vårt|den|det|första|fästa|nya|egna|the|my|our|this|'
      r'first|pinned|new|own|top)\s+){0,3}';

  static const _wholeSv =
      r'(?:hela|fullständig\w*|komplett\w*|utförlig\w*)\s+(?:\S+\s+)?recept'
      r'(?:et)?';
  static const _wholeEn =
      r'(?:full|complete|whole|entire|printable|written|detailed)\s+'
      r'(?:\S+\s+)?recipe';

  // Where words that say nothing can stand: "finns som vanligt på bloggen".
  static const _fillSv =
      r'(?:(?:här|nu|även|också|alltid|som\s+vanligt|redan|såklart|förstås|'
      r'uppe|ute|att\s+läsa|länkat|länkad|länk(?:en)?|via\s+länken),?\s+){0,3}';
  static const _fillEn =
      r'(?:(?:here|now|also|always|as\s+always|already|up|live|over|linked|'
      r'posted|pinned|waiting|available|found|right|link),?\s+){0,3}';

  static const _isAtSv =
      r'(?:finns|hittar\s+(?:du|ni)|hittas|ligger|får\s+(?:du|ni)|står)\s+';
  static const _isAtEn =
      r'(?:is|can\s+be\s+found|(?:is\s+)?available|will\s+be|linked)\s+';

  // "Full recipe: link in bio", "Want the full recipe? Link in bio".
  static const _linkSv =
      r'[^\p{L}\d.!\n]*(?:direkt)?länk(?:en)?\s+(?:finns\s+)?';
  static const _linkEn = r"[^\p{L}\d.!\n]*link(?:['’]?s|\s+is)?\s+";
  static const _gap = r'[^\p{L}\d.!?\n]*';

  // "Hela receptet med alla mått finns på bloggen".
  static const _withSv =
      r'(?:\s+(?:med|för|till|på)(?:\s+[^\s.!?,]+){1,4}?)?\s+';
  static const _withEn =
      r'(?:\s+(?:with|for|plus|and)(?:\s+[^\s.!?,]+){1,4}?)?\s+';

  static final _placed = RegExp(
    '$_start(?:'
    '(?:$_wholeSv(?:$_gap$_fillSv|$_linkSv|$_withSv$_isAtSv$_fillSv'
    ')'
    '|recept(?:et|skrivningen)\\s+$_isAtSv$_fillSv|recept\\s+$_isAtSv$_fillSv)'
    '(?:på|i|via|under)\\s+$_whose$_place'
    '|(?:$_wholeEn(?:$_gap$_fillEn|$_linkEn|$_withEn$_isAtEn$_fillEn)'
    '|recipe\\s+$_isAtEn$_fillEn)'
    '(?:on|in|at|via)\\s+$_whose$_place'
    // Short, and nothing after it: "Recipe in bio".
    '|(?<![\\p{L}\\d]\\s{0,3})(?:recept|receptet|recipe)$_gap'
    '(?:länk\\s+|link\\s+)?(?:i|på|in|on)\\s+'
    '$_whose'
    '(?:bio|bion|profil|profilen|profile|bloggen|blogg|blog)'
    '$_end(?=\\s*(?:[^\\p{L}\\d\\s]|\$))'
    ')',
    caseSensitive: false,
    unicode: true,
  );

  static const _site =
      r'(?:bio|bion|profil\w*|blogg?|bloggen|hemsida\w*|webbplats\w*|sajt\w*|'
      r'website|site|homepage|profile|patreon|substack|kokbok\w*|cookbook|'
      r'appen|app)'
      '$_end';

  /// The place first: "På bloggen hittar du hela receptet", "Head to my blog
  /// for the full recipe".
  static final _toThePlace = RegExp(
    '$_start(?:'
    '(?:på|i|till|besök|kolla|se|länk(?:en)?\\s+i)\\s+$_whose$_site$_gap'
    '(?:för|hittar\\s+(?:du|ni)|finns|ligger|har\\s+(?:du|ni))\\s+'
    '(?:att\\s+(?:få|se|läsa)\\s+)?$_wholeSv(?!\\w)'
    '|länk(?:en)?\\s+i\\s+$_whose$_site\\s+för\\s+recept(?:et)?$_end'
    '|(?:on|in|to|at|visit|check|see)\\s+(?:out\\s+)?$_whose$_site$_gap'
    "(?:for|to\\s+(?:get|see|find|read)|you(?:['’]ll|\\s+will|\\s+can)\\s+find)"
    '\\s+(?:the\\s+|my\\s+)?$_wholeEn(?!s)$_end'
    '|för\\s+$_wholeSv,?\\s+(?:gå\\s+(?:in\\s+)?(?:till|på)|besök|kolla|se)\\s+'
    '$_whose$_site'
    '|for\\s+(?:the\\s+|my\\s+)?$_wholeEn,?\\s+(?:please\\s+)?'
    '(?:check(?:\\s+out)?|visit|see|go\\s+to|head\\s+(?:over\\s+)?to)\\s+'
    '$_whose$_site'
    ')',
    caseSensitive: false,
    unicode: true,
  );

  // What is pointed to is the recipe or the whole method. "Watch the video
  // for how to fold them" stands beside many a complete recipe.
  static final _inVideo = RegExp(
    '$_start(?:'
    r'(?:se|titta\s+på|kolla\s+(?:på|in)?)\s*(?:videon|filmen|klippet)\s+för\s+'
    r'(?:att\s+(?:se|få)\s+)?(?:hela|resten|(?:alla\s+|exakta\s+)?(?:instruktion|mängd|'
    r'mått|steg)|tillagning|recept(?!tips))|'
    r'(?:watch|see|check)\s+(?:out\s+)?the\s+(?:full\s+)?video\s+'
    r'(?:for|to\s+(?:see|learn|get))\s+(?:the\s+)?(?:all\s+(?:the\s+)?)?'
    r'(?:full|complete|entire|whole|rest\s+of|method|instruction|direction|'
    r'recipe(?!\s+(?:tip|idea))|measurement)'
    ')',
    caseSensitive: false,
  );
}
