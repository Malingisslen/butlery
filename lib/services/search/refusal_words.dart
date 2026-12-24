import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/wish_text.dart';

/// The words and the fixed forms `RefusalReader` reads a no by, all folded.
class RefusalWords {
  const RefusalWords._();

  static final Set<String> known = {
    for (final group in const [
      KnownIngredients.dairy,
      KnownIngredients.meat,
      KnownIngredients.seafood,
      KnownIngredients.vegetables,
      KnownIngredients.fruits,
      KnownIngredients.grains,
      KnownIngredients.bread,
      KnownIngredients.condiments,
      KnownIngredients.spices,
      KnownIngredients.oils,
    ])
      for (final name in group) WishText.fold(WishText.plain(name)),
    'korv',
    'jast',
    'svamp',
    'kryddor',
    'glass',
  };

  static final Set<String> stems = {
    for (final name in known)
      if (!name.contains(' ') && name.length > 3) DeniedFood.stem(name),
  };

  /// Every food and dish the app has a name for, without its ending: "riset"
  /// is "ris".
  static final Set<String> _names = {
    for (final name in KnownIngredients.all.followedBy(known))
      if (!name.contains(' ')) DeniedFood.stem(WishText.fold(name)),
    for (final dish in dishes)
      if (!const {'middag', 'lunch', 'frukost'}.contains(dish))
        DeniedFood.stem(dish),
  };

  /// Whether the folded [word] names a food or a dish, in any form. Wider than
  /// [isFood], so it is for a word that already stands after a no.
  static bool isNamed(String word) {
    final stem = DeniedFood.stem(word);
    return !fillers.contains(stem) &&
        (_names.contains(stem) || nameBehind(word) != null);
  }

  /// The food or dish the folded [word] is a definite form of when its name
  /// ends in a vowel: "peston" is "pesto", "gradden" is "gradde". Null when it
  /// is no such form, so "hallon" is not "hallo".
  static String? nameBehind(String word) {
    if (!_definite.hasMatch(word)) return null;
    final name = word.substring(0, word.length - 1);
    // "Magen" is no food, "sake" is.
    if (name.length < (name.endsWith('e') ? 5 : 4)) return null;
    return _names.contains(DeniedFood.stem(name)) ? name : null;
  }

  static final _definite = RegExp(r'[aeiouy][nt]$');

  /// Whether the folded [word] is a food, however it is known.
  static bool isFood(String word, Map<String, String> nouns) =>
      known.contains(word) ||
      DeniedFood.allergenOf(word, nouns) != null ||
      DeniedFood.knownDislike(word) != null ||
      stems.contains(DeniedFood.stem(word));

  static final List<RefusalForm> forms = [
    for (final no in const [
      'utan',
      'inga',
      'inget',
      'ingen',
      'ingenting',
      'inte',
      'ej',
      'slipp',
      'skippa',
      'undvik',
      'minus',
      'exkl',
      'exklusive',
      'without',
      'no',
      'utom',
      'forutom',
      'hoppa over',
      'ta bort',
      'fri fran',
      'fritt fran',
      'fria fran',
      'nej till',
      'nej tack till',
      'nej',
    ])
      RefusalForm(no.split(' '), plain: true),
    for (final no in const [
      'allergisk mot',
      'allergiska mot',
      'allergi mot',
      'intolerant mot',
      'overkanslig mot',
      'overkansliga mot',
      'kanslig mot',
      'kansliga mot',
      'overkanslig for',
      'overkansliga for',
      'kanslig for',
      'kansliga for',
      'tal inte',
      'tal ej',
      'ater inte',
      'ater ej',
      'ater aldrig',
      'gillar inte',
      'vill inte ha',
      'kan inte ata',
      'far inte ata',
      'hatar',
      'ogillar',
      'undviker',
      'slipper',
      'skippar',
      'som saknar',
    ])
      RefusalForm(no.split(' '), isAboutSomeone: true),
  ];

  static final List<List<String>> afterForms = [
    for (final no in const [
      'nej tack',
      'nej',
      'ska inte vara med',
      'ska inte vara i',
      'ska inte inga',
      'far inte vara med',
      'far inte vara i',
      'far inte inga',
      'ar inte ok',
      'gar bort',
      'utgar',
      'ska utga',
      'ska bort',
      'maste bort',
      'gar inte',
      'funkar inte',
      'fungerar inte',
      'ar uteslutet',
      'ger utslag',
      'ger magont',
      'ger ont i magen',
      'vill vi inte ha',
      'vill vi ej ha',
      'tal vi inte',
      'ater vi inte',
      'gillar vi inte',
      'vill jag inte ha',
      'vill jag ej ha',
      'tal jag inte',
      'ater jag inte',
      'gillar jag inte',
    ])
      no.split(' '),
  ];

  /// After these "med" still belongs to the no: "inget med räkor".
  static const holders = {'inget', 'ingenting'};

  static const joiners = {'och', 'eller', 'samt'};

  /// "utan ägg och utan mjölk".
  static const joinedNo = {'utan', 'inga', 'inget', 'ingen', 'inte', 'ej'};

  static const markers = {
    'men',
    'garna',
    'hellre',
    'helst',
    'med',
  };

  static const additions = {'ocksa', 'aven', 'inte', 'dessutom'};

  static const places = {'i', 'pa', 'med', 'till', 'for', 'fran'};

  /// What may end a refusal without changing it.
  static const endings = {'tack', 'idag', 'ikvall', 'alls', 'snalla'};

  /// What may also end a refusal, but says nothing good after a wished food:
  /// "inte fisk igen".
  static const afterNo = {'igen', 'nu', 'langre'};

  /// "fisk som inte är torr" is a wish for fish. Only what no recipe can be
  /// checked for: "fisk som inte är friterad" refuses fried fish, and asks.
  static const opinions = {
    'torr', 'torrt', 'torra', 'seg', 'segt', 'sega', 'trist', 'trista', //
    'trakig', 'trakigt', 'trakiga', 'tung', 'tungt', 'tunga', 'svar', 'svart',
    'svara', 'kranglig', 'krangligt', 'krangliga', 'dyr', 'dyrt', 'dyra',
    'smaklos', 'smaklost', 'smaklosa', 'mesig', 'mesigt', 'mesiga',
  };

  /// What someone eats for dinner and nobody refuses in one breath with nuts.
  /// Bread and cakes are left out: "utan ägg bröd" may refuse both.
  static const dishes = {
    'pasta', 'soppa', 'gryta', 'sallad', 'wok', 'tacos', 'paj', 'pizza', //
    'lasagne', 'risotto', 'curry', 'gratang', 'middag', 'lunch', 'frukost',
    'dessert', 'efterratt',
  };

  static const diets = ['vegetari', 'vegan', 'vegansk', 'pescetar', 'vego'];

  /// Words that are no food whatever they look like.
  static const fillers = {
    'men',
    'med',
    'och',
    'eller',
    'samt',
    'ha',
    'ata',
    'av',
    'en',
    'ett',
    'for',
    'som',
    'till',
    'pa',
    'i',
    'det',
    'den',
    'vi',
    'jag',
    'mat',
    'ren',
    'bar',
    'mal',
    'id',
    'gas',
  };

  static const noWords = {
    'utan',
    'inte',
    'itne',
    'inet',
    'intte',
    'inge',
    'igna',
    'ingna',
    'na',
    'naa',
    'nope',
    'ej',
    'aldrig',
    'inga',
    'inget',
    'ingen',
    'ingenting',
    'icke',
    'ikke',
    'nej',
    'nix',
    'noll',
    'zero',
    'no',
    'not',
    'dont',
    'without',
    'free',
    'bort',
    'borta',
    'bortsett',
    'borttaget',
    'fri',
    'fritt',
    'fria',
    'sjuk',
    'sjuka',
    'illa',
    'dalig',
    'daliga',
    'daligt',
    'farligt',
    'farliga',
    'utslag',
    'magont',
    'ont',
    'varken',
    'minus',
    'utom',
    'forutom',
    'exkl',
    'exklusive',
    'saknar',
    'saknas',
    'sallan',
    'sluta',
    'stryk',
    'stopp',
    'trott',
    'radd',
    'avsta',
    'avstar',
    'krakas',
    'kraks',
    'mindre',
    'ut',
    'nog',
    'uta',
    'utn',
    'undantag',
    'undanbedes',
    'utgar',
    'utga',
    'utgatt',
    'kliar',
    'klia',
    'klada',
    'usch',
    'fy',
    'magknip',
    'magkramp',
    'illamaende',
    'diarre',
  };

  static const noStarts = [
    'undvik',
    'slipp',
    'skipp',
    'hoppa',
    'hatar',
    'ogilla',
    'vagra',
    'avsky',
    'reager',
    'uteslut',
    'utelamn',
    'exkluder',
    'forbju',
    'bannlys',
    'bortval',
    'bojkott',
    'strunta',
    'slopa',
    'svullna',
    'svullen',
    'anafyla',
    'eksem',
    'giftig',
    'livsfarlig',
    'dodlig',
    'vidrig',
    'ackl',
  ];

  /// "laktosproblem", "nöthatare", "räkfobiker", in any form of the word.
  static final _aversion = RegExp(
    '(?:sjuk|fobi|fobisk|fobiker|besvar|problem|reaktion|reager|hatar|'
    'otalig|forbud|utslag|skrack|restriktion|vagrar|undvikar|motstandar)'
    r'(?:a|e|n|t|r|s|ar|are|aren|arna|en|et|er|erna|na|ande)?$|(?:free|radd)$',
  );

  /// "laktosfattig" and "mjölkreducerad" still have some of it, so they are
  /// neither a wish for it nor "-fri".
  static final _less = RegExp(
    '(?:fattig|reducera[dt]|reducerade|snal|los|lag|bantar|diet|diat)'
    r'(?:a|t|en)?$',
  );

  /// Whether [word] says no by how it ends. "Less of" counts only of a food:
  /// "benlös" and "fettsnål" refuse nothing.
  static bool endsInNo(String word, Lexicon lexicon) {
    if (_aversion.hasMatch(word)) return true;
    final ending = _less.firstMatch(word);
    return ending != null &&
        ending.start > 2 &&
        DeniedFood.allergenOf(
              word.substring(0, ending.start),
              DeniedFood.allergenNouns(lexicon),
            ) !=
            null;
  }
}

class RefusalForm {
  const RefusalForm(
    this.words, {
    this.plain = false,
    this.isAboutSomeone = false,
  });
  final List<String> words;
  final bool plain;
  final bool isAboutSomeone;
}
