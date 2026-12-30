import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/describing_words.dart';
import 'package:butlery/services/tagging/foods_beside.dart';
import 'package:butlery/services/tagging/words_before.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';

/// Whether a registry match accounts for the food a recipe line names.
///
/// A match that does not ("Kexchoklad" read as "kex", "Geisha choklad" as
/// "choklad") still says what the row CONTAINS, but nothing about what it is
/// free of, so its row counts as unknown (BUT-2483).
abstract final class MatchCertainty {
  /// Foods made of several others: the maker's recipe decides the allergens,
  /// so a word the app cannot read may name one the registry entry lacks.
  static const _composedGroups = {
    'grain/bread',
    'grain/pasta-bread',
    'grain/cereal',
    'other/baking',
    'other/dessert',
    'other/sweetener',
    'other/condiment',
    'other/prepared-meal',
    'protein/plant-based',
  };

  static const _inflections = {
    '', 'a', 'e', 'n', 'r', 's', 't', 'ar', 'er', 'or', 'en', 'et', 'na', //
    'an', 'ter', 'rna', 'erna', 'arna', 'orna',
  };

  /// Endings that name a part or form of the food before them, so the food
  /// is still all the row holds ("paprikapulver", "kycklinglever").
  static const _parts = {
    'pulver', 'pulv', 'karna', 'karnor', 'karn', 'fro', 'fron', 'skiva', //
    'skivor', 'skiv', 'vit', 'vita', 'vitor', 'gula', 'gulor', 'bit', 'bitar',
    'flingor', 'blad', 'kvist', 'kvistar', 'klyfta', 'klyftor', 'skal', 'rasp',
    'strimlor', 'remsor', 'tarning', 'tarningar', 'ringar', 'huvud', 'krona',
    'kronor', 'kron', 'korn', 'skott', 'stjalk', 'stjalkar', 'rot', 'mjol',
    'gryn', 'saft', 'juice', 'pure', 'file', 'fileer', 'filear', 'kott',
    'brost', 'lar', 'stek', 'fars', 'kotlett', 'kotletter', 'lagg', 'bog',
    'frukt',
    'frukter',
    'not',
    'notter',
    'lever',
    'hjarta',
    'fiol',
    'skinn',
    'ben',
  };

  /// Whether [word], in an English description after the food, names no food.
  static bool describesInEnglish(String word) =>
      DescribingWords.english.contains(word) ||
      DescribingWords.alsoEnglish.contains(word);

  /// Endings that only say what a row of that kind already is
  /// ("roquefort|ost", "tabasco|sås").
  static bool _saysItsKind(String rest, IngredientData hit) => switch (rest) {
    'ost' || 'osten' => hit.properties.contains('dairy'),
    'sas' || 'sasen' => hit.group == 'other/condiment',
    _ => false,
  };

  /// A brand in [GroceryBrands] whose own products are composed, so its name
  /// says more than who packed the food ("Marabou Oreo" holds milk).
  static const _composingBrands = {'marabou'};

  /// Null when [hit], found for [name], accounts for what the row names;
  /// otherwise a name for the row. [line] is the recipe
  /// line and [written] the part of it [name] was read from. [isFood] answers
  /// for a lower-case Swedish name.
  static String? unexplained({
    required String line,
    required String written,
    required String name,
    required IngredientData hit,
    required bool Function(String) isFood,
  }) {
    final cut = _wordCutTo(line, name, hit);
    if (cut != null) return cut;
    if (_openedAnotherFood(line, hit)) return name;
    final composed = _composedGroups.contains(hit.group);
    if (_words(written).any(_composingBrands.contains)) return name;
    final bare = _foldRedundantFree(_withoutBrand(written), hit);
    if (_onlyInTheTail(bare, hit) ||
        _splitDish(bare, hit) ||
        _isRisotto(line, hit) ||
        _isUnreadPig(bare, hit) ||
        _isCoated(line, hit) ||
        _isOnlyLastPart(line, hit) ||
        _isAnyMixture(bare, hit)) {
      return name;
    }
    final explained = _namesOf(hit).any(
      (n) => _covers(
        _words(n),
        bare,
        hit: hit,
        composed: composed,
        isFood: isFood,
      ),
    );
    if (explained) return null;
    // "köttfärs" for beef mince. A search term is looser than a name, so only
    // the whole of it counts, and never where the maker's recipe decides.
    final whole = _joined(bare);
    return !composed && hit.searchTerms.any((t) => _joined(t) == whole)
        ? null
        : name;
  }

  /// "Grekisk sallad" is a dish, unlike "färsk sallad".
  static final _kitchen = RegExp(r'^(?!farska?$|svenska?$).+ska?$');

  /// Whether [written] is a dish written in two words ("räk sallad", "räk-röra")
  /// that the registry does not have as one name: it holds more than either
  /// word, just as "räksallad" does.
  static bool _splitDish(String written, IngredientData hit) {
    final own = {
      for (final n in _namesOf(hit)) _joined(n),
    };
    for (final phrase in written.split(_break)) {
      final words = _words(phrase);
      for (var i = 1; i < words.length; i++) {
        final dish = _fold(words[i]);
        final before = _fold(words[i - 1]);
        if (!DescribingWords.dishHeads.any((d) => _same(dish, d)) ||
            (describes(words[i - 1]) && !_kitchen.hasMatch(before)) ||
            (_same(dish, 'sallad') &&
                DescribingWords.leaves.contains(before))) {
          continue;
        }
        final whole = '$before$dish';
        if (!own.any((n) => _same(n, whole))) return true;
      }
    }
    return false;
  }

  /// The registry has "risotto" as a name of rice. On a row that names no rice
  /// it is the dish, with cheese and stock in it.
  static bool _isRisotto(String line, IngredientData hit) {
    final words = _words(line).map(_fold);
    final own = _fold(hit.swedish.toLowerCase());
    return words.any((w) => w.startsWith('risotto') && w != 'risottoris') &&
        !own.contains('risotto') &&
        own.endsWith('ris') &&
        !words.any((w) => w.endsWith('ris') || w.endsWith('rice'));
  }

  /// Pig the registry has no name for, read as a food its name happens to hold:
  /// "pluma" as plum, "ibericogris" as "ris".
  static final _pig = RegExp(r'^(?:pluma|.*gris(?:en|ar|arna)?)$');

  static bool _isUnreadPig(String written, IngredientData hit) =>
      !hit.properties.contains('pork') && _words(written).any(_pig.hasMatch);

  /// English words for a crust or a filling, which hold more than the food
  /// they stand before. The registry has some of them as a name ("breaded
  /// fish").
  static const _coatings = {
    'breaded', 'battered', 'breadcrumbed', 'crumbed', 'coated', 'stuffed', //
  };

  /// English foods the registry lacks, found by their last part: "monterey
  /// jack" as the mushroom slippery jack, "gingersnaps" as the drink.
  static bool _isOnlyLastPart(String line, IngredientData hit) {
    final words = _words(line);
    return switch (hit.id) {
      'slippery-jack' => words.contains('jack') && !words.contains('slippery'),
      'snaps' || 'gin' => words.any((w) => w.startsWith('gingersnap')),
      _ => false,
    };
  }

  static bool _isCoated(String line, IngredientData hit) {
    final said = _words(line).where(_coatings.contains).toSet();
    return said.isNotEmpty &&
        !_namesOf(hit).any((n) => _words(n).any(said.contains));
  }

  /// Names of any mixture of their kind. The registry has them as one of its
  /// own ("kryddblandning" as berbere, "grill krydda" as pepparkakskrydda), or as a row that says nothing of what
  /// is in it ("currysås" as "sås").
  static final _anyMixture = RegExp(
    r'^(?:.*sas(?:er)?|sauces?|krydd(?:a|an|or|orna|mix|mixen|blandning|blandningen))$',
  );

  /// A marinade, or a filled food, that does not say of what. The registry has
  /// "marinad" as grill oil and "dumplings" without its filling.
  static final _anyFilling = RegExp(
    r'^(?:.*marinad(?:e|en)?|.*glaze|dumplings?|gyozas?|'
    r'varrull(?:e|ar|arna)?|pirog(?:er|erna)?)$',
  );

  /// Chilli oil by another name, read as chilli and maybe oil: it holds peanuts,
  /// sesame or soy with many makers.
  static final _crispChili = RegExp(
    r'(?:krispig|knaprig|crispy|crunchy)\w*\s+chil[il]|chil[il]i?\s*crisp',
    caseSensitive: false,
  );

  static bool _isAnyMixture(String written, IngredientData hit) {
    if (hit.id != 'chili-oil' && _crispChili.hasMatch(written)) return true;
    final words = _words(written).map(_fold).toList();
    if (words.any(_anyFilling.hasMatch)) return true;
    // "Kyckling med såsen", but not "citron, till såsen".
    if (words.length == 1 &&
        RegExp(r'sas(?:en|erna)$').hasMatch(words.single)) {
      return true;
    }
    return (hit.id == 'sas' ||
            hit.group == 'spice/blend' && !isOwnName(written, hit)) &&
        words.any(_anyMixture.hasMatch);
  }

  /// Whether [hit] was found in what follows the comma or parenthesis while the
  /// food before it is left unread: "pasta, cooked with cream" as cream, "soy
  /// sauce (low salt)" as salt.
  static bool _onlyInTheTail(String written, IngredientData hit) {
    final at = written.indexOf(RegExp('[,;(]'));
    if (at == -1) return false;
    final head = [
      for (final word in _words(written.substring(0, at)))
        if (!describes(word)) _fold(word),
    ];
    if (head.isEmpty) return false;
    final own = [
      for (final n in [
        hit.swedish,
        hit.english,
        ...hit.aliasesSv,
        ...hit.aliasesEn,
        ...hit.searchTerms,
      ])
        for (final word in _words(n)) _fold(word),
    ];
    return !head.any(
      (word) => own.any(
        (n) =>
            _same(word, n) ||
            (n.length > 2 && word.contains(n)) ||
            (word.length > 2 && n.contains(word)),
      ),
    );
  }

  static List<String> _namesOf(IngredientData hit) => [
    hit.swedish,
    hit.english,
    ...hit.aliasesSv,
    ...hit.aliasesEn,
  ];

  static String _joined(String text) => _words(text).map(_fold).join();

  /// Whether [hit] is the registry's own entry for [written].
  static bool isOwnName(String written, IngredientData hit) {
    final name = _joined(written);
    return _namesOf(hit).any(
      (n) => _same(_joined(n), name),
    );
  }

  /// The word of [line] the normalizer cut down to [name], when what it cut
  /// away was more than an ending or a part. Swedish puts the food last, so
  /// the rest is the food itself ("lingon|grova", "bacon|ost").
  static String? _wordCutTo(String line, String name, IngredientData hit) {
    final nameWords = _words(name);
    if (nameWords.isEmpty) return null;
    final head = _fold(nameWords.last);
    if (head.length < 3) return null;
    String? cut;
    for (final word in _words(line)) {
      final folded = _fold(word);
      if (_same(folded, head) || folded.endsWith(head)) return null;
      if (!folded.startsWith(head)) continue;
      final rest = folded.substring(head.length);
      if (_isPart(rest) ||
          _saysItsKind(rest, hit) ||
          FoodsBeside.isCookedIn(rest)) {
        return null;
      }
      // "emmentaler|ost": the row's own names already end in it.
      if ([hit.swedish, ...hit.aliasesSv].any(
        (n) => _fold(n.toLowerCase()).endsWith(rest),
      )) {
        return null;
      }
      cut ??= word;
    }
    return cut;
  }

  static const _linkWords = {
    'med', 'with', 'i', 'pa', 'in', 'on', 'till', 'for', 'to', //
    'utan', 'without', 'och', 'and', 'eller', 'or', 'samt',
  };

  /// Describing words come before the food in Swedish, so a bare word right
  /// after it makes another product of the two ("chili cheese"). Read from
  /// the line, because the saved name keeps only the first of them.
  static bool _openedAnotherFood(String line, IngredientData hit) {
    final own = {
      for (final n in _namesOf(hit))
        for (final word in _words(n))
          if (!describes(word)) _fold(word),
    };
    final ownPairs = {
      for (final n in _namesOf(hit))
        if (_words(n) case [final a, final b]) '${_fold(a)} ${_fold(b)}',
    };
    bool isOwn(String word) => own.any(
      (n) => _same(_fold(word), n) || (n.length > 3 && _fold(word).endsWith(n)),
    );
    for (final phrase in line.split(_break)) {
      final words = _words(_withoutBrand(phrase.trim()));
      for (var i = 0; i + 1 < words.length; i++) {
        if (isOwn(words[i]) &&
            !isOwn(words[i + 1]) &&
            // "Kebab krydda" is the kebab spice itself.
            !isOwnName('${words[i]} ${words[i + 1]}', hit)) {
          return !describes(words[i + 1]);
        }
        // "2 dl minus L (färsk) pasta": "l" describes alone, so check past an
        // exact two-word own name and any describing words after it, stopping
        // at a link word ("krossade tomater med basilika") (BUT-2760).
        if (ownPairs.contains('${_fold(words[i])} ${_fold(words[i + 1])}')) {
          for (var j = i + 2; j < words.length; j++) {
            if (_linkWords.contains(_fold(words[j]))) break;
            if (!isOwn(words[j]) && !describes(words[j])) return true;
          }
        }
      }
    }
    return false;
  }

  /// Whether a word of a registry name says which food it is. The registry has
  /// rows named with their packing or shape ("bruna bönor burk", "falukorv
  /// ring"), and that word alone would make "zhoug ur burken" the beans.
  static bool _tells(String word) =>
      !describes(word) && !_shapes.contains(_fold(word));

  static const _shapes = {'ring', 'tub', 'tube', 'tubes'};

  static const _coatingWords = {
    'griljerad',
    'griljerade',
    'griljerat',
    'glaserad',
    'glaserade',
    'glaserat',
    'glazed',
    'baked',
    'lindad',
    'lindade',
    'lindat',
    'panerad',
    'panerade',
    'panerat',
    'smorad',
    'smorade',
    'smorat',
    'ostad',
    'creamed',
    'floured',
    'crusted',
    'battered',
    'breaded',
    'buttered',
  };

  static bool _covers(
    List<String> name,
    String text, {
    required IngredientData hit,
    required bool composed,
    required bool Function(String) isFood,
  }) {
    if (name.isEmpty) return false;
    final telling = name.where(_tells).toList();
    final names = telling.isEmpty ? name : telling;
    final folded = [for (final n in names) _fold(n)];
    final joined = [for (final n in name) _fold(n)].join();
    final isSalad = folded.any((n) => _same(n, 'sallad') || _same(n, 'sallat'));
    var found = false;
    var unread = false;
    for (final phrase in text.split(_break)) {
      for (final word in _words(phrase)) {
        final reading = _read(
          word,
          folded,
          names,
          joined,
          composed,
          isFood,
          hit,
        );
        if (reading == null) return false;
        if (reading) {
          found = true;
        } else if (composed &&
            !describes(word) &&
            !_isFoodOrLinked(word, isFood)) {
          return false;
        } else if (!found &&
            !_isFoodOrLinked(word, isFood) &&
            !WordsBefore.describe(word, text) &&
            !(isSalad && DescribingWords.leaves.contains(_fold(word)))) {
          unread = true;
        }
      }
    }
    return found && !unread;
  }

  /// True when [word] is the matched food, false when it is something else,
  /// null when it shows that the match is not what the row names.
  static bool? _read(
    String word,
    List<String> folded,
    List<String> name,
    String joined,
    bool composed,
    bool Function(String) isFood,
    IngredientData hit,
  ) {
    final f = _fold(word);
    if (_same(f, joined) || folded.any((n) => _same(f, n))) return true;
    // "sallat" for "isbergssallat", "spätta" for "rödspätta". Compared with
    // its dots, so "likör" is not "nejlikor".
    if (!composed && word.length >= 4 && name.any((n) => n.endsWith(word))) {
      return true;
    }
    for (final n in folded) {
      if (n.length < 3) continue;
      final at = f.lastIndexOf(n);
      // A stem of one or two letters is no word ("randigt fl|äsk").
      if (at < 0 || at == 1 || at == 2) continue;
      final rest = f.substring(at + n.length);
      if (!_isPart(rest) && !_saysItsKind(rest, hit)) continue;
      if (at == 0) return true;
      // "julgriljerad" is not "griljerad" with a harmless prefix: what comes
      // before a coating word must be checked like any other word before food.
      if (_coatingWords.contains(n)) continue;
      // "räk|sallad" is a dish with more in it than the salad.
      if (DescribingWords.dishHeads.contains(n)) return null;
      final stem = word.substring(0, at);
      if (FoodsBeside.isLeftOut(stem, hit.properties)) return null;
      if (_overrunsAFood(stem, isFood)) return null;
      if (composed &&
          !_isFoodOrLinked(stem, isFood) &&
          !DescribingWords.kindStems.contains(_fold(stem)) &&
          !describes(stem)) {
        return null;
      }
      return true;
    }
    return false;
  }

  /// "lingong|rova": a food plus a stray letter or two before the match means
  /// the word was split in the wrong place.
  static bool _overrunsAFood(String stem, bool Function(String) isFood) {
    if (_isFoodOrLinked(stem, isFood)) return false;
    for (var over = 1; over <= 2; over++) {
      final end = stem.length - over;
      if (end < 4) return false;
      if (stem.substring(end) == 's') continue;
      if (isFood(stem.substring(0, end))) return true;
    }
    return false;
  }

  static bool _isFoodOrLinked(String word, bool Function(String) isFood) =>
      isFood(word) ||
      (word.length > 3 &&
          word.endsWith('s') &&
          isFood(word.substring(0, word.length - 1)));

  /// Whether [word] says how a food is, how much or for what, and is itself no
  /// food.
  static bool describes(String word) =>
      word.length < 2 ||
      DescribingWords.all.contains(_fold(word)) ||
      IngredientAlternatives.describesOnly(word);

  /// "polentagryn" for "polenta": the food with an ending or a part of it.
  static bool isFormOf(String word, String name) =>
      word.startsWith(name) && _isPart(_fold(word.substring(name.length)));

  static bool _isPart(String rest) =>
      _inflections.contains(rest) ||
      _parts.contains(rest) ||
      (rest.startsWith('s') && _parts.contains(rest.substring(1)));

  /// The same word give or take an ending, or cut short in the text
  /// ("avokad").
  static bool _same(String a, String b) {
    if (a.length == b.length) return a == b;
    final [short, long] = [a, b]..sort((x, y) => x.length.compareTo(y.length));
    if (long.startsWith(short) &&
        _inflections.contains(long.substring(short.length))) {
      return true;
    }
    if (a.length >= 5 && b.startsWith(a) && b.length - a.length <= 2) {
      return true;
    }
    if (short.length < 4 || !(short.endsWith('a') || short.endsWith('e'))) {
      return false;
    }
    final stem = short.substring(0, short.length - 1);
    return long.startsWith(stem) &&
        _inflections.contains(long.substring(stem.length));
  }

  static final _glutenFreeEn = RegExp(r'\bgluten[- ]?free\b');

  /// "gluten-free tamari": tamari is inherently gluten-free, so the redundant
  /// English modifier is treated like Swedish "glutenfri" (already in
  /// `DescribingWords.all`). Never folded on a food that carries gluten.
  static String _foldRedundantFree(String text, IngredientData hit) =>
      hit.properties.contains('contains-gluten')
      ? text
      : text.replaceAll(_glutenFreeEn, 'glutenfri');

  static final _trademark = RegExp('[®™©]');

  static String _withoutBrand(String written) {
    var text = _fold(written.toLowerCase());
    var original = written.toLowerCase();
    while (true) {
      final rest = GroceryBrands.strip(text);
      if (rest != null) {
        // The brand is at one end, and folding keeps every letter's place.
        final at = text.indexOf(rest);
        original = original.substring(at, at + rest.length);
        text = rest;
        continue;
      }
      // "Alpro® sojamjölk" / "Alpro-sojamjölk" keep the explicit plant base
      // while leaving "alpro® mjölk" / "alpro-mjölk" and "zorka® mjölk" intact.
      final cleaned = text.replaceAll(_trademark, '').replaceAll('-', ' ');
      if (cleaned != text) {
        final unbranded = GroceryBrands.strip(cleaned);
        if (unbranded != null) {
          final origClean = original.replaceAll(_trademark, '');
          if (origClean.length == cleaned.length) {
            final at = cleaned.indexOf(unbranded);
            original = origClean.substring(at, at + unbranded.length);
            text = unbranded;
            continue;
          }
        }
      }
      return original;
    }
  }

  static final _break = RegExp(r'[,;:()/+.–]');
  static final _word = RegExp('[a-zåäöéèêüñ]+');

  static List<String> _words(String text) => [
    for (final m in _word.allMatches(text.toLowerCase())) m[0]!,
  ];

  static const _folds = {
    'å': 'a', 'ä': 'a', 'ö': 'o', 'é': 'e', 'è': 'e', 'ê': 'e', 'ü': 'u', //
    'ñ': 'n',
  };

  static String _fold(String word) =>
      word.split('').map((c) => _folds[c] ?? c).join();
}
