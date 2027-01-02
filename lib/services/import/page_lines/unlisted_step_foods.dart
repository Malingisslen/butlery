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
    for (final MapEntry(key: food, value: names) in _names.entries)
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
    'mandel': 'krokant|frangipane|nötströssel|nötflingor|nötsmulor',
    'jordnötter': 'satésås|sataysås|groundnut oil|groundnut|monkey nut',
    'tofu':
        'natto|[kc]ecap manis|ketjap manis|textured vegetable protein|'
        'bean curd|tvp',
    'sesamfrön': "za['’]?atar|gomasio|gomashio",
    'russin':
        'raisin|sultana|prune|(?:soft )?dried (?:$_driedFruit)|'
        'torka(?:d|de) (?:$_driedFruit)',
    'vitvin': r'(?<!\d )port',
    'balsamvinäger': 'balsamic',
  };
}
