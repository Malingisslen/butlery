import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/constants/preparation_words.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/english_ingredient_names.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';

/// BUT-2630: an ingredient line's name and unit as the shop knows them, read
/// before the shopping list compares and shows them. Pure: no Firebase.
///
/// Kept out of [IngredientIdentity.nameKey], which the server mirrors.
/// Anything that can name another product ("laktosfri", "havre-",
/// "växtbaserat") is left in the name: an unmerged row costs a glance, a
/// wrongly merged one hides an allergen.
abstract final class ShoppingLineCleaner {
  static final _marks = RegExp('[®™©]');
  static final _whitespace = RegExp(r'\s+');
  // A full stop goes after a whole word only, so "m.m." keeps its own.
  static final _strayEnd = RegExp(
    r'(?:[\s,;:]|(?<=\p{L}{3})\.)+$',
    unicode: true,
  );
  // BUT-2744: what is left of "(500 g)" when the amount has been read. A
  // "(burk)" says how the food is sold, so it stays.
  static const _about = r'(?:(?:ca|cirka|about)\b\.?)?\s*';
  static const _measure =
      r'(?:kg|hg|g|gram|dl|cl|ml|l|msk|tsk|krm|st|oz|lbs?|cups?)';
  static final _emptyParenthesis = RegExp(
    // swedish-boundary-ok: "and", "ca", "cirka" and "about" end in ASCII letters
    '\\(\\s*$_about(?:and\\b\\s*)?$_measure?\\.?\\s*\\)',
    caseSensitive: false,
  );
  // "400 ml (about 1 and 2/3 cup) stock": the amount once more. After the
  // name, "(400 g)" says which tin to buy.
  static final _amountAgain = RegExp(
    '^\\(\\s*$_about[\\d½¼¾⅓⅔⅛.,/]+\\s*(?:and\\s+[\\d/]+\\s*)?'
    '$_measure\\.?\\s*\\)\\s*(?=\\S)',
    caseSensitive: false,
  );
  // "grädde (L)" and "sojasås (G)" can mean laktosfri and glutenfri. The row
  // parser writes names in lower case, so a "(g)" that an amount left after
  // the name is kept too: a row too many, never ordinary cream for "(L)", and
  // never lactose-free cream either (FreeFromMarks).
  static final _freeFromLetter = RegExp(r'\(\s*[LG]\s*\.?\s*\)');
  static final _anyCaseLetter = RegExp(r'\(\s*[lg]\s*\.?\s*\)');
  // "2 dl (L) mjölk": the amount has its unit, so the letter is no rest of it.
  static final _lettersAhead = RegExp(
    r'^((?:\(\s*[lg]\s*\.?\s*\)\s*)+)(\S.*)$',
    caseSensitive: false,
  );
  // "3 (L) tortillabröd" and "1 cup (L) mjölk": the parser lowercases name,
  // so check raw for uppercase "(L)"/"(G)" before the food.
  static final _capitalLetterAhead = RegExp(
    r'^[\d½¼¾⅓⅔⅛⅜⅝⅞.,/\s-]*(?:(?:[a-zåäö]+\.?\s+){0,2})?\(\s*[LG]\s*\.?\s*\)',
  );
  // "8 oz (g) mozzarella" does hold such a rest: a converted amount.
  static const _englishMeasures = {
    'cup',
    'oz',
    'fl oz',
    'lb',
    'tbsp',
    'tsp',
    'pint',
    'quart',
    'gallon',
  };
  static final _nameBefore = RegExp(r'\p{L}', unicode: true);
  static final _amountBefore = RegExp(r'[\d½¼¾⅓⅔⅛⅜⅝⅞]\s*$');
  static final _leftover = RegExp(
    r'^(?:(?:of|med)\s+(?!(?:eller|och|utan)\s)|(?:frp|förp)(?:\.\s*|\s+))+'
    r'(?=\S)',
    caseSensitive: false,
  );
  static final _pack = RegExp(r'\b(?:frp|förp)\b', caseSensitive: false);
  // Not the comma in "1,5%".
  static final _tail = RegExp(r'^(.+?)\s*,(?!\d)\s*(.+)$');

  // Written after the comma, these say which product to take off the shelf.
  static const _shelfWords = {
    'fryst',
    'frysta',
    'färsk',
    'färskt',
    'färska',
    'rå',
    'rått',
    'råa',
    'frozen',
    'fresh',
    'raw',
  };

  // "skalade och skurna i skivor": how to cut it, however it is sold.
  static final _cutInto = RegExp(
    r'(?<=^|[\s,])(?:fin|grov)?(?:skur(?:en|et|na)|dela(?:d|t|de))\s+i\s+'
    r'(?:(?:tunna|tjocka|små|stora|grova|mindre)\s+)?'
    r'(?:bitar|skivor|klyftor|tärningar|kuber|strimlor|stavar|ringar|'
    r'slantar|halvor)(?=$|[\s,])',
    caseSensitive: false,
  );

  // Neither set is in [PreparationWords], which the server's pantry key reads
  // (BUT-2639).
  static const _roomWarm = {'rumsvarm', 'rumsvarmt', 'rumsvarma'};
  static final _stateFirst = RegExp(
    r'^(?:rumsvarm[ta]?|medelstor[ta]?)\s+(.+)$',
    caseSensitive: false,
  );

  // "citron, finrivet skal" is bought as a lemon. Of any other food a part
  // may be sold on its own, so it stays in the name.
  static const _citrusParts = {'skal', 'skalet', 'zest', 'saft', 'saften'};
  static const _citrus = {
    'citron',
    'lime',
    'apelsin',
    'blodapelsin',
    'clementin',
    'mandarin',
    'grapefrukt',
  };
  static final _fromBrand = RegExp(
    r'^(.+?)\s+från\s+(.+)$',
    caseSensitive: false,
  );
  static final _origin = RegExp(
    r'^svensk[ta]?\s+(?!(?:och|eller)\s)(.+)$',
    caseSensitive: false,
  );

  // Swedish mustard is a kind of mustard, not mustard grown here.
  static const _namedSwedish = [
    'senap',
    'kaviar',
    'köttbull',
    'punsch',
    'pizza',
  ];

  // The [GroceryBrands] whose name says plant-based or lactose-free.
  static const _productBrands = ['alpro', 'valio'];

  static final _clove = RegExp(r'^vitlöksklyft(?:a|or)$');

  // [IngredientIdentity.nameKey] keeps "krossade" for the sake of tomatoes.
  // A crushed clove is still garlic.
  static const _saidOfCloves = {'krossad', 'krossade', 'och'};

  /// The spoons hold the same 15 and 5 ml, and a clove is a klyfta. Cups,
  /// pounds and ounces have no exact Swedish measure and stay as written.
  static const _englishUnits = {
    'tbsp': 'msk',
    'tsp': 'tsk',
    'clove': 'klyfta',
    'cloves': 'klyfta',
  };

  /// [unit] is canonical (`UnitDefinitions.canonical`), and so is the one
  /// returned. One returned unit always holds as much as one of [unit], so
  /// an amount carries over unchanged.
  static ({String name, String unit}) clean(
    String name, {
    String unit = '',
    bool hasAmount = true,
    String raw = '',
  }) {
    final hasCapitalAhead =
        raw.isNotEmpty && _capitalLetterAhead.hasMatch(raw.trim());
    final (name: whole, :inPacks) = _withoutLeftovers(
      hasAmount &&
              !hasCapitalAhead &&
              (unit.isEmpty || _englishMeasures.contains(unit))
          ? name
          : name.replaceFirstMapped(
              _lettersAhead,
              (m) => '${m[2]} ${m[1]!.trim()}',
            ),
    );
    final plain = _saysMoreThanTheKey(whole)
        ? whole
        : _withoutOrigin(
            _withoutBrandSource(_withoutPreparation(_withoutMarks(whole))),
          );
    final swedish = englishIngredientNames[plain.toLowerCase()] ?? plain;
    final isPiece = PantryUnitFactor.isCount(unit);
    // "1 frp tomater" is a pack, not one tomato.
    if (isPiece && inPacks) {
      return (name: swedish, unit: hasAmount ? 'förp' : unit);
    }
    if ((isPiece || unit == 'klyfta' || unit == 'clove' || unit == 'cloves') &&
        _isGarlicClove(swedish)) {
      return (name: 'vitlök', unit: hasAmount ? 'klyfta' : unit);
    }
    return (name: swedish, unit: _englishUnits[unit] ?? unit);
  }

  /// [name] without an empty parenthesis and the words an amount left in
  /// front of it: "of butter", "med stora räkor", "frp saffran".
  static ({String name, bool inPacks}) _withoutLeftovers(String name) {
    var rest = name
        .replaceFirst(_amountAgain, '')
        .replaceAllMapped(
          _emptyParenthesis,
          (m) =>
              _saysFreeFrom(m[0]!, m.input.substring(0, m.start)) ? m[0]! : ' ',
        );
    if (rest != name) rest = rest.replaceAll(_whitespace, ' ').trim();
    if (rest.isEmpty) return (name: name, inPacks: false);
    final leftover = _leftover.firstMatch(rest)?[0];
    if (leftover == null) return (name: rest, inPacks: false);
    return (
      name: rest.substring(leftover.length),
      inPacks: _pack.hasMatch(leftover),
    );
  }

  static bool _saysFreeFrom(String parenthesis, String before) =>
      _freeFromLetter.hasMatch(parenthesis) ||
      _anyCaseLetter.hasMatch(parenthesis) &&
          _nameBefore.hasMatch(before) &&
          !_amountBefore.hasMatch(before);

  /// [IngredientIdentity.nameKey] drops a parenthesis and a brand, so once
  /// the rest of such a name is cleaned, "mjölk (laktosfri) från Arla" and
  /// "yoghurt från Alpro" would share a key with ordinary milk and yoghurt.
  static bool _saysMoreThanTheKey(String name) {
    final lower = name.toLowerCase();
    return name.contains('(') || _productBrands.any(lower.contains);
  }

  static String _withoutMarks(String name) => name
      .replaceAll(_marks, '')
      .replaceAll(_whitespace, ' ')
      .replaceFirst(_strayEnd, '')
      .trim();

  /// "gul lök, skalad och hackad" is gul lök. The words after the comma go
  /// only when every one is about cutting, heating or size (or, on a citrus
  /// fruit, names its peel or juice), and
  /// [IngredientIdentity.nameKey] reads the same product without them, so
  /// "rökt", "torkad", "krossad" and "laktosfri" all stay.
  static String _withoutPreparation(String written) {
    final name = _stateFirst.firstMatch(written)?[1] ?? written;
    final match = _tail.firstMatch(name);
    if (match == null) return name;
    final product = match[1]!;
    final isCitrus = _citrus.contains(
      IngredientIdentity.nameKey(product).split(' ').last,
    );
    final said = [
      for (final word
          in match[2]!
              .toLowerCase()
              .replaceAll(_cutInto, ' ')
              .split(RegExp(r'[\s,]+')))
        if (word.isNotEmpty &&
            word != 'och' &&
            !_roomWarm.contains(word) &&
            !(isCitrus && _citrusParts.contains(word)))
          word,
    ];
    final onlyPreparation = said.every(
      (word) =>
          !_shelfWords.contains(word) &&
          (PreparationWords.isPreparationState(word) ||
              PreparationWords.isSizeDescriptor(word)),
    );
    if (!onlyPreparation) return name;
    return IngredientIdentity.nameKey('$product ${said.join(' ')}') ==
            IngredientIdentity.nameKey(product)
        ? product
        : name;
  }

  static String _withoutBrandSource(String name) {
    final match = _fromBrand.firstMatch(name);
    if (match == null) return name;
    // [GroceryBrands.strip] answers for a product with a brand, so it is
    // asked about a stand-in product.
    final source = SwedishCharacterNormalizer.normalize(
      match[2]!.toLowerCase(),
    );
    return GroceryBrands.strip('x $source') == 'x' ? match[1]! : name;
  }

  static String _withoutOrigin(String name) {
    final product = _origin.firstMatch(name)?[1];
    if (product == null) return name;
    final lower = product.toLowerCase();
    return _namedSwedish.any(lower.contains) ? name : product;
  }

  /// Whether [name] is cloves of garlic and nothing more, cut or sized in
  /// any way: "2 stora vitlöksklyftor, pressade".
  static bool _isGarlicClove(String name) {
    final words = name.toLowerCase().replaceAll(',', ' ').split(_whitespace);
    if (!words.any(_clove.hasMatch)) return false;
    final asGarlic = [
      for (final word in words)
        if (!_saidOfCloves.contains(word))
          _clove.hasMatch(word) ? 'vitlök' : word,
    ].join(' ');
    return IngredientIdentity.nameKey(asGarlic) ==
        IngredientIdentity.nameKey('vitlök');
  }
}
