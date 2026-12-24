import 'package:butlery/services/search/denied_food.dart';

/// Swedish word forms for searching: "tomaterna", "tomat" and "körsbärstomater"
/// are the same food. Every word here is folded to plain letters. Pure.
///
/// Only for finding. A no is read by `RefusalReader`, which has forms of its own.
class WordForms {
  const WordForms._();

  static const _endings = [
    'arnas', 'ernas', 'ornas', 'arna', 'erna', 'orna', 'aste', 'ande', //
    'ens', 'ets', 'are', 'ade', 'ast', 'na', 'en', 'et', 'ar', 'er', 'or',
    'at', 'ad', 'as', 'a', 'e', 'n', 't', 's',
  ];

  static const _irregular = {
    'morotter': 'morot',
    'morotterna': 'morot',
    'rotter': 'rot',
    'applen': 'apple',
    'applena': 'apple',
    'appel': 'apple',
    'bocker': 'bok',
    'musslor': 'mussl',
    'musslorna': 'mussl',
    'mussla': 'mussl',
    'musslan': 'mussl',
    'mussel': 'mussl',
    'agget': 'agg',
    'aggen': 'agg',
    'notter': 'notter',
    'notterna': 'notter',
    'soppor': 'soppa',
    'kott': 'kott',
    'kottet': 'kott',
    'ratt': 'ratt',
    'latt': 'latt',
    'gott': 'gott',
    'fett': 'fett',
    'fisk': 'fisk',
    'ris': 'ris',
    'riset': 'ris',
    'enkelt': 'enkl',
    'enkel': 'enkl',
    'vilt': 'vilt',
    'viltet': 'vilt',
    'sasen': 'sas',
    'saser': 'sas',
    'sas': 'sas',
    'fars': 'fars',
    'sallad': 'sallad',
    'plattar': 'plattar',
    'plattor': 'plattor',
  };

  /// Words that begin like a food but are another: "färsk" is no färs.
  static const _other = {
    'fars': ['farsk', 'farska'],
    'sallad': ['salladslok', 'salladsblad'],
  };

  /// "Currypasta" and "leverpastej" are no pasta. Left out here are the pastes
  /// that are as often a dish: "räkpasta", "tomatpasta".
  static final _noPasta = RegExp(
    r'pastej|pastoris|pastinac|pastinak|pastill|pastrami|'
    r'(?:curry|miso|chili|harissa|tahini|sesam|wasabi|tamarind|galanga|'
    r'citrongras|vanilj|socker|krydd|ingefars?|gochujang|umami|nots?|mandel|'
    r'pistage|dadel|lakrits|sambal|laksa)past(?:a|an|or|orna)$',
  );

  static final _stems = <String, String>{};

  /// What is left of [word] when its ending is taken off, at least three
  /// letters.
  static String stem(String word) {
    if (_stems.length > 20000) _stems.clear();
    return _stems[word] ??= _stem(word);
  }

  static String _stem(String word) {
    final known = _irregular[word];
    if (known != null) return known;
    for (final ending in _endings) {
      if (word.length - ending.length >= 3 && word.endsWith(ending)) {
        return word.substring(0, word.length - ending.length);
      }
    }
    return word;
  }

  /// Whether [token], a word of a recipe, is [word] in some form, or a
  /// compound that starts or ends with it. A short stem must be the token's
  /// own, or its last part: "lökar" is in "rödlök", "bönor" not in "bondbröd".
  static bool isForm(String token, String word) {
    final root = stem(word);
    if (_other[root]?.any(token.startsWith) ?? false) return false;
    if (word.startsWith('pasta') && _noPasta.hasMatch(token)) return false;
    if (root.length >= 4) return token.contains(root);
    final other = stem(token);
    return other == root || (other.length > 5 && other.endsWith(root));
  }

  /// "Gravad" is a way to cure salmon and no slip of "gravid".
  static const _cured = {'gravad', 'gravade', 'gravat', 'graved'};

  /// The word of [demands] that [word] is a slip of, by a wider measure than
  /// [corrections]: to leave out a "vegitarsk" would show meat.
  static String? demandMeant(String word, Iterable<String> demands) =>
      word.length < 5 || _cured.contains(word)
      ? null
      : demands
            .where(
              (demand) =>
                  demand.length > 4 &&
                  _alikeStart(demand, word) &&
                  DeniedFood.distance(word, demand) <=
                      (word.length < 7 ? 1 : 2),
            )
            .firstOrNull;

  /// The words of [known] that [word] is most likely a slip of, the nearest
  /// ones only and at most three.
  ///
  /// [inSentence] words are sooner a part of the sentence than a slip, so only
  /// a longer one that is a single letter away counts.
  static List<String> corrections(
    String word,
    Iterable<String> known, {
    bool inSentence = false,
  }) {
    if (word.length < 5) return const [];
    final most = inSentence || word.length < 7 ? 1 : 2;
    final alike = known.where((k) => k.length > 3 && _alikeStart(k, word));
    bool isNear(String candidate, int allowed) =>
        DeniedFood.distance(word, candidate) <= allowed;
    // Not typed to the end yet, and slipped on the way.
    bool isBegun(String candidate) =>
        candidate.length > word.length + 1 &&
        isNear(candidate.substring(0, word.length), 1);
    for (final test in [
      (String k) => isNear(k, 1),
      isBegun,
      if (most == 2) (String k) => isNear(k, 2),
    ]) {
      final near = alike.where(test).toSet().take(3).toList();
      if (near.isNotEmpty) return near;
    }
    return const [];
  }

  /// A slip seldom hits the first letter, while other words often differ there:
  /// "norskt" is no "torsk".
  static bool _alikeStart(String a, String b) =>
      a[0] == b[0] || (a[0] == b[1] && a[1] == b[0]);
}
