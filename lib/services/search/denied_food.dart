import 'package:butlery/models/menu/dislike_vocabulary.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/wish_text.dart';

/// What a food someone said no to stands for: which allergen it is, and
/// whether a recipe has it. Leans to leaving a dish out.
class DeniedFood {
  const DeniedFood._();

  static Map<String, String> allergenNouns(Lexicon lexicon) => {
    for (final e in lexicon.of(LexiconCategory.allergenNounStems).entries)
      WishText.fold(e.key): e.value,
  };

  /// The allergen a folded [word] is or is made of: "nötter", "äggvita",
  /// "sojasås", "vetemjöl". A trusted FREE for the whole allergen is asked of
  /// "utan räkor" too, because scampi and "skaldjursmix" name no shrimp.
  static String? allergenOf(String word, Map<String, String> nouns) {
    final exact = nouns[word];
    if (exact != null) return exact;
    for (final MapEntry(:key, :value) in _foodAllergens.entries) {
      if (word.startsWith(key)) return value;
    }
    // A prepared food may contain an allergen without naming it. Keep
    // allergenNamed separate so a refusal still asks for clarification.
    if (word.startsWith('tahini')) return 'sesam';

    if (_beef.any(word.startsWith)) return null;
    // The longest noun decides: "jordnötssmör" is not "jord".
    String? best;
    for (final noun in nouns.keys) {
      if (noun.length < 3 || _notAllergens.contains(nouns[noun])) continue;
      if (!word.startsWith(noun)) continue;
      if (best == null || noun.length > best.length) best = noun;
    }
    return best == null ? null : nouns[best];
  }

  /// A request to remove the ingredient itself can be honored literally.
  /// A compound such as "tahinisås" may be listed under a different name.
  static bool isPreparedIngredient(String word) =>
      const {'tahini', 'tahinin'}.contains(word);

  /// The allergen [word] is, and not only a dish made of it: "vete", "mejeri",
  /// "cashewnötter" and "mjölkprotein", but not "mandelkaka" or "vetebröd".
  static String? allergenNamed(String word, Map<String, String> nouns) {
    final isName = [...nouns.keys, ..._foodAllergens.keys].any(
      (n) => word.startsWith(n) && _nameEnd.hasMatch(word.substring(n.length)),
    );
    return isName ? allergenOf(word, nouns) : null;
  }

  static final _nameEnd = RegExp(
    r'^s?(protein|produkt|pulver|socker|fett|mjol|not|fron|bon)?t?'
    r'(a|e|n|r|t|na|en|et|er|ar|or|erna|arna|orna)?$',
  );

  /// Whether [word] is a slip of the keys away from [noun].
  static bool isSlipOf(String word, String noun) {
    if (word.length < 4 || noun.length < 4) return false;
    final most = word.length > 4 && noun.length > 4 ? 2 : 1;
    if ((word.length - noun.length).abs() > most) return false;
    return distance(word, noun) <= most;
  }

  /// The allergens of the nouns [word] is nearest to, by a slip of the keys.
  static Set<String> slipsOf(String word, Map<String, String> nouns) {
    final near = <int, Set<String>>{};
    for (final MapEntry(key: noun, :value) in nouns.entries) {
      if (noun.length < 5 || !isSlipOf(word, noun)) continue;
      near.putIfAbsent(distance(word, noun), () => {}).add(value);
    }
    return near[1] ?? near[2] ?? const {};
  }

  /// How many letters added, dropped, changed or swapped part two words.
  static int distance(String word, String noun) {
    var before = <int>[];
    var last = List.generate(noun.length + 1, (j) => j);
    for (var i = 1; i <= word.length; i++) {
      final row = [i];
      for (var j = 1; j <= noun.length; j++) {
        final same = word[i - 1] == noun[j - 1];
        var cost = last[j - 1] + (same ? 0 : 1);
        if (last[j] + 1 < cost) cost = last[j] + 1;
        if (row[j - 1] + 1 < cost) cost = row[j - 1] + 1;
        final swapped =
            i > 1 &&
            j > 1 &&
            word[i - 1] == noun[j - 2] &&
            word[i - 2] == noun[j - 1];
        if (swapped && before[j - 2] + 1 < cost) cost = before[j - 2] + 1;
        row.add(cost);
      }
      before = last;
      last = row;
    }
    return last.last;
  }

  static bool isIn(
    Recipe recipe,
    String word, {
    bool inTitle = true,
  }) {
    final forms = _forms(word);
    final known = knownDislike(word);
    if (known != null) {
      return DislikeVocabulary.recipeContainsAny(recipe, {known});
    }
    bool isIt(String token) {
      // "Äggfria nudlar" have no egg, and beef ("nötfärs") no nuts.
      if (_free.hasMatch(token)) return false;
      if (forms.contains('nott') && _beef.any(token.startsWith)) return false;
      if (forms.any(token.startsWith)) return true;
      // The last part of a Swedish compound says what it is: "jätteräkor".
      final root = stem(token);
      if (forms.any((f) => f.length > 2 && root.endsWith(f))) return true;
      // "Grädden" is without its last letter here, "vispgrädde" is not.
      final bareRoot = _withoutE(root);
      return forms
          .map(_withoutE)
          .any((f) => f.length > 3 && bareRoot.endsWith(f));
    }

    for (final line in recipe.ingredients) {
      if (WishText.tokens(line).map(WishText.fold).any(isIt)) return true;
    }
    if (!inTitle) return false;
    final title = WishText.tokens(recipe.title).map(WishText.fold).toList();
    // "Paj utan räkor" names what it is free from.
    return !title.any(_titleNo.contains) && title.any(isIt);
  }

  static final _free = RegExp(r'.{3,}(?:fri(?:tt|a)?|free)$');

  static String? knownDislike(String word) {
    final s = stem(word);
    return _englishDislikes[word] ??
        _englishDislikes[s] ??
        DislikeVocabulary.keys
            .where((key) => stem(WishText.fold(key)) == s)
            .firstOrNull;
  }

  static const _englishDislikes = {
    'onion': 'lök',
    'onions': 'lök',
    'shallot': 'lök',
    'shallots': 'lök',
    'scallion': 'lök',
    'scallions': 'lök',
    'leek': 'lök',
    'leeks': 'lök',
    'garlic': 'vitlök',
    'mushroom': 'svamp',
    'mushrooms': 'svamp',
    'cilantro': 'koriander',
    'coriander': 'koriander',
    'olive': 'oliver',
    'olives': 'oliver',
    'tomato': 'tomat',
    'tomatoes': 'tomat',
    'eggplant': 'aubergine',
    'beet': 'rödbetor',
    'beets': 'rödbetor',
    'beetroot': 'rödbetor',
    'raisin': 'russin',
    'raisins': 'russin',
    'herring': 'inlagd sill',
    'liver': 'lever',
  };

  /// [word] without its ending, and the other shapes the same word takes:
  /// "mandlar" is "mandel", "morötter" is "morot", "peston" is "pesto",
  /// "cashewnötter" may be written "cashew".
  static List<String> _forms(String word) {
    final root = stem(word);
    final name = RefusalWords.nameBehind(word);
    return [
      root,
      if (name != null) stem(name),
      if (RegExp(r'[^aeiouy]l$').hasMatch(root))
        '${root.substring(0, root.length - 1)}el',
      if (RegExp(r'[^aeiouy]el$').hasMatch(root))
        '${root.substring(0, root.length - 2)}l',
      if (root.endsWith('ott')) root.substring(0, root.length - 1),
      ?RegExp(r'^(.{4,})nott?$').firstMatch(root)?.group(1),
      ...?_englishSynonyms[root],
      ...?_englishSynonyms[word],
    ];
  }

  /// Swedish stems → English food stems so "utan kyckling" / "utan spenat"
  /// also filters English ingredient lines.
  static const _englishSynonyms = {
    'kyckling': ['chicken'],
    'lax': ['salmon'],
    'flask': ['pork'],
    'notkott': ['beef'],
    'ost': ['cheese'],
    'smor': ['butter'],
    'gradd': ['cream'],
    'mjolk': ['milk'],
    'agg': ['egg'],
    'potatis': ['potato'],
    'morot': ['carrot'],
    'morott': ['carrot'],
    'spenat': ['spinach'],
    'bon': ['bean'],
    'lins': ['lentil'],
    'ingefar': ['ginger'],
    'gurk': ['cucumber'],
    'maj': ['corn'],
    'art': ['pea'],
    'kal': ['cabbage'],
    'torsk': ['cod'],
    'tonfisk': ['tuna'],
    'skink': ['ham'],
    'korv': ['sausage'],
    'rak': ['shrimp', 'prawn'],
    'kott': ['meat'],
    'fisk': ['fish'],
    'ris': ['rice'],
    'kanel': ['cinnamon'],
    'appl': ['apple'],
    'banan': ['banana'],
    'persilj': ['parsley'],
    'basilik': ['basil'],
    'timjan': ['thyme'],
    'rosmarin': ['rosemary'],
    'selleri': ['celery'],
    'senap': ['mustard'],
    'sesam': ['sesame'],
    'soj': ['soy', 'soya'],
  };

  static String _withoutE(String word) =>
      word.endsWith('e') ? word.substring(0, word.length - 1) : word;

  static String stem(String word) {
    for (final ending in _endings) {
      if (word.endsWith(ending) && word.length - ending.length >= 3) {
        return word.substring(0, word.length - ending.length);
      }
    }
    return word;
  }

  static const _endings = [
    'orna',
    'arna',
    'erna',
    'or',
    'ar',
    'er',
    'en',
    'et',
    'an',
    'a',
  ];

  /// Foods that name no allergen in the lexicon, by how the word starts.
  static const _foodAllergens = {
    'mejeri': 'mjölk',
    'komjolk': 'mjölk',
    'milk': 'mjölk',
    'dairy': 'mjölk',
    'lactose': 'laktos',
    'whey': 'mjölk',
    'casein': 'mjölk',
    'kasein': 'mjölk',
    'vassle': 'mjölk',
    'egg': 'ägg',
    'vete': 'gluten',
    'rag': 'gluten',
    'dinkel': 'gluten',
    'spannmal': 'gluten',
    'korn': 'gluten',
    'wheat': 'gluten',
    'barley': 'gluten',
    'rye': 'gluten',
    'spelt': 'gluten',
    'semolina': 'gluten',
    'rak': 'kräftdjur',
    'scampi': 'kräftdjur',
    'kraft': 'kräftdjur',
    'hummer': 'kräftdjur',
    'krabb': 'kräftdjur',
    'languster': 'kräftdjur',
    'havskraft': 'kräftdjur',
    'shrimp': 'kräftdjur',
    'prawn': 'kräftdjur',
    'lobster': 'kräftdjur',
    'crab': 'kräftdjur',
    'crayfish': 'kräftdjur',
    'crustacean': 'kräftdjur',
    'shellfish': 'skaldjur',
    'fish': 'fisk',
    'nuts': 'nötter',
    'peanut': 'jordnötter',
    'soy': 'soja',
    'soya': 'soja',
    'celery': 'selleri',
    'celeriac': 'selleri',
    'mustard': 'senap',
    'sesame': 'sesam',
    'lupin': 'lupin',
    'sulfite': 'sulfiter',
    'sulphite': 'sulfiter',
    'mussl': 'blötdjur',
    'mussel': 'blötdjur',
    'clam': 'blötdjur',
    'oyster': 'blötdjur',
    'scallop': 'blötdjur',
    'squid': 'blötdjur',
    'octopus': 'blötdjur',
    'calamari': 'blötdjur',
    'mollus': 'blötdjur',
    'blamussl': 'blötdjur',
    'pilgrimsmussl': 'blötdjur',
    'ostron': 'blötdjur',
    'blackfisk': 'blötdjur',
    'mandel': 'trädnötter',
    'mandl': 'trädnötter',
    'almond': 'trädnötter',
    'marsipan': 'trädnötter',
    'cashew': 'trädnötter',
    'valnot': 'trädnötter',
    'walnut': 'trädnötter',
    'hasselnot': 'trädnötter',
    'hazelnut': 'trädnötter',
    'pistage': 'trädnötter',
    'pistasch': 'trädnötter',
    'pistachio': 'trädnötter',
    'pekan': 'trädnötter',
    'pecan': 'trädnötter',
    'paranot': 'trädnötter',
    'macadamia': 'trädnötter',
    'pinjenot': 'trädnötter',
    'pinenut': 'trädnötter',
    'treenut': 'trädnötter',
  };

  static const _beef = ['notkott', 'notfars', 'notkrea', 'notfile'];

  /// Lexicon nouns that are foods, not allergens: "utan köttfärs" is no
  /// demand for a dish without any meat.
  static const _notAllergens = {'kött', 'fläsk', 'nötkött', 'alkohol'};

  static bool isNoAllergen(String key) => _notAllergens.contains(key);

  static const _titleNo = {
    'utan',
    'inte',
    'ej',
    'inga',
    'ingen',
    'inget',
    'without',
    'no',
  };
}
