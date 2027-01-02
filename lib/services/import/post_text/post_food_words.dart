import 'dart:math' show max, min;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// Whether a line of a post names something to eat, in Swedish or English.
///
/// Used to decide that a line must NOT be thrown away, so a word that is
/// wrongly read as food costs a line of noise, and a food that is missed
/// could cost an allergen. The lists therefore lean towards too much.
abstract final class PostFoodWords {
  static final _word = RegExp(r'\p{L}+', unicode: true);
  static final _notText = RegExp(
    r'https?://\S+|www\.\S+|(?<![\wåäö])@[\w.]+',
    caseSensitive: false,
  );

  /// [line] without its links and account names.
  static String withoutLinks(String line) => line.replaceAll(_notText, ' ');

  static List<String> wordsOf(String line) => [
    for (final m in _word.allMatches(withoutLinks(line).toLowerCase()))
      m.group(0)!,
  ];

  /// The foods [line] names, one known by several words kept as one. Links
  /// and account names do not count.
  static List<String> foodsIn(String line) => [
    for (final found in foodsAt(wordsOf(line))) found.food,
  ];

  /// The foods among [words], each with the index of its first word.
  static List<({int at, String food})> foodsAt(List<String> words) {
    final found = <({int at, String food})>[];
    var i = 0;
    while (i < words.length) {
      final length = _nameLengthAt(words, i);
      if (length > 1) {
        found.add((at: i, food: words.sublist(i, i + length).join(' ')));
      } else if (isFood(words[i])) {
        found.add((at: i, food: words[i]));
      }
      i += length > 1 ? length : 1;
    }
    return found;
  }

  /// Known names of several words, as [wordsOf] splits a line: "dulce de
  /// leche", "o'boy". A name with a number in it ("12 månader") is left out,
  /// since its words alone name no food.
  static final _longNames = {
    for (final name in KnownIngredients.all)
      if (!name.contains(RegExp(r'\d')) && wordsOf(name).length > 1)
        wordsOf(name).join(' '),
  };
  static final _longest = _longNames.fold(
    0,
    (longest, name) => max(longest, ' '.allMatches(name).length + 1),
  );

  /// How many words the longest known name starting at [at] has, or 0.
  static int _nameLengthAt(List<String> words, int at) {
    for (var n = min(_longest, words.length - at); n > 1; n--) {
      if (_longNames.contains(words.sublist(at, at + n).join(' '))) return n;
    }
    return 0;
  }

  static bool namesFood(String line) => foodsIn(line).isNotEmpty;

  static bool isFood(String word) {
    if (word.length < 2 || _notFood.contains(word)) return false;
    if (KnownIngredients.all.contains(word) ||
        KnownIngredients.all.contains(
          SwedishPluralization.normalizeToSingular(word),
        )) {
      return true;
    }
    if (_short.contains(word)) return true;
    // A compound carries its food first or last ("cashewsås", "havregrädde").
    return allergenStems
        .followedBy(_stems)
        .any((s) => word.startsWith(s) || word.endsWith(s));
  }

  // Words of a post that the lists would read as food.
  static const _notFood = {
    'fråga', 'frågor', 'frågan', 'frågar', 'frågade', 'räkna', 'räknar', //
    'räkning', 'relax', 'post', 'posts', 'poster', 'posten', 'kost', 'kosten',
    'kostar', 'kostnad', 'kostnadsfritt', 'kostnadsfri', 'host', 'most',
    'almost', 'cost', 'costs', 'boost', 'creamer', 'butterfly', 'saucepan',
    'screamin', 'fishing', 'delight', 'delicious', 'and', 'andra', 'annan',
    'bara', 'mer', 'mera', 'mig', 'min', 'mina', 'mitt', 'på', 'för', 'med',
    'kod', 'koden', 'koder', 'code', 'codes', 'app', 'appen', 'is', 'as',
    'tag', 'tagga', 'bio', 'link', 'ingen', 'inga', 'annat', 'allt', 'alla',
    'glad', 'glada', 'smart', 'smarta', 'start', 'startar', 'oj',
  };

  static const _short = {
    'ägg', 'ägget', 'äggen', 'egg', 'eggs', 'ost', 'osten', 'cod', 'rye', //
    'oat', 'oats', 'soy', 'soya', 'nut', 'nuts', 'nöt', 'nötter', 'nötterna',
    'fil', 'råg', 'vin', 'öl', 'ris', 'rice', 'lax', 'laxen', 'ham', 'oil',
    'salt', 'beer', 'wine', 'corn', 'lime', 'miso', 'roe', 'kex', 'deg',
    'degen', 'tea', 'te', 'kli',
  };

  /// The stems of foods that may hold an allergen.
  static const allergenStems = [
    // Milk.
    'mjölk', 'grädd', 'smör', 'yoghurt', 'yogurt', 'kvarg', 'kesella', //
    'parmesan', 'mozzarella', 'halloumi', 'cheddar', 'ricotta', 'feta',
    'laktos', 'lactose', 'milk', 'butter', 'cream', 'cheese', 'whey', 'ghee',
    'keso', 'osten', 'ostar', 'mascarpone', 'crème', 'creme', 'dairy',
    'custard', 'choklad', 'chocolate', 'nutella',
    // Egg.
    'äggul', 'äggvit', 'äggröra', 'majonnäs', 'mayo', 'aioli',
    // Gluten.
    'mjöl', 'vete', 'gluten', 'havre', 'korngryn', 'rågmjöl', 'spelt',
    'dinkel', 'bulgur', 'couscous', 'bröd', 'pasta', 'nudl', 'noodle',
    'flour', 'wheat', 'barley', 'bread', 'panko', 'cracker', 'seitan',
    'tortilla', 'spaghetti', 'macaroni', 'makaron', 'lasagn', 'panerad',
    'breadcrumb', 'filodeg', 'smördeg', 'pastry', 'dough', 'malt',
    // Nuts, peanut, sesame, lupin.
    'nötter', 'nötssmör', 'jordnöt', 'hasselnöt', 'valnöt', 'cashew',
    'mandel', 'mandlar', 'pistage', 'pekan', 'peanut', 'walnut', 'hazelnut',
    'coconut', 'almond', 'pistachio', 'pecan', 'macadamia', 'praline',
    'marzipan', 'marsipan', 'nougat', 'satay', 'sesam', 'sesame', 'tahini',
    'hummus', 'lupin', 'pesto', 'allergen', 'allergi', 'allergy',
    // Fish, shellfish, molluscs.
    'fisk', 'torsk', 'sill', 'sardell', 'sardin', 'ansjovis', 'makrill',
    'tonfisk', 'räkor', 'räka', 'räkorna', 'kräft', 'skaldjur', 'skagen',
    'mussl',
    'krabb', 'hummer', 'ostron', 'bläckfisk', 'kaviar', 'löjrom', 'fish',
    'salmon', 'tuna', 'anchov', 'sardine', 'mackerel', 'shrimp', 'prawn',
    'crab', 'lobster', 'crayfish', 'mussel', 'clam', 'oyster', 'squid',
    'octopus', 'scallop', 'shellfish', 'surimi', 'blötdjur', 'mollus',
    'crustacean',
    // Soy, celery, mustard, sulphite.
    'soja', 'tofu', 'tempeh', 'edamame', 'tamari', 'teriyaki', 'hoisin',
    'gochujang', 'soybean', 'selleri', 'celery', 'celeriac', 'senap',
    'mustard', 'sulfit', 'sulphite', 'sulfite',
  ];

  /// The rest of the larder.
  static const _stems = [
    'sås', 'sauce', 'dressing', 'buljong', 'broth', 'stock', 'krydd', //
    'spice', 'socker', 'sugar', 'honung', 'honey', 'sirap', 'syrup',
    'olja', 'vinäger', 'vinegar', 'kyckling', 'chicken', 'kött', 'beef',
    'pork', 'bacon', 'skink', 'korv', 'sausage', 'färs', 'mince', 'lamm',
    'lamb', 'turkey', 'kalkon', 'potatis', 'potato', 'tomat', 'tomato',
    'lök', 'onion', 'garlic', 'morot', 'morötter', 'carrot', 'paprika',
    'pepper', 'peppar', 'chili', 'chilli', 'gurk', 'cucumber', 'spenat',
    'spinach', 'svamp', 'mushroom', 'broccoli', 'cabbage', 'lentil',
    'linser', 'bönor', 'beans', 'chickpea', 'kikärt', 'avocado', 'avokado',
    'citron', 'lemon', 'orange', 'apple', 'banan', 'jordgubb', 'strawberr',
    'blåbär', 'berries', 'vanilj', 'vanilla', 'kanel', 'cinnamon',
    'kardemumma', 'cardamom', 'ingefära', 'ginger', 'basil', 'koriander',
    'cilantro', 'persilj', 'parsley', 'jäst', 'yeast', 'gelatin', 'curry',
    'ketchup', 'sriracha', 'glasyr', 'icing', 'frosting',
  ];
}
