import 'dart:math' as math;

import 'package:butlery/constants/preparation_words.dart';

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
    text = _lettersSpelled(text.replaceAll(_minusL, 'laktosfri'))
        .replaceAllMapped(
          _withoutEnglish,
          (m) => '${_swedish[m[1]] ?? m[1]}fri',
        )
        .replaceAllMapped(_freeFrom, (m) => '${m[1]}fri')
        .replaceAllMapped(_without, (m) => '${m[1]}fri')
        .replaceAllMapped(_apart, (m) => '${m[1]}fri')
        .replaceAllMapped(_english, (m) {
          final of = m[1] ?? m[2]!;
          return '${_swedish[of] ?? of}fri';
        })
        .replaceAll(_plantBased, 'växtbaserad ')
        .replaceAllMapped(_negated, (m) => 'ej${m[1]}')
        .replaceAllMapped(_markAhead, (m) => '${m[1] ?? m[2] ?? m[3] ?? m[4]} ')
        .replaceAll(_beforeMark, ' ');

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

  /// BUT-2760: "grädde (L)" and "pasta, G" with the letter written out. A
  /// letter that states an amount, a size or what the food contains stays.
  static String _lettersSpelled(String text) => text
      .replaceAllMapped(_letterFree, (m) => _letterMarks[m[1]]!)
      .replaceAllMapped(
        _letterCode,
        (m) => _isLetterMark(m[1]!, m.input, m.start, m.end)
            ? [for (final c in m[1]!.split('')) _letterMarks[c]].join(' ')
            : m[1]!,
      );

  static bool _isLetterMark(String code, String text, int start, int end) {
    if (_notLetterCodes.contains(code) ||
        code.split('').toSet().length < code.length) {
      return false;
    }
    final before = text.substring(0, start);
    final after = text.substring(end);
    // Only the tail: the pattern is slow on a long name.
    if (_saysAmount.hasMatch(before.substring(math.max(0, start - 24))) ||
        _contains.hasMatch(before) ||
        _isSize.hasMatch(after)) {
      return false;
    }
    if ((code == 'l' || code == 'm') &&
        (_eggBefore.hasMatch(before) ||
            _onlyAmount.hasMatch(before) && _eggAhead.hasMatch(after))) {
      return false;
    }
    if (code != 'm') return true;
    // "m.m." is "med mera", "lax m skinn" is "med", "ost M riven" is a mark.
    if (_afterM.hasMatch(before)) return false;
    if (before.trim().isEmpty || _endsPart.hasMatch(after)) {
      return true;
    }
    final next = _nextWord.firstMatch(after)?[1];
    return next != null && PreparationWords.shouldRemove(next);
  }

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
    'df': 'mejerifri',
    'mf': 'mjölkfri',
    'ef': 'äggfri',
    'nf': 'nötfri',
    'vl': 'låglaktos',
    've': 'vegansk',
    'vgn': 'vegansk',
    // Vegan to some and vegetarian to others, so neither is assumed.
    'v': 'v',
    'vg': 'vg',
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

  // As Finland-Swedish recipes mark a food.
  static const _letterMarks = {
    'l': 'laktosfri',
    'g': 'glutenfri',
    'm': 'mjölkfri',
    'v': 'v',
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
    'lactose',
    'milk',
    'dairy',
    'egg',
    'eggs',
    'nut',
    'nuts',
    'peanut',
    'peanuts',
    'wheat',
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

  // Units, and codes [_markWords] reads whole.
  static const _notLetterCodes = {'ml', 'mg', 'vl', 'vg', 'v'};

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
    'soja|vete|råg|korn|sesam|senap|selleri|lupin|fisk|skaldjur)'
    '[ -](?:fritt|fria|fri)(?![a-zåäöéü])',
  );
  static const _englishFood =
      'lactose|gluten|dairy|milk|egg|peanut|nut|soy|wheat';
  static final _english = RegExp(
    '(?:([a-z]+)[ -]|(?<![a-zåäöéü])($_englishFood))free(?![a-zåäöéü])',
  );
  static final _withoutEnglish = RegExp(
    '(?<![a-zåäöéü])(?:non|no|without|free from|free of)[ -]?'
    '($_englishFood)s?(?![a-zåäöéü])',
  );
  static final _minusL = RegExp('(?<![a-zåäöéü])minus l(?![a-zåäöéü])');
  static final _negated = RegExp(
    '(?<![a-zåäöéü])(?:ej|inte|icke) ([a-zåäöéü]+(?:fritt|fria|fri))'
    '(?![a-zåäöéü])',
  );
  static final _plantBased = RegExp('(?<![a-zåäöéü])plant[ -]?based-?');

  // "glutenfri-pasta", "vegan,riven", "df-pasta" and "dfpasta": the mark is a
  // word of its own.
  static final _markAhead = RegExp(
    '(?<![a-zåäöéü0-9])(?:([a-zåäöéü]{2,}(?:fritt|fria|fri))-(?=[a-zåäöéü]{2})|'
    '([a-zåäöéü]{2,}(?:fritt|fria|fri|baserade|baserad|baserat)|'
    '${_markWords.keys.join('|')})[,;/&+.](?=[a-zåäöéü])|'
    '(lf|gf|df|mf|nf|vgn)-?(?=[a-zåäöéü]{3})|'
    '(vegan|vl|vg|ve|ef|v)-(?=[a-zåäöéü]{3}))',
  );
  // "pasta,glutenfri", "pasta/vegan" and "pasta-gf".
  static final _beforeMark = RegExp(
    '(?<=[a-zåäöéü])[,;/&+.-](?='
    '(?:[a-zåäöéü]{2,}(?:fritt|fria|fri|baserade|baserad|baserat)|'
    '${_markWords.keys.join('|')})(?![a-zà-öø-ÿ0-9_]))',
  );

  static final _letterFree = RegExp(
    '(?<![a-zåäöéü0-9])([lgm])[ -](?:fritt|fria|fri|free)(?![a-zåäöéü])',
  );
  static final _letterCode = RegExp(
    "(?<![a-zà-öø-ÿ0-9_'’])([lgmv]{1,4})(?![a-zà-öø-ÿ0-9_'’])",
  );
  // "1 l", "1 (l)", "5 g/l", "kr/l", "en halv l", "strl L" and "o.l.".
  static final _saysAmount = RegExp(
    '(?:[0-9½¼¾⅓⅔⅛⅜⅝⅞](?: ?[a-zåäö]{1,4}/)?|'
    '(?<![a-zåäöéü])(?:en|ett|två|tre|fyra|fem|halv|halvt|halva|hel|par|'
    'några|ca|cirka|kr|per|strl|stl|storlek|size)[.:/]?|'
    '(?<![a-zåäöéü])[eo][.]|'
    '(?:strl|stl|storlek|size)[.:]? ?(?:[sml](?: ?[/-] ?| eller ))+)'
    r'[ (\[-]*$',
  );
  static final _contains = RegExp(r'(?:innehåll|contains)[^()\[\]]*$');
  static final _endsPart = RegExp(
    r'^\.? *(?:$|[,;/&+)\](\[*}-]|och |and |[lgv](?![a-zåäöéü0-9]))',
  );
  static final _afterM = RegExp(r'(?<![a-zåäöéü])m\. ?$');
  static final _nextWord = RegExp('^ ([a-zåäöéü]+)');
  static final _isSize = RegExp('^-?(?:storlek|size)');
  // Sizes of egg: "ägg (L)", "ägg M/L, kokta" and "L-ägg".
  static final _eggBefore = RegExp(
    '^(?:[0-9]+ )?(?:st )?'
    '(?:(?:ekologiska|frigående|stora|svenska|färska) )*'
    '(?:ägg|äggen|äggul(?:a|or)|äggvit(?:a|or)|eggs?)'
    r'[ ,(\[]+(?:[sml](?: ?[/-] ?|, ?| eller ))*$',
  );
  static final _onlyAmount = RegExp(r'^(?:[0-9]+ )?(?:st )?$');
  static final _eggAhead = RegExp('^[ -]ägg(?![a-zåäöéü])');
}
