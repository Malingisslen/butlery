/// BUT-2631: the words in an ingredient name that say it is not the ordinary
/// product: "laktosfri", "glutenfritt", "växtbaserad", "Alpro", or "(havre)"
/// after "mjölk". Merging such a row with the ordinary one hides an allergen,
/// so in doubt a word counts as a mark: a row too many costs a glance.
///
/// Ported to `functions/src/family/pantry-identity.ts`; change both.
class FreeFromMarks {
  const FreeFromMarks._(this.words, this.marks);

  /// [name] is split into the words naming the product and the marks on it.
  /// A parenthesis says nothing else about which product it is, so the rest
  /// of it ("ca 2 st", "hackad") is dropped.
  factory FreeFromMarks.of(String name) {
    var text = name.toLowerCase().replaceAll(_whitespace, ' ').trim();
    text = text
        .replaceAllMapped(_freeFrom, (m) => '${m[1]}fri')
        .replaceAllMapped(_without, (m) => '${m[1]}fri')
        .replaceAllMapped(_apart, (m) => '${m[1]}fri')
        .replaceAllMapped(_english, (m) => '${_swedish[m[1]] ?? m[1]}fri')
        .replaceAll(_minusL, 'laktosfri')
        .replaceAll(_plantBased, 'växtbaserad')
        .replaceAllMapped(_negated, (m) => 'ej${m[1]}');

    final marks = <String>{};
    for (final match in _parenthetical.allMatches(text)) {
      final inside = match[0]!.split(_notLetters);
      for (final (i, word) in inside.indexed) {
        // "(till mandelmassan)" says what it is for, not what it is.
        final isPurpose = i > 0 && _purpose.contains(inside[i - 1]);
        final mark = _markOf(word);
        if (mark != null) {
          marks.add(mark);
        } else if (!isPurpose &&
            (_saysWhich.contains(word) || _plant.hasMatch(word))) {
          marks.add(word);
        }
      }
    }

    var words = <String>[];
    for (final word
        in text.replaceAll(_parenthetical, ' ').trim().split(_whitespace)) {
      if (word.isEmpty) continue;
      final mark = _markOf(word.replaceAll(_edges, ''));
      mark == null ? words.add(word) : marks.add(mark);
    }
    if (marks.isNotEmpty) {
      // "mjölk, laktosfri" leaves its comma behind.
      words = [
        for (final word in words)
          if (word.replaceAll(_edges, '').isNotEmpty)
            word.replaceAll(_trailing, ''),
      ];
    }
    // The brand says nothing the name does not already say.
    if (marks.contains('laktosfri')) marks.remove('valio');
    if (words.any(_plant.hasMatch)) marks.removeAll(_plantBrands);
    return FreeFromMarks._(words, marks.toList()..sort());
  }

  /// The lowercase words that are not marks.
  final List<String> words;

  /// Each mark once, in one form and in a fixed order.
  final List<String> marks;

  /// [marks] without the ones about how a piece is cut ("benfri"), which a
  /// recipe search must not take for another product.
  List<String> get contentMarks => [
    for (final mark in marks)
      if (!_cuts.contains(mark)) mark,
  ];

  static bool same(String a, String b) =>
      FreeFromMarks.of(a).marks.join(' ') ==
      FreeFromMarks.of(b).marks.join(' ');

  static String? _markOf(String word) {
    if (_anySort.contains(word)) return null;
    final free = _freeWord.firstMatch(word);
    if (free != null) return '${free[1]}fri';
    final based = _basedWord.firstMatch(word);
    if (based != null) {
      return based[1] == 'plant' ? 'växtbaserad' : '${based[1]}baserad';
    }
    return _markWords[word];
  }

  static const _markWords = {
    'vegan': 'vegansk',
    'vegansk': 'vegansk',
    'veganskt': 'vegansk',
    'veganska': 'vegansk',
    'vegetarisk': 'vegetarisk',
    'vegetariskt': 'vegetarisk',
    'vegetariska': 'vegetarisk',
    'vegetabilisk': 'vegetabilisk',
    'vegetabiliskt': 'vegetabilisk',
    'vegetabiliska': 'vegetabilisk',
    'vego': 'vego',
    'lf': 'laktosfri',
    'gf': 'glutenfri',
    'alpro': 'alpro',
    'valio': 'valio',
    'oatly': 'oatly',
    'planti': 'planti',
    'violife': 'violife',
    'naturli': 'naturli',
    'låglaktos': 'låglaktos',
    'laktosreducerad': 'laktosreducerad',
    'laktosreducerat': 'laktosreducerad',
    'laktosreducerade': 'laktosreducerad',
    'laktosbefriad': 'laktosfri',
    'laktosbefriat': 'laktosfri',
    'laktosbefriade': 'laktosfri',
  };

  static const _plantBrands = {
    'alpro',
    'oatly',
    'planti',
    'violife',
    'naturli',
  };

  static const _cuts = {'benfri', 'skinnfri', 'kärnfri', 'stenfri'};

  // "valfri" is any kind, not free from anything.
  static const _anySort = {'valfri', 'valfritt', 'valfria'};

  static const _purpose = {'till', 'för'};

  // Inside a parenthesis only: elsewhere these stay in the name as they are.
  static const _saysWhich = {
    'gluten',
    'laktos',
    'mjölk',
    'mjölkprotein',
    'mejeri',
    'ägg',
    'nöt',
    'nötter',
    'jordnöt',
    'jordnötter',
    'hasselnötter',
    'valnötter',
    'vete',
    'råg',
    'korn',
    'sesam',
    'fisk',
    'skaldjur',
    'selleri',
    'senap',
    'lupin',
    'quorn',
    'tofu',
    'soy',
    'oat',
    'almond',
    'coconut',
  };

  static const _swedish = {
    'lactose': 'laktos',
    'dairy': 'mejeri',
    'milk': 'mjölk',
    'egg': 'ägg',
    'nut': 'nöt',
    'soy': 'soja',
    'sugar': 'socker',
  };

  // Dart's \b and \w do not know å, ä and ö.
  static final _whitespace = RegExp(r'\s+');
  static final _parenthetical = RegExp(r'\([^)]*\)');
  static final _notLetters = RegExp('[^a-zåäöéü]+');
  static final _edges = RegExp(r'^[^a-zåäöéü0-9]+|[^a-zåäöéü0-9]+$');
  static final _trailing = RegExp(r'[,;:]+$');
  static final _freeWord = RegExp(r'^([a-zåäöéü]{2,}?)-?(?:fritt|fria|fri)$');
  static final _basedWord = RegExp(
    r'^([a-zåäöéü]{2,}?)-?(?:baserade|baserad|baserat)$',
  );
  static final _plant = RegExp(
    r'^(?:soja|havre|mandel|kokos|cashew|hampa|vego|växt|ärt(?!stor)|'
    r'ris(?:$|dryck|mjöl|grädd|yoghurt|nudl|pasta))',
  );
  static final _freeFrom = RegExp(
    '(?<![a-zåäöéü])(?:fritt|fria|fri) från ([a-zåäöéü]+)',
  );
  static final _without = RegExp(
    '(?<![a-zåäöéü])utan (gluten|laktos|mjölkprotein|mjölk|mejeriprodukter|'
    'mejeri|ägg|jordnötter|nötter|mandel|soja|vete|sesam|fisk|skaldjur)'
    '(?![a-zåäöéü])',
  );
  static final _apart = RegExp(
    '(?<![a-zåäöéü])(gluten|laktos|mjölkprotein|mjölk|mejeri|ägg|jordnöt|nöt|'
    'soja|vete)[ -](?:fritt|fria|fri)(?![a-zåäöéü])',
  );
  static final _english = RegExp('([a-z]+)[ -]free(?![a-zåäöéü])');
  static final _minusL = RegExp('(?<![a-zåäöéü])minus l(?![a-zåäöéü])');
  static final _negated = RegExp(
    '(?<![a-zåäöéü])(?:ej|inte|icke) ([a-zåäöéü]+(?:fritt|fria|fri))'
    '(?![a-zåäöéü])',
  );
  static final _plantBased = RegExp('(?<![a-zåäöéü])plant[ -]?based');
}
