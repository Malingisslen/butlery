import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/merged_row.dart';

/// Whether a recipe line says its food is made without what the registry
/// match is made of: "vegansk mjölk" and "dairy-free milk" are not milk. Only
/// what the claim rules out goes: "vegansk smördeg" still holds gluten
/// (BUT-2608).
///
/// "Laktosfri" is no such word: lactose-free milk still holds milk protein.
abstract final class FreeOfClaim {
  static const _meat = {
    'meat',
    'fish',
    'crustacean',
    'mollusc',
    'seafood',
    'beef',
    'pork',
    'poultry',
    'lamb',
    'game',
  };
  static const _dairy = {'dairy', 'contains-lactose'};
  static const _animal = {..._meat, ..._dairy, 'animal-product', 'egg'};

  /// "Mjölkfri", "dairy-free", "utan mjölk", "free of milk". Free-range eggs
  /// are eggs.
  static RegExp _without(String word, {String also = r'(?!)'}) => RegExp(
    // swedish-boundary-ok: every word is folded ASCII
    '\\b(?:(?:$word)[- ]?(?:fri(?:tt|a)?|free(?![- ]range))|'
    // swedish-boundary-ok: every word is folded ASCII
    '(?:utan|fri(?:tt|a)? fran|free (?:of|from)|without) (?:$word)|$also)\\b',
  );

  /// Plant-based brands that never sell cow's milk, dairy, eggs or meat,
  /// though a generic name ("alpro mjölk", "planti grädde") leaves the plant
  /// base (soy, oat, almond, etc.) open.
  static final _plantBrands = RegExp(
    r'\b(alpro|oatly|planti|violife|naturli|sproud|oddlygood)\b',
  );
  static final _plantBrandAside = RegExp(
    r'\(\s*(?:fran\s+)?(alpro|oatly|planti|violife|naturli|sproud|oddlygood)\s*\)',
  );
  static final _negatedBrand = RegExp(
    r'\b(?:utan|ej|inte|without|not)\s+(?:alpro|oatly|planti|violife|naturli|sproud|oddlygood)\b',
  );
  static final _rumWord = RegExp(r'\b(?:rom|rum)\b');

  /// What a word or phrase of the line rules out. Read on the folded line.
  static final _claims = <(RegExp, Set<String>)>[
    (
      RegExp(
        r'\b(vegan|(vaxt|plant)basera[dt]|vegetabilisk|'
        r'plant(?=based|milk|mjolk|dry|drink|\b)|vego(?=mjolk|gradde|yoghurt|smor|ost)|veg(?=[ -]?milk)|(?=(vaxt|vegan)[a-z]{3}))',
      ),
      _animal,
    ),
    (_plantBrands, _animal),
    (
      RegExp(
        r'\b(vegetarian|vegetariskt?|vegetariska|veggie|meatless|'
        r'(?=vego[a-z]{3}))\b',
      ),
      _meat,
    ),
    (_without('kott|meat'), _meat),
    (
      _without(
        'mjolk(?:protein)?|mejeri|dairy|milk',
        also: 'non[- ]?dairy|milkless',
      ),
      _dairy,
    ),
    (_without('agg|egg', also: 'eggless'), {'egg'}),
    (_without('gluten', also: 'gf'), {'contains-gluten'}),
    (_without('soja|soj|soya|soy'), {'soy'}),
  ];

  /// Whether [hit] is a false "rom" (rum) match via the search term "dryck"
  /// on a plant-brand drink row ("2 dl alpro dryck").
  static bool isPlantBrandDrink(String line, IngredientData hit) {
    if (hit.id != 'rom') return false;
    final folded = _fold(line);
    return _plantBrands.hasMatch(folded) && !_rumWord.hasMatch(folded);
  }

  /// The cook picks the kind, a plant drink included: "milk of choice", "milk
  /// or dairy alternative", "valfri mjölk". "(Valfritt)" only says that the
  /// food is optional.
  static final _anyKind = RegExp(
    r'\b(of (your |own )?(choice|preference|liking)|choice of|'
    r'you (like|prefer)|(any|other|another|whatever|preferred|favou?rite)( [a-z]+)? '
    r'(milk|cream|yogh?urt|butter)|any (kind|type|sort)|valfri|'
    r'alternatives?|substitutes?|replacers?|replacements?|'
    r'[a-z]*(ersattning|ersattare|alternativ))\b',
  );

  /// Where one food ends and the next begins.
  static final _phraseEnd = RegExp(
    r'[,;:()/+&–]| - |\b(eller|och|or|and|med|with|samt|plus|alt|alternativt|el|ev|'
    r'eventuellt|resp|typ|t\.?\s?ex|exempel|exempelvis|mot|istallet|instead|'
    r'i|in|pa|on|till|to|annars|helst|som|such)\b',
  );

  /// The properties of [hit] that [line] says its food [name] is without.
  /// Counted only when every place that names the food says so, each read in
  /// its own ingredient of a run-together row, so "mjölk eller vegansk mjölk"
  /// is still milk.
  static Set<String> ruledOut(String line, String name, IngredientData hit) {
    final last = _fold(name).split(' ').last;
    if (last.length < 3) return const {};
    final hitHeads = {
      for (final term in [
        hit.swedish,
        hit.english,
        ...hit.aliasesSv,
        ...hit.aliasesEn,
      ])
        if (_fold(
              term,
            ).split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty).lastOrNull
            case final head? when head.length >= 3)
          head,
    };
    Set<String>? everywhere;
    for (final rawPiece in MergedRow.pieces(line).map(_fold)) {
      if (_isTheFreeOne(rawPiece, hit)) return const {};
      final piece = rawPiece.replaceAllMapped(
        _plantBrandAside,
        (m) => ' ${m[1]} ',
      );
      final hasPlantBrand = _plantBrands.hasMatch(piece);
      final usesHitHeads = hasPlantBrand && hitHeads.any(piece.contains);
      for (final phrase in piece.split(_phraseEnd)) {
        final at = usesHitHeads
            ? _firstHitIndex(phrase, hitHeads)
            : phrase.indexOf(last);
        if (at < 0) continue;
        final here = {
          for (final (claim, properties) in _claims)
            if (identical(claim, _plantBrands)
                ? claim.hasMatch(phrase) && !_negatedBrand.hasMatch(phrase)
                : claim.allMatches(phrase).any((m) => m.start <= at))
              ...properties,
        };
        everywhere = everywhere?.intersection(here) ?? here;
      }
    }
    final gone = hit.properties.intersection(everywhere ?? const {});
    if (gone.isEmpty) return const {};
    final left = hit.properties.difference(gone);
    return left.any(_animal.difference(const {'animal-product'}).contains)
        ? gone
        : {...gone, 'animal-product'}.intersection(hit.properties);
  }

  static int _firstHitIndex(String phrase, Iterable<String> terms) {
    var earliest = -1;
    for (final term in terms) {
      final at = phrase.indexOf(term);
      if (at >= 0 && (earliest < 0 || at < earliest)) {
        earliest = at;
      }
    }
    return earliest;
  }

  /// Whether [line] names a food without something [hit] is made of, whichever
  /// food of the line that is, or leaves the kind to the cook. Nobody knows
  /// what such a food holds instead, so "mjölk eller vegansk mjölk" is milk
  /// and proves nothing free.
  static bool leavesOpen(String line, IngredientData hit) {
    final folded = _fold(line);
    if (_isTheFreeOne(folded, hit)) return false;
    if (hit.properties.any({..._dairy, 'egg'}.contains) &&
        _anyKind.hasMatch(folded)) {
      return true;
    }
    return _claims.any(
      (claim) =>
          claim.$2.any(hit.properties.contains) && claim.$1.hasMatch(folded),
    );
  }

  /// The registry entry is itself the food the claim describes: "vegokorv" is
  /// a name of the vegetarian sausage, which the maker binds with egg.
  static bool _isTheFreeOne(String text, IngredientData hit) =>
      [hit.swedish, hit.english, ...hit.aliasesSv, ...hit.aliasesEn]
          .map(_fold)
          .any(
            (own) =>
                text.contains(own) &&
                _claims.any((claim) => claim.$1.hasMatch(own)),
          );

  /// Wider than [_claims], for a text nobody has matched to a food: any word
  /// that says something is left out, swapped, or up to the cook.
  static final _anyClaim = RegExp(
    r'\b(utan|fri(tt|a)?|ej|inte|icke|ingen|inga|inget|without|no|not|non|free|'
    r'valbar(t|a)?|optional|liknande|motsvarande|annan|annat|andra|'
    r't\.? ?ex|exempel(vis)?|e\.? ?g|efter smak|to taste)\b|'
    r'(fri|fritt|fria|free|less)\b|'
    r'laktos|lactose|vego|vegan|veget|vegg|vaxtba|plant|imitation|'
    r'ersattning|ersattare|alternativ|substitut',
  );

  /// Whether [text] says that its food is without something, plant-based,
  /// vegan, lactose-free or the cook's own choice, whichever food it names.
  static bool isSaidIn(String text) {
    final folded = _fold(text);
    return _anyClaim.hasMatch(folded) ||
        _anyKind.hasMatch(folded) ||
        _claims.any((claim) => claim.$1.hasMatch(folded));
  }

  static const _folds = {'å': 'a', 'ä': 'a', 'ö': 'o', 'é': 'e'};

  static String _fold(String text) =>
      text.toLowerCase().split('').map((c) => _folds[c] ?? c).join();
}
