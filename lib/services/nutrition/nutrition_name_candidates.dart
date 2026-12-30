import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/utils/text/ingredient_normalizer.dart';

/// The names a recipe line's food is looked up under in the nutrition table.
abstract final class NutritionNameCandidates {
  /// Names to look [name] up under, most specific first: as written, then
  /// normalised ("hackad gul lök" → "gul lök"), each also with leading words
  /// dropped ("färsk koriander" → "koriander").
  static List<String> of(String name) {
    // "musslor i vatten": the food is what comes before "i" or "på". The whole
    // name is still tried first as written, since "tonfisk i olja" and
    // "kikärtor på burk" have rows of their own.
    // "2 cloves of garlic": strip a leading English "of " left after the unit.
    final strippedName = name.replaceFirst(_leadingOf, '');
    final whole = NutritionKey.lookupKey(strippedName);
    final key = NutritionKey.lookupKey(
      strippedName.split(_liquidOrContainer).first,
    );
    if (key.isEmpty) return const [];
    // "valnötter, grovt hackade": after a comma or "(" the line usually
    // describes the food, so the part before it is tried too.
    final head = NutritionKey.lookupKey(
      strippedName
          .split(_description)
          .firstWhere((p) => p.trim().isNotEmpty, orElse: () => '')
          .split(_liquidOrContainer)
          .first,
    );
    // "Kesella kvarg 7%": a brand's fat figure ends the name, so the food
    // without it is tried too.
    final noPercent = NutritionKey.lookupKey(
      strippedName.replaceAll(_percent, ' ').split(_liquidOrContainer).first,
    );
    // "Arla Köket® Smetana": when nothing else is known, the food is the
    // word after the brand.
    final afterBrand = name.contains('®')
        ? NutritionKey.lookupKey(name.split('®').last).split(' ').first
        : '';
    // "Zeta Linguine Casa Di Luca": a brand in front of (or after) the food is
    // no part of its name.
    final noBrand = _withoutBrands(key);
    // "ytterfilé av ren": a cut named with its animal is that animal's meat.
    final animal = _cutOf.firstMatch(head)?.group(1);
    // "Arla Köket Lätt crème fraiche paprika & chili": a flavour after a
    // branded product's name must not make the line another food ("chili"),
    // so the product is tried with its last words dropped before any leading
    // word goes.
    final branded = noBrand != key || name.contains('®');
    final words = noBrand.split(' ');
    return [
      if (whole.isNotEmpty && whole != key) whole,
      key,
      if (noBrand.isNotEmpty && noBrand != key) noBrand,
      if (branded)
        for (var n = words.length - 1; n >= 2; n--)
          words.sublist(0, n).join(' '),
      ?animal,
      // "tortillabröd, majs" is the bread before the comma, not "majs", so
      // the head is tried whole before any name loses its leading words.
      // "fiskfilé, t.ex. gös" names the food after the comma.
      if (head.isNotEmpty && !_exampleAfter.hasMatch(name)) head,
      // "citron saft": a compound the recipe wrote apart.
      for (final words in [key.split(' ')])
        if (words.length == 2) words.join(),
      for (final candidate in {
        key,
        _normalized(key),
        head,
        _normalized(head),
        noPercent,
      })
        if (candidate.isNotEmpty)
          for (final words in [candidate.split(' ')])
            for (var i = 0; i < words.length; i++) ...[
              words.sublist(i).join(' '),
              ..._englishSingulars(words.sublist(i).join(' ')),
            ],
      if (afterBrand.isNotEmpty) afterBrand,
    ];
  }

  /// Simple English plural→singular candidates ("eggs" → "egg",
  /// "tomatoes" → "tomato", "berries" → "berry") tried after the exact form.
  static Iterable<String> _englishSingulars(String phrase) sync* {
    if (phrase.length < 4 || !phrase.endsWith('s') || phrase.endsWith('ss')) {
      return;
    }
    if (phrase.endsWith('ies') && phrase.length > 4) {
      yield '${phrase.substring(0, phrase.length - 3)}y';
    } else if (phrase.endsWith('oes') && phrase.length > 4) {
      yield phrase.substring(0, phrase.length - 2);
    } else if (phrase.endsWith('ves') && phrase.length > 4) {
      yield '${phrase.substring(0, phrase.length - 3)}f';
      yield phrase.substring(0, phrase.length - 1);
    } else {
      yield phrase.substring(0, phrase.length - 1);
    }
  }

  /// Table names a line of a food sold canned is looked up under first: a
  /// package unit ("2 förp kikärtor") or a name that starts with the can
  /// ("burk stora vita bönor", the unit lost to the name) is a can.
  static List<String> cannedRows(
    String name,
    bool package,
    Object? Function(String) lookup,
  ) {
    if (!package && !name.startsWith('burk ')) return const [];
    return [
      for (final base in of(name))
        if (lookup('$base på burk') != null) '$base på burk',
    ];
  }

  static String _withoutBrands(String key) {
    var padded = ' $key ';
    for (final brand in _brands) {
      padded = padded.replaceAll(' $brand ', ' ');
    }
    return padded.trim();
  }

  // Swedish brand names that stand in front of a food on a package. Only
  // names that are no food word themselves; a food that happens to be a brand
  // ("philadelphia") has its own alias instead.
  static final _brands = [
    for (final b in const [
      'santa maria',
      'casa di luca',
      'saltå kvarn',
      'arla köket',
      'zeta',
      'anamma',
      'kelda',
      'felix',
      'findus',
      'dafgård',
      'barilla',
      'kavli',
      'kronfågel',
      'lantmännen',
      'garant',
      'eldorado',
      'ica basic',
      'ica selection',
      'coop',
      'axfood',
      'oatly',
      'valio',
      'kesella',
      'heinz',
      'rio mare',
      'gooh',
    ])
      NutritionKey.lookupKey(b),
  ];

  static String _normalized(String key) => key.isEmpty
      ? ''
      : NutritionKey.lookupKey(IngredientNormalizer.normalize(key).normalized);

  static final _exampleAfter = RegExp(
    r'[,(]\s*(t\.?\s?ex\.?|till exempel|exempelvis|gärna|helst)(?=\s)',
    caseSensitive: false,
  );
  static final _cutOf = RegExp(
    r'(?:fil[eé]|färs|stek|kotlett|kotletter|lår|bog|sadel|bringa|kött)\s+av\s+([a-zåäö]+)',
  );
  static final _liquidOrContainer = RegExp(r'\s+(?:i|på)\s+');
  static final _leadingOf = RegExp(r'^\s*of\s+', caseSensitive: false);
  static final _description = RegExp(r'\s*[,(]');
  static final _percent = RegExp(r'\s+\d+(?:[.,]\d+)?\s*%');
}
