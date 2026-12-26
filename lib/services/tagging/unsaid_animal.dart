import 'package:butlery/models/tagging/ingredient_data.dart';

/// A cut of meat named without its animal: "rökt bog" is pork in most shops,
/// and the registry has "bog" as a name of lamb. Its allergens stand, but no
/// verdict may say the row is free of another animal (BUT-2683).
///
/// "Vilt" is one of them: it may be wild boar (BUT-2695).
///
/// "Köttfärs" is not one of them: it is read as beef by decision (BUT-2608).
abstract final class UnsaidAnimal {
  /// Laid on the match in place of the animal the row does not say.
  static const property = 'unsaid-animal';

  /// What a verdict must read as unknown when [property] is there.
  static const animals = {'pork', 'beef'};

  /// Laid on rum, which has the same Swedish name as fish roe.
  static const roeProperty = 'unsaid-roe';

  /// Laid on fresh pasta, which is made with egg as often as not. The
  /// registry has the dried kind.
  static const eggProperty = 'unsaid-egg';

  /// Laid on bone broth, read as any bouillon, and on patties, read as the
  /// ones of fish.
  static const meatProperty = 'unsaid-meat';

  static const reason = 'Food with no animal named';

  /// What no verdict may call [row] free of because of how it was written.
  static Set<String> openFor(IngredientData row) => {
    if (row.hasProperty(property)) ...animals,
    if (row.hasProperty(meatProperty)) ...{
      ...animals,
      'meat',
      'poultry',
      'animal-product',
    },
    if (row.hasProperty(roeProperty)) ...{'fish', 'animal-product'},
    if (row.hasProperty(eggProperty)) ...{'egg', 'animal-product'},
  };

  /// The names of the marked rows of [matched].
  static List<String> rowsIn(Iterable<IngredientData> matched) => [
    for (final row in matched)
      if (openFor(row).isNotEmpty) row.swedish,
  ];

  static const _cuts =
      '(?:bog(?:en)?|stek(?:en|ar)?|färs(?:en)?|kött(?:et)?|kotlett(?:en|er)?|'
      '(?:gryt|kött|bog|nack)bit(?:ar(?:na)?)?|nacke|revben|skenben|bräss|fötter|hash|'
      '(?:cutlet|chop|shank|rib|tenderloin|breast|shoulder|kidney)s?|liver|schnitzel|schnitzlar|lägg|lever|hjärta|'
      'bringan?|(?:ytter|inner)?fil[eé](?:er)?|medaljong(?:er)?|innanlår|tomahawk|tunga|njur(?:e|ar)|'
      r'märgben)';

  static final _cut = RegExp('^$_cuts\$');

  /// "Kyckling filé", "ox stek": the animal, written apart from the cut.
  static final _animal = RegExp(
    '^(?:ren|får|get|ox|anka|gås|kid|ripa|elk|deer|boar|hen|moose|goose|duck|'
    'veal|suovas|.*hare|.*(?:lamm|killing|kalv|biff|fläsk|gris|skink|'
    'vildsvin|älg|hjort|rådjur|häst|kanin|kyckling|höns|kalkon|struts|'
    'vaktel|tjäder|vildfåg|rapphön|pärlhön|mjölmask|chicken|beef|pork|lamb|'
    r'turkey|reindeer|venison|rabbit).*|(?:renskav|renkött|ren(?:stek|färs|'
    r'fil[eé]|korv|hjärta|tunga|blod)|ank|gås|får|get|ox|'
    r'nöt(?!ter|smör|skal|mix|kräm)).*)$',
  );

  /// What a row for meat of a known kind has. One with none of these
  /// ("grytkött", "paté", "skav" read as reindeer) goes by what is written,
  /// whether or not the word is in [_cut].
  static const _saysWhich = {'pork', 'beef', 'poultry'};

  /// "Hamburgare" is a name of the beef patty, but bought ones may be mixed
  /// with pork, and the row may say pork. Only a row that names beef and no pig
  /// is taken as beef.
  static const _burger = 'beef-burger-patty';
  static final _beef = RegExp(
    r'^(?:nöt(?:kött.*|färs.*)?|ox(?:e|en|kött|färs)?|högrev.*|angus.*|beef)$',
  );
  static final _pig = RegExp('gris|fläsk|svin|skink|bacon|pork|bland');

  static final _bouillon = RegExp('buljon|bouillon|broth');
  static final _boneBroth = RegExp(
    r'bone[\s-]*broth|benbuljong',
    caseSensitive: false,
  );
  static final _patty = RegExp(r'\bpatt(?:y|ies)\b', caseSensitive: false);
  static final _fishPatty = RegExp(
    r'\b(?:fish|fisk)\w*\s+patt',
    caseSensitive: false,
  );

  static final _roe = RegExp(
    r'(?<![a-zåäöéü])rom(?![a-zåäöéü])',
    caseSensitive: false,
  );
  static final _drink = RegExp(
    r'(?<![a-zåäöéü])(?:cl(?![a-zåäöéü])|rum(?![a-zåäöéü])|'
    r'(?:mörk|ljus|vit|brun|lagrad|jamaica\w*|kubansk)\s+rom(?![a-zåäöéü])|'
    r'rom,?\s+\(?(?:mörk|ljus|vit|brun|lagrad)(?![a-zåäöéü]))',
    caseSensitive: false,
  );

  static const _pasta =
      '(?:pasta|spagh?ett?i|linguine|fett?uccine|pappardelle|bucatini|'
      'penne|rigatoni|gnocchetti|orecchiette)';
  static final _freshPasta = RegExp(
    '(?<![a-zåäöéü])(?:(?:färska?|fresh)\\s+$_pasta|'
    '$_pasta,?\\s+\\(?(?:färsk|fresh))(?![a-zåäöéü])',
    caseSensitive: false,
  );

  static final _word = RegExp('[a-zåäöéü]+');

  /// What joins one food to another: the animal has to stand on the same
  /// side as the meat ("skav i kycklingbuljong").
  static final _link = RegExp(
    r'\s(?:med|i|på|och|samt|eller|till|with|in|and|or|on)\s|[+&/]',
  );

  /// What the row says it is not: "hamburgare utan nöt" may still be pork. A
  /// cut after it is the food itself: "utan ben nacke".
  static final _denied = RegExp(
    '(?<![a-zåäöéü])(?:utan|ej|inte|without|not)(?![a-zåäöéü])'
    '(?:(?!(?<![a-zåäöéü])$_cuts(?![a-zåäöéü]))[^,;()])*',
  );

  /// [hit], marked when [written] names meat and no animal, or a cut and no
  /// animal before it. An animal after it stays unsaid, since the registry was
  /// asked for the cut: "bog av gris" is read as lamb.
  /// [line] is the whole row, which may say that rum is meant.
  static IngredientData mark(
    String written,
    IngredientData hit, {
    String line = '',
  }) {
    final row = line.isEmpty ? written : line;
    if (_bouillon.hasMatch(hit.id) &&
            !hit.hasProperty('meat') &&
            _boneBroth.hasMatch(row) ||
        hit.id == 'fiskfrikadeller' &&
            _patty.hasMatch(row) &&
            !_fishPatty.hasMatch(row)) {
      return hit.copyWith(properties: {...hit.properties, meatProperty});
    }
    if (hit.id == 'rom' && _roe.hasMatch(row) && !_drink.hasMatch(row)) {
      return hit.copyWith(properties: {...hit.properties, roeProperty});
    }
    if (hit.group == 'grain/pasta-bread' &&
        !hit.properties.contains('egg') &&
        !hit.properties.contains('meat') &&
        _freshPasta.hasMatch(row)) {
      return hit.copyWith(properties: {...hit.properties, eggProperty});
    }
    if (!hit.properties.contains('meat')) return hit;
    final sides = [
      for (final side
          in written.toLowerCase().replaceAll(_denied, ' ').split(_link))
        [for (final m in _word.allMatches(side)) m[0]!],
    ];
    final unsaid = _saysWhich.any(hit.properties.contains)
        ? sides.any(_cutUnsaid) || hit.id == _burger && !_saysBeefOnly(sides)
        : sides.any(_cutUnsaid) || _meatUnsaid(sides, hit);
    if (!unsaid) return hit;
    return hit.copyWith(properties: {...hit.properties, property});
  }

  static bool _saysBeefOnly(List<List<String>> sides) {
    final words = sides.expand((side) => side);
    return words.any(_beef.hasMatch) && !words.any(_pig.hasMatch);
  }

  static bool _cutUnsaid(List<String> words) {
    final at = words.indexWhere(_cut.hasMatch);
    return at != -1 && !words.take(at).any(_animal.hasMatch);
  }

  /// Whether the side [hit] was read from names no animal; all of them when
  /// none shows a name of it.
  static bool _meatUnsaid(List<List<String>> sides, IngredientData hit) {
    final names = [
      for (final name in [
        hit.swedish,
        hit.english,
        ...hit.aliasesSv,
        ...hit.aliasesEn,
        ...hit.searchTerms,
      ])
        for (final m in _word.allMatches(name.toLowerCase()))
          if (m[0]!.length > 2) m[0]!,
    ];
    final read = sides.where(
      (words) => words.any((w) => names.any((n) => w.contains(n))),
    );
    return (read.isEmpty ? sides : read).any(
      (words) => !words.any(_animal.hasMatch) && !words.any(_cut.hasMatch),
    );
  }
}
