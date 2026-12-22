import 'package:butlery/services/ingredients/free_from_marks.dart';

/// BUT-2637: [FreeFromMarks] as the recipe match needs it: words written
/// together ("veganmajonnäs") count too, and words about the cut ("benfri")
/// do not. In doubt a word counts: a missed match costs less than ordinary
/// milk covering a lactose-free recipe.
///
/// Ported to `functions/src/family/pantry-identity.ts`; change both.
class ProductMarks {
  const ProductMarks._(this.words, this.marks);

  factory ProductMarks.of(String name) {
    final read = FreeFromMarks.of(_spelled(name));
    // [FreeFromMarks] drops the brand from "Alpro sojayoghurt". In "Alpro
    // yoghurt med mandel" the almond does not make the yoghurt plant-based.
    final brand = read.words.any(_plantProduct.hasMatch)
        ? null
        : _plantBrand.firstMatch(name.toLowerCase())?[1];
    return ProductMarks._(read.words, {
      ...read.contentMarks,
      ?brand,
      for (final match in _plantDairy.allMatches(name.toLowerCase())) match[1]!,
    });
  }

  /// The lowercase words that are not marks.
  final List<String> words;

  final Set<String> marks;

  static bool same(String a, String b) =>
      join(ProductMarks.of(a).marks) == join(ProductMarks.of(b).marks);

  /// Whether [name] says it is not the ordinary product.
  static bool any(String name) => ProductMarks.of(name).marks.isNotEmpty;

  /// Whether [word] is a plant dairy word such as "risgrädde".
  static bool isPlantDairy(String word) => _plantDairy.hasMatch(word);

  static String join(Set<String> marks) => (marks.toList()..sort()).join(' ');

  // Words written together ("veganmajonnäs", "vetefri-pasta", "lf-mjölk"):
  // [FreeFromMarks] leaves them in the name, but the lookup still finds the
  // ordinary product, so [_spelled] takes them apart first.
  static const _allergen =
      'gluten|laktos|mjölkprotein|mjölk|mejeri|ägg|jordnöts?|nöts?|mandel|soja|'
      'vete|råg|korn|havre|sesam|senap|selleri|lupin|fisk|skaldjurs?';
  static const _english = 'lactose|milk|dairy|egg|nut|soy|wheat';
  static const _and = '(?:och|eller|samt|and|or)';
  static const _listable = '$_allergen|$_english|nötter|jordnötter|socker|jäst';
  static const _isFree = '(?:fritt|fria|fri|free)(?![a-zåäöéü])';

  static final _joinedKind = RegExp(
    '(?<![a-zåäöéü])(vegansk|vegan|vego|växtbaserad|växt(?!hus|od)|låglaktos|'
    'laktosreducerad|laktosbefriad)-?(?=[a-zåäöéü]{3}|(?<=växt) )'
    '(?!sk[at]?(?![a-zåäöéü])|baserad|baserat)',
  );
  static final _joinedFree = RegExp(
    '(?<![a-zåäöéü])($_allergen)-?'
    '(?:fritt|fria|fri)-?(?=[a-zåäöéü]{3})'
    '(?!t?t(?:er|yr)|tes(?![a-zåäöéü])|kadell|kass)',
  );
  static final _joinedEnglish = RegExp(
    '(?<![a-zåäöéü])(lactose|gluten|milk|dairy|egg|nut|soy|wheat)-?free',
  );
  // "gluten- och laktosfri", "gluten, mjölk och äggfri": the ending belongs to
  // every word in the list. "mjölk och äggfri majonnäs" can be two foods, so a
  // list needs a loose hyphen, a slash or a word that is no food ([_spreads]).
  static final _sharedEnding = RegExp(
    '(?<![a-zåäöéü])((?:(?:[a-zåäöéü]+-|(?:$_listable)'
    '(?![a-zåäöéü]))[ ,/&+]*(?:$_and )?)+)(?=[a-zåäöéü]{2,}?[ -]?$_isFree)',
  );
  static final _spreads = RegExp('-(?![a-zåäöéü])|/|gluten|laktos|lactose');
  static final _sharing = RegExp(
    '(?<![a-zåäöéü])($_listable)(?![a-zåäöéü])-?[ ,/&+]*(?:$_and )?',
  );
  static final _listed = RegExp(
    '(?<![a-zåäöéü])(?:(?:fritt|fria|fri) från|free from|utan|without) '
    '(?:(?:salt|fett)(?:,? $_and |, ))?'
    '((?:$_listable|mejeriprodukter)'
    '(?:(?:,? $_and |, ?| ?[/&+] ?)'
    '(?:$_listable|mejeriprodukter))*)'
    '(?![a-zåäöéü])',
  );
  static final _letters = RegExp('[a-zåäöéü]+');
  static final _englishWord = RegExp('^(?:$_english)\$');
  static final _andWord = RegExp('^$_and\$');
  static final _plantBrand = RegExp(
    '(?<![a-zåäöéü])(alpro|oatly|planti|violife|naturli)(?![a-zåäöéü])',
  );
  static final _plantProduct = RegExp(
    '^(?:soja|havre|mandel|kokos|cashew|hampa|växt|ärt|ris).*'
    '(?:mjölk|dryck|yoghurt|gurt|grädde?|fraiche|kvarg|ost|glass|smör)\$',
  );
  static final _hyphenated = RegExp(
    '(?<![a-zåäöéü])(lf|gf|alpro|valio|oatly|planti|violife|naturli)-',
  );
  static final _plantDairy = RegExp(
    '(?<![a-zåäöéü])(ärt|ris|potatis|hampa|lin|quinoa)'
    '-?(?=grädd|mjölk|dryck|yoghurt|fraiche|kvarg|ost(?![a-zåäöéü]))',
  );

  static String _free(String word) =>
      _englishWord.hasMatch(word) ? '$word free ' : '${word}fri ';

  static String _spelled(String name) => name
      .toLowerCase()
      .replaceAllMapped(
        _listed,
        (m) => [
          for (final word in _letters.allMatches(m[1]!))
            if (!_andWord.hasMatch(word[0]!)) _free(word[0]!),
        ].join(),
      )
      .replaceAllMapped(
        _sharedEnding,
        (m) => _spreads.hasMatch(m[1]!)
            ? m[1]!.replaceAllMapped(_sharing, (word) => _free(word[1]!))
            : m[1]!,
      )
      .replaceAllMapped(
        _joinedKind,
        (m) => m[1] == 'växt' ? 'växtbaserad ' : '${m[1]} ',
      )
      .replaceAllMapped(_joinedFree, (m) => '${m[1]}fri ')
      .replaceAllMapped(_joinedEnglish, (m) => '${m[1]} free ')
      .replaceAllMapped(_hyphenated, (m) => '${m[1]} ');
}
