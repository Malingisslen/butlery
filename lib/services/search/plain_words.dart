import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/word_forms.dart';

/// The words that may stand beside a food people are allergic to without
/// making the text anything but a wish for it, all folded (`PlainWish`).
///
/// Every list is closed. A rule for how a word looks ("ends in -ade") or where
/// it stands ("after på") lets "hatade räkor" and "räkor på förbudslistan"
/// through, so there is none. Data only.
class PlainWords {
  const PlainWords._();

  /// Whether the search knows [word], a word or a phrase, and it cannot say
  /// anything bad about a food.
  static bool isInVocabulary(String word) =>
      (SearchTerms.isFiller(word) || SearchTerms.knows(word)) &&
      !isBite(word) &&
      !word.startsWith('orkar');

  /// Whether [word] is one of [bite] or, unless a list names it as plain,
  /// another form of one: the search takes "spar" and "sparar" for "spara".
  static bool isBite(String word) =>
      bite.contains(word) ||
      !SearchTerms.isFiller(word) &&
          !other.contains(word) &&
          _biteStems.contains(WordForms.stem(word));

  static final Set<String> _biteStems = {
    for (final word in bite)
      // "Tom" is what is left of "tomt", and of "tomat".
      if (WordForms.stem(word).length > 3) WordForms.stem(word),
  };

  /// "rökt", "ugnsstekt", "handskalade": [isStart] says whether what the
  /// ending is put to is a food.
  static bool isMade(String word, bool Function(String start) isStart) {
    for (final way in made) {
      if (!word.endsWith(way)) continue;
      final start = word.substring(0, word.length - way.length);
      if (start.isEmpty || prefixes.contains(start) || isStart(start)) {
        return true;
      }
    }
    return false;
  }

  /// How a food is made.
  static const made = {
    'stekt', 'stekta', 'kokt', 'kokta', 'grillad', 'grillat', 'grillade', //
    'bakad', 'bakat', 'bakade', 'rokt', 'rokta', 'rimmad', 'rimmat',
    'gravad', 'gravade', 'gravat', 'halstrad', 'halstrade', 'halstrat',
    'panerad', 'panerat', 'panerade', 'friterad', 'friterat', 'friterade',
    'marinerad', 'marinerat', 'marinerade', 'fylld', 'fyllt', 'fyllda',
    'hackad', 'hackat', 'hackade', 'riven', 'rivet', 'rivna', 'smalt',
    'smalta', 'brynt', 'brynta', 'gratinerad', 'gratinerat', 'gratinerade',
    'pocherad', 'pocherat', 'pocherade', 'angad', 'angade', 'angat',
    'rostad', 'rostat', 'rostade', 'glaserad', 'glaserat', 'glaserade',
    'kryddad', 'kryddat', 'kryddade', 'inlagd', 'inlagt', 'inlagda',
    'fryst', 'frysta', 'frusen', 'fruset', 'frusna', 'tinad', 'tinat',
    'tinade', 'skalad', 'skalat', 'skalade', 'oskalad', 'oskalade', 'wokad',
    'wokat', 'wokade', 'sauterad', 'sauterade', 'flamberad', 'flamberade',
    'konfiterad', 'konfiterade', 'braserad', 'braserat', 'braserade',
    'picklad', 'picklat', 'picklade', 'syrad', 'syrade', 'torkad', 'torkat',
    'torkade', 'saltad', 'saltat', 'saltade', 'krossad', 'krossade',
    'strimlad', 'strimlat', 'strimlade', 'skivad', 'skivat', 'skivade',
    'tarnad', 'tarnat', 'tarnade', 'varmd', 'varmda', 'kyld', 'kylda',
  };

  /// How a dish is put together.
  static const served = {
    'toppad', 'toppat', 'toppade', 'serverad', 'serverat', 'serverade', //
    'gjord', 'gjort', 'gjorda', 'garnerad', 'garnerat', 'garnerade',
    'smaksatt', 'smaksatta', 'inlindad', 'inlindade', 'inbakad', 'inbakat',
    'inbakade', 'griljerad', 'griljerade', 'baserad', 'baserat', 'baserade',
  };

  static const adjectives = {
    'farsk', 'farskt', 'farska', 'saftig', 'saftigt', 'saftiga', 'mor', //
    'mort', 'mora', 'syrlig', 'syrligt', 'syrliga', 'smorig', 'smorigt',
    'smoriga', 'vitlokig', 'citronig', 'knaprig', 'fluffig', 'fluffigt',
    'fluffiga', 'tunn', 'tunna', 'tjock', 'tjocka', 'len', 'lent', 'lena',
    'ra', 'raa', 'rakt', 'ljummen', 'ljumna', 'ljummet', 'glutinos',
    'svensk', 'svenska', 'svenskt', 'fransk', 'franska', 'franskt',
    'spansk', 'spanska', 'italiensk', 'italienska', 'italienskt', 'grekisk',
    'grekiska', 'indisk', 'indiska', 'japansk', 'japanska', 'kinesisk',
    'kinesiska', 'koreansk', 'koreanska', 'mexikansk', 'mexikanska',
    'thailandsk', 'thailandska', 'vietnamesisk', 'vietnamesiska',
    'marockansk', 'marockanska', 'turkiska', 'libanesiska', 'amerikansk',
    'amerikanska', 'portugisisk', 'portugisiska', 'skansk', 'skanska',
    'norrlandsk', 'norrlandska', 'vasterlandsk', 'vasterlandska',
    'ostasiatisk', 'hemlagad', 'hemlagat', 'hemlagade', 'hemgjord',
    'hemgjort', 'hemgjorda', 'ekologisk', 'ekologiska', 'msc',
  };

  /// What says that a food is good: "ägg mums", "underbar lax".
  static const praise = {
    'mums', 'mumma', 'namnam', 'nam', 'smaskens', 'najs', 'nice', 'delish', //
    'gottig', 'gottigt', 'gottiga', 'smarrig', 'smarrigt', 'smarriga',
    'underbar', 'underbart', 'underbara', 'fantastisk', 'fantastiskt',
    'fantastiska', 'ljuvlig', 'ljuvligt', 'ljuvliga', 'harlig', 'harligt',
    'harliga', 'utsokt', 'utsokta', 'delikat', 'delikata', 'himmelsk',
    'himmelskt', 'himmelska', 'gudomlig', 'gudomligt', 'gudomliga',
    'aptitlig', 'aptitligt', 'aptitliga', 'smakrik', 'smakrikt', 'smakrika',
    'lacker', 'lackert', 'lackra', 'jattegod', 'jattegott', 'jattegoda',
    'jattebra', 'supergod', 'supergott', 'supergoda', 'superbra', 'utmarkt',
    'utmarkta', 'popular', 'populart', 'populara', 'omtyckt', 'omtyckta',
    'favorit',
    'favoriten',
    'favoriter',
    'favoritratt',
    'gott',
    'god',
    'goda',
    'bra',
    'fint',
    'kul',
    'bast',
    'ok',
    'okej',
  };

  /// Whether the search knows [word] by what it means: "enkla", "gryta".
  static bool isDescribed(String word) =>
      SearchTerms.knows(word) && !isBite(word);

  /// What a dish lies in or has on it: "i folie", "med en klick aioli".
  static const places = {
    'panna', 'pannan', 'stekpanna', 'kastrull', 'form', 'folie', 'lerkarl', //
    'spett', 'badd', 'lag', 'skal', 'skalet', 'spad', 'buljong', 'ugnen',
    'kylen', 'frysen', 'grillen', 'klick', 'skvatt', 'nypa', 'skiva',
    'skivor', 'touch', 'twist', 'smak', 'bit', 'bitar', 'klyfta', 'klyftor',
    'lada', 'sidan', 'toppen', 'ben', 'skinn',
  };

  /// What a food is made into or parted in, written apart from it: "kyckling
  /// lår", "puré av palsternacka".
  static const shapes = {
    'lar', 'vingar', 'klubbor', 'bollar', 'puffar', 'pulver', 'flingor', //
    'munkar', 'pure', 'kram', 'mousse', 'kompott', 'chutney', 'sylt', 'gele',
    'strimlor', 'tarningar', 'stavar', 'hjartan', 'medaljonger', 'saft',
    'juice', 'fyllning', 'topping', 'spad',
  };

  /// What a known food or way of cooking may be put to: "helstekt",
  /// "örtyoghurt".
  static const prefixes = {
    'hel', 'hand', 'ugns', 'ny', 'latt', 'hard', 'los', 'mjuk', 'kall', //
    'varm', 'grill', 'pann', 'ang', 'ra', 'ort', 'appel', 'jatte', 'mini',
    'farsk', 'vit', 'rod', 'gron', 'brun', 'svart', 'sot', 'sur', 'gradd',
    'sma', 'stor', 'jul', 'pask', 'sommar', 'host', 'vinter', 'helg', 'var',
    'fredags', 'lordags', 'sondags', 'husets', 'kyckling', 'hav', 'havs',
    'insjo', 'strand', 'skogs', 'bbq', 'wok', 'pasta', 'ris',
  };

  static const other = {
    'da', 'utav', 'vilja', 'vore', 'fa', 'anvand', 'testa', 'prova', //
    'sugna', 'sug', 'langtar', 'onskar', 'onskas', 'alskar', 'tycker',
    'eventuellt', 'kul', 'toppen', 'perfekt', 'hel', 'ny', 'nya', 'nytt',
    'vit', 'vita', 'rod', 'roda', 'gron', 'grona', 'svart', 'svarta', 'gul',
    'gula', 'sma', 'ihop', 'tillsammans', 'via', 'chips', 'sotsur',
    'sotsura',
    'endast',
    'enbart',
    'racker',
    'doftar',
    'klar',
    'klart',
    'atas',
    'hen',
    'gang',
    'ganger',
    'annars',
    'fira', 'firar', 'bjuda', 'creme', 'brulee', 'thermidor', 'wellington',
    'benedict', 'florentine', 'varrulle', 'varrullar', 'sous', 'vide',
    'tartar', 'carpaccio', 'mamma', 'pappa', 'vitt', 'sista', 'forsta',
    'sen', 'ugnsbakad', 'benlos', 'benlosa', 'benfri', 'benfria',
    'skinnfri', 'skinnfria', 'pinfarsk', 'pinfarska', 'lyxigare', 'storre',
    'remoulad', 'gora', 'ejder', 'flytta', 'dagar', 'varje', 'vuxna',
    'veckomeny', 'ovrigt', 'halsa', 'fundera', 'funderar', 'funderade',
  };

  /// Words the search knows or skips, but that can say something bad about a
  /// food: "räkor får du äta själv", "sesam bränner", "räkor kris".
  static const bite = {
    'far', 'fick', 'gor', 'gjort', 'gjorde', 'ger', 'ge', 'kommer', 'komma', //
    'kanner', 'kanns', 'kanna', 'verkar', 'slut', 'slanga', 'over',
    'innehaller', 'innehalla', 'sjukt', 'skit', 'magen', 'svalter', 'ihjal',
    'dor', 'saknar', 'suck', 'forlat', 'ut', 'ner', 'fram', 'ur', 'nej',
    'inget', 'ingen', 'hjalp', 'hjalpa', 'haller', 'nog', 'fore', 'utover',
    'passa', 'fraga', 'stryk', 'star', 'orkar', 'kris', 'krismat',
    'krisekonomi', 'stress', 'stressad', 'stressigt', 'jakt', 'jaktigt',
    'akut', 'sting', 'branner', 'bakis', 'bakfull', 'pank', 'fattig',
    'fattigt', 'spara', 'sparsam', 'sparsamt', 'snal', 'snalt', 'banta',
    'bantar', 'bantning', 'diet', 'svar', 'svara', 'krangel', 'kranglig',
    'krangligt', 'krasen', 'krasna', 'tomt', 'helvete', 'risk', 'risken',
    'risker', 'slapper', 'slapp', 'slangas', 'trappa', 'tvingar', 'missas',
    'hals', 'halsen', 'halsont', 'tunga', 'tungan', 'tung', 'tungt',
    'andra', 'annan', 'annat', 'katten', 'lakaren', 'dorren', 'kastande',
    'kringga', 'skallad', 'lagg', 'dies', 'fara', 'pest', 'fasa', 'fasar',
    'varna',
    'spar',
    'sjuk',
    'sjuka',
    'forkyld',
    'utmaning',
    'utmanande',
    'varfor',
    'sjalv',
    'oj',
    'hm',
    'hmm',
  };
}
