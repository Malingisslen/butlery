import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';

/// How a typed text about recipes is cut into words.
class WishText {
  const WishText._();

  static const _l = '(?<![a-zåäö0-9])';
  static const _r = '(?![a-zåäö0-9])';

  static final _splitEnding = RegExp(
    '-(?=(?:fri|fritt|frit|fria|allerg[a-z]*|intoleran[a-z]*)$_r)',
  );
  static final _looseEnding = RegExp(
    '(?:-|(?<=[a-zåäö])[-–] ?)'
    '(?=(?:fri|fritt|frit|fria|free|allerg[a-z]*|intoleran[a-z]*)$_r)',
  );

  /// [text], a week's wish, with "ägg-fritt" and "nut- free" as one word. Cut
  /// at the hyphen the ending says nothing and the food reads as a wish.
  static String joinEndings(String text) => text.replaceAll(_looseEnding, '');
  static final _cutShort = RegExp('$_l([a-zåäö]+)-(?=[\\s,]|\$)');

  /// The folded words of [text] that end in a hyphen: "ägg- och nötallergi".
  static Set<String> hyphened(String text) => {
    for (final m in _cutShort.allMatches(plain(text))) fold(m.group(1)!),
  };

  // "alergisk", "allegisk", "nötalergi".
  static final _allergySlip = RegExp(r'al+(?:rer|er|re|e)g(?=i)');
  static final _intoleranceSlip = RegExp('int+ol+er+(?=an)');
  static final _freeSlip = RegExp('(?:firtt|frtit|friitt)$_r');
  static final _valfri = RegExp('${_l}valfri(?:tt|a)?$_r');
  static final _oneWord = RegExp(
    '${_l}utan(?!för|på|till|om)(?=[a-zåäö]{3,})',
  );
  static final _shortUtan = RegExp('$_l(?:utn|uta)$_r');
  // Only before another word, since "ing" may be the start of "ingefära".
  static final _cutNo = RegExp('$_l(?:tan|ing|ite)(?= +[a-zåäö])');

  /// [prepare] for a text whose no is read here: "tan mandel" is a no. The
  /// week's wish is read by the menu's own parser, which does not take it for
  /// one, so there "tan" has to stay an unknown word that is asked about.
  static String prepareNo(String text) =>
      prepare(text).replaceAll(_cutNo, 'utan');

  /// [text] in lower case, with the usual slips in a no written as meant and
  /// every sign but the comma gone.
  static String prepare(String text) => _mendNo(plain(readSigns(text)))
      .replaceAll(_allergySlip, 'allerg')
      .replaceAll(_intoleranceSlip, 'intoler')
      .replaceAll(_freeSlip, 'fritt')
      .replaceAll(_valfri, '')
      .replaceAll(_oneWord, 'utan ')
      .replaceAll(_shortUtan, 'utan')
      .replaceAll(RegExp(r'\b(?:annat|annan)\s+än(?![a-zåäö])'), 'utom')
      .replaceAll(_splitEnding, '')
      .replaceAll(RegExp('[/&+]'), ' och ')
      .replaceAll(RegExp('[.;!?\n]'), ', ')
      .replaceAll(RegExp('[-–—"”“\'’:()]'), ' ');

  /// [text] with a sign that turns a food down ("räkor 👎", "🚫 räkor") as the
  /// word it stands for.
  static String readSigns(String text) => text.replaceAll(_noSign, ' nej ');

  static final _noSign = RegExp(
    '👎|🚫|⛔|❌|❎|✖|✗|✘|🤢|🤮|🤧|💀|☠|🙅|😡|🤬|😖|🥴|:-?\\(',
    unicode: true,
  );

  /// A no written with a slip ("utam", "allergsik") as it was meant.
  static String _mendNo(String text) => text.replaceAllMapped(_word, (m) {
    final word = m.group(0)!;
    if (!_notNo.contains(word) && DeniedFood.isSlipOf(word, 'utan')) {
      return 'utan';
    }
    if (word.length > 7 &&
        !word.startsWith('allergi') &&
        DeniedFood.isSlipOf(word, 'allergisk')) {
      return 'allergisk';
    }
    return _glued[word] ?? _meantNo(word) ?? word;
  });

  static const _glued = {
    'nejtack': 'nej tack',
    'nejtak': 'nej tack',
    'nejtackk': 'nej tack',
    'nejnej': 'nej',
  };

  /// "nejj" and "inteee", and one slip in a longer no: "aldri", "inkte".
  static String? _meantNo(String word) {
    if (_plainNo.contains(word) || word.length < 3) return null;
    final single = word.replaceAllMapped(
      RegExp(r'(.)\1+'),
      (m) => m.group(1)!,
    );
    if (_plainNo.contains(single)) return single;
    if (word.length < 4 || _realWords.contains(word)) return null;
    return _plainNo
        .where((no) => no.length > 3 && DeniedFood.distance(word, no) == 1)
        .firstOrNull;
  }

  static const _plainNo = {
    'nej',
    'inte',
    'inga',
    'inget',
    'ingen',
    'aldrig',
    'undvik',
  };

  /// Words of their own one letter away from a no.
  static const _realWords = {
    'inta', 'inre', 'inne', 'inse', 'inter', 'inten', 'ante', 'unga', //
    'ånga', 'änga', 'ringa', 'tinga', 'vinga', 'inka', 'inna', 'ingå', 'ingår',
    'igen', 'ringen', 'tingen', 'inge', 'itne', 'igna',
    'undvika', 'undviks', 'undviker',
  };

  /// Words close to "utan" that are words of their own.
  static const _notNo = {'utan', 'utav', 'utah'};

  static bool isTimeWord(String word) =>
      int.tryParse(word) != null || _timeWords.contains(word);

  static const _timeWords = {
    'min',
    'minut',
    'minuter',
    'max',
    'hogst',
    'under',
    'inom',
    'over',
    'tar',
    'langre',
    'mer',
    'an',
    'halv',
    'timme',
    'timmar',
    'halvtimme',
    'kvart',
    'snabb',
    'snabbt',
    'snabba',
  };

  /// Lower case with å, ä and ö in one piece (a paste from a Mac splits them)
  /// and every other accent gone, since the parser cuts a word at "è".
  static String plain(String text) {
    var plain = text.toLowerCase();
    for (final MapEntry(:key, :value) in _accents.entries) {
      plain = plain.replaceAll(key, value);
    }
    return plain;
  }

  static const _accents = {
    'a\u030a': 'å',
    'a\u0308': 'ä',
    'o\u0308': 'ö',
    '\u0300': '',
    '\u0301': '',
    '\u0302': '',
    '\u0303': '',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'í': 'i',
    'î': 'i',
    'ó': 'o',
    'ô': 'o',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };

  static final _word = RegExp('[a-zåäö0-9]+');
  static final wordOrComma = RegExp('[a-zåäö0-9]+|,');

  static List<String> tokens(String text) => [
    for (final m in _word.allMatches(plain(text))) m.group(0)!,
  ];

  static String fold(String word) => SwedishCharacterNormalizer.normalize(word);
}
