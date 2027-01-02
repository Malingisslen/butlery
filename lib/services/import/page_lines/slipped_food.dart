import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/page_lines/bread_words.dart';
import 'package:butlery/services/import/page_lines/counted_step_text.dart';
import 'package:butlery/services/import/page_lines/ordinary_step_words.dart';
import 'package:butlery/services/import/page_lines/unlisted_step_foods.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/utils/text/likely_slip.dart';
import 'package:butlery/utils/text/one_slip.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// A food that may hold an allergen and stands in a step as the food lists do
/// not know it: misspelled ("riven mozarellaost", "räkro") or in a form they
/// lack ("strömmingen", "haddock"). Nothing else would see that the rows lack
/// it (BUT-2844).
///
/// A guess only ever takes a "free from" away. A word of its own in Swedish or
/// English is never a slip ([ordinaryStepWords]), nor is a registry name.
abstract final class SlippedFood {
  /// Such words of [text], each with the foods it may be meant as.
  /// The tagger is asked what those hold, and the rows for which are listed.
  /// The [dish] itself is made of the rows.
  static Iterable<({String word, Set<String> meant})> namedIn(
    String text, {
    String dish = '',
  }) sync* {
    final unlisted = <String, Set<String>>{};
    for (final (:word, :food) in UnlistedStepFoods.namedIn(
      text,
      dish: dish,
    )) {
      (unlisted[word] ??= {}).add(food);
    }
    for (final MapEntry(key: word, value: meant) in unlisted.entries) {
      yield (word: word, meant: meant);
    }
    final words = PostFoodWords.wordsOf(text);
    // A name of several words is known as a whole ("crème fraiche").
    final known = {
      for (final (:at, :food) in PostFoodWords.foodsAt(words))
        if (food.contains(' '))
          for (var i = 0; i < food.split(' ').length; i++) at + i,
    };
    final seen = {
      for (final word in unlisted.keys) ...PostFoodWords.wordsOf(word),
    };
    for (final (i, word) in words.indexed) {
      if (known.contains(i) || !seen.add(word)) continue;
      // "Tunnbrödet", "pitta": weighed against the rows' bread there.
      if (BreadWords.isBread(word)) continue;
      var meant = meantBy(word);
      if (meant.isEmpty && !isWrittenIn(dish, word)) meant = _firstOf(word);
      if (meant.isNotEmpty) yield (word: word, meant: meant);
    }
  }

  /// Whether [texts] name [food] outside tips and optional additions once
  /// [word] is written as it, or as a fish when the tips do not know it.
  static bool countsAs(
    String food,
    String word,
    List<String> texts,
    String shownTitle,
  ) {
    final shown = PostFoodWords.isFood(food) ? food : 'surströmming';
    final written = RegExp(
      '(?<!\\p{L})${RegExp.escape(word)}(?!\\p{L})',
      caseSensitive: false,
      unicode: true,
    );
    if (!texts.any(written.hasMatch)) return true;
    return CountedStepText.of(
      [
        for (final text in texts) text.replaceAll(written, shown),
      ],
      title: shownTitle.replaceAll(written, shown),
    ).any((text) => text.toLowerCase().contains(shown));
  }

  /// Whether [row] has [word], one that [namedIn] gave.
  static bool isWrittenIn(String row, String word) {
    final has = PostFoodWords.wordsOf(row);
    return PostFoodWords.wordsOf(
      word,
    ).every((part) => has.any((w) => ReadingCover.isSameWord(w, part)));
  }

  /// The foods [word] is nearest to, or none when it is no
  /// slip and the lists know it.
  static Set<String> meantBy(String word) {
    if (word.length < 2 || ordinaryStepWords.contains(word)) return const {};
    // "Strömmingen", "haddock", "majonäsen": spelled as it should be, but the
    // food lists or the patterns do not know the form.
    if (_forms[word] case final name?
        when !PostFoodWords.isFood(word) ||
            name != word && !DishNameAllergens.mayHoldOne(word)) {
      return {name};
    }
    if (_isName(word)) return const {};
    final whole = _near(word);
    if (whole.isNotEmpty) return whole;
    // "Mozarellaost", "sojjasås": the slip is in the first of two foods.
    for (var at = word.length - 2; at >= _shortestPart; at--) {
      final first = word.substring(0, at);
      if (!_heads.contains(word.substring(at)) || _isOrdinary(first)) continue;
      final near = _near(first);
      if (near.isNotEmpty) return near;
    }
    return const {};
  }

  /// The food a compound no list knows is made of: "ostbitarna", "räkdip".
  static Set<String> _firstOf(String word) {
    if (_isOrdinary(word) || PostFoodWords.isFood(word)) return const {};
    for (var at = word.length - 3; at > 1; at--) {
      if (!_madeOf.contains(word.substring(at))) continue;
      final first = word.substring(0, at);
      if (_clipped[first] case final food?) return {food};
      final food = first.endsWith('s') ? first.substring(0, at - 1) : first;
      if (names.contains(food)) return {food};
    }
    return const {};
  }

  /// "Nöt" is left out: "nötgryta" is beef.
  static const _clipped = {
    'räk': 'räkor', 'krabb': 'krabba', 'kräft': 'kräftor', //
    'mussel': 'musslor', 'skaldjurs': 'skaldjur', 'nudel': 'nudlar',
  };

  static final _madeOf = {
    ..._heads,
    for (final head in const [
      'sallad', 'röra', 'gryta', 'bit', 'smula', 'dip', 'dipp', 'fyllning', //
      'strössel', 'flinga', 'dressing', 'gratäng', 'soppa', 'mousse', 'kub',
      'tärning', 'skiva', 'strimla', 'remsa', 'botten', 'smet', 'paté',
      'marinad', 'majonnäs', 'chips', 'kaka', 'spett', 'biff', 'färs',
    ])
      ..._formsOf(head),
  };

  static const _shortestPart = 4;

  /// What a compound is that says its food first.
  static const _heads = {
    'ost', 'osten', 'sås', 'såsen', 'frö', 'frön', 'fröna', 'smör', 'smöret', //
    'olja', 'oljan', 'mjöl', 'mjölet', 'nötter', 'nötterna', 'grädde',
    'grädden', 'röra', 'röran', 'kött', 'köttet', 'filé', 'filéer', 'filéerna',
    'bitar', 'bitarna', 'stjärtar', 'stjärtarna', 'pasta', 'pastan', 'kräm',
    'krämen', 'kross', 'krosset', 'massa', 'massan', 'bröd', 'brödet',
    'plattor', 'plattorna', 'buljong', 'buljongen', 'spån', 'flarn',
  };

  static bool _isOrdinary(String word) =>
      ordinaryStepWords.contains(word) || _isName(word);

  static bool _isName(String word) =>
      _forms.containsKey(word) ||
      KnownIngredients.all.contains(word) ||
      KnownIngredients.all.contains(
        SwedishPluralization.normalizeToSingular(word),
      ) ||
      _isFormOfAnother(word);

  /// "Lammfilén": a right form of a food that is not in [names].
  static bool _isFormOfAnother(String word) {
    final stem = _ending.firstMatch(word)?.group(1);
    return stem != null &&
        !names.contains(stem) &&
        KnownIngredients.all.contains(stem);
  }

  /// The closest names only: "mjökl" has the letters of "mjölk", though "mjöl"
  /// is as near.
  static Set<String> _near(String word) {
    final found = <int, Set<String>>{};
    for (final said in <String>{word, ?_ending.firstMatch(word)?.group(1)}) {
      final sound = _soundOf(said);
      for (final key in _keysOf(sound)) {
        for (final (:name, :form, sound: known) in [...?_names[key]]) {
          // An ending is taken off once, from the word or from the name.
          if (said != word && form != name) continue;
          final away = _distance(
            said,
            sound,
            form,
            known,
            isShort: name.length < 4,
          );
          if (away != null) (found[away] ??= {}).add(name);
        }
      }
    }
    return found[0] ?? found[1] ?? found[2] ?? found[3] ?? const {};
  }

  /// How far [word] is from [name], 0 the nearest, or null when it is none.
  static int? _distance(
    String word,
    String sound,
    String name,
    String known, {
    required bool isShort,
  }) {
    if (word == name || (sound.length - known.length).abs() > 2) return null;
    if (sound == known) return 0;
    if (name.length < 4) return null;
    final isSwap = isSwappedSlip(word, name);
    // One letter from "vin" or "ägg" lies half the language.
    if (isShort) return isSwap && isOneSlip(word, name) ? 1 : null;
    if (name.length == 4) {
      return isLikelySlip(word, name) ? (isSwap ? 1 : 2) : null;
    }
    if (isOneSlip(word, name)) return isSwap ? 1 : 2;
    if (known.length < 6) return null;
    if (isOneSlip(sound, known)) return 2;
    // "Marscapone": a letter that strayed.
    return known.length > 7 && isSwap && word[0] == name[0] ? 3 : null;
  }

  /// [word] with its dots off and its doubled letters single, which is where
  /// most misspellings are: "ragmjol", "sennap".
  static String _soundOf(String word) => word
      .split('')
      .map((l) => _plain[l] ?? l)
      .join()
      .replaceAllMapped(_doubled, (m) => m[1]!);

  static const _plain = {
    'å': 'a', 'ä': 'a', 'ö': 'o', 'é': 'e', 'è': 'e', 'ê': 'e', 'ü': 'u', //
    'ñ': 'n', 'î': 'i',
  };
  static final _doubled = RegExp(r'(.)\1+');

  static final _ending = RegExp(
    r'^(.{4,}?)(?:arna|orna|erna|ena|en|et|na|n|t|s)$',
  );

  static final _oneWord = RegExp(r'^[a-zåäöéèêüñî]{3,}$');

  /// Where a name is looked up, so that a word is not held against all of
  /// them: one slip leaves the two first letters, the two last, or which
  /// letters there are.
  static Iterable<String> _keysOf(String sound) => sound.length < 2
      ? const []
      : [
          '${sound.substring(0, 2)}-',
          '-${sound.substring(sound.length - 2)}',
          (sound.split('')..sort()).join(),
        ];

  /// The one-word foods that may hold an allergen with their usual forms, by
  /// [_keysOf]. The groups lean towards too much: the tagger is asked about
  /// each.
  static final _names = () {
    final byKey = <String, List<({String name, String form, String sound})>>{};
    for (final name in names) {
      for (final form in _formsOf(name)) {
        final sound = _soundOf(form);
        for (final key in _keysOf(sound)) {
          (byKey[key] ??= []).add((name: name, form: form, sound: sound));
        }
      }
    }
    return byKey;
  }();

  /// Foods with names so near other words that only the right spelling counts.
  static const _onlyRight = {'kolja', 'gös', 'sej', 'sik'};

  static final _forms = {
    for (final name in names.followedBy(_onlyRight))
      for (final form in _formsOf(name)) form: name,
  };

  /// The names a slip is looked for in.
  static final names = {
    for (final name in {
      ...KnownIngredients.dairy,
      ...KnownIngredients.seafood,
      ...KnownIngredients.eggs,
      ...KnownIngredients.nutsAndSeeds,
      ...KnownIngredients.grains,
      ...KnownIngredients.bread,
      ...KnownIngredients.condiments,
      ...KnownIngredients.beverages,
      ...KnownIngredients.all.where(DishNameAllergens.mayHoldOne),
      ...PostFoodWords.allergenStems,
      ..._more,
    })
      if (_oneWord.hasMatch(name.toLowerCase()) &&
          !_rare.contains(name.toLowerCase()) &&
          (name.length > 5 || _everyday.contains(name.toLowerCase())))
        name.toLowerCase(),
  };

  /// Longer names that no step means and that lie near many words.
  static const _rare = {
    'smaksättare',
    'andägg', 'ankägg', 'bubbel', 'burägg', 'silllag', 'porter', 'marron', //
    'skagen', 'drömmar', 'fiskås', 'kalmar', 'kipper', 'shells', 'spansk',
    'langres', 'langust', 'kalles', 'plättar', 'grouper', 'småkex', 'limppa',
    'alpost', 'dorade', 'snapper', 'gifflar', 'halvah', 'grappa', 'brandy',
    'röding', 'mollus',
  };

  /// The names of five letters or fewer a slip is looked for in. Beside the
  /// rest, rare fishes and pieces of names, lies half the language.
  static const _everyday = {
    'mjölk', 'smör', 'ost', 'fil', 'kvarg', 'keso', 'feta', 'kefir', 'skyr', //
    'brie', 'ghee', 'gouda', 'crème', 'creme', 'ägg', 'aioli', 'mayo', 'vete',
    'mjöl', 'råg', 'korn', 'havre', 'bröd', 'pasta', 'penne', 'pizza', 'nudel',
    'kex', 'pita', 'panko', 'spelt', 'ramen', 'udon', 'fisk', 'lax', 'torsk',
    'sill', 'räka', 'räkor', 'pekan', 'soja', 'tofu', 'miso', 'sesam',
    'tahin', 'senap', 'lupin', 'pesto', 'vin', 'milk', 'cream', 'egg', 'eggs',
    'wheat', 'flour', 'bread', 'oats', 'rye', 'cod', 'tuna', 'trout', 'fish',
    'crab', 'prawn', 'clam', 'squid', 'nuts', 'soy', 'soya', 'wine', 'pecan',
  };

  /// What the registry has only in Swedish, and foods no pattern names.
  static const _more = {
    'vitvin', 'rödvin', 'wine', 'hollandaise',
    'cod', 'egg', 'eggs', 'nuts', 'soy', 'soya', 'haddock', 'herring', //
    'trout', 'halibut', 'anchovy', 'scallops', 'langoustine', 'yoghurt',
    'buttermilk', 'semolina', 'oats', 'hazelnut', 'cashews', 'walnuts',
    'almonds', 'pecans', 'pistachios', 'breadcrumbs', 'lasagna',
    'mayonnaise', 'parmesan', 'soybeans',
  };

  /// [name] and how a step says it: "räkan", "räkorna", "mandlarna".
  static Iterable<String> _formsOf(String name) => {
    name,
    '${name}s',
    if (name.length == 3) ...['${name}en', '${name}et'],
    if (name.length > 3) ...[
      if (name.endsWith('a')) ...[
        '${name}n',
        for (final end in const ['or', 'orna'])
          '${name.substring(0, name.length - 1)}$end',
      ] else if (name.endsWith('el')) ...[
        '${name}n',
        for (final end in const ['lar', 'larna'])
          '${name.substring(0, name.length - 2)}$end',
      ] else ...[
        for (final end in const ['en', 'et', 'n', 't', 'na', 'ar', 'arna'])
          '$name$end',
      ],
    ],
  };
}
