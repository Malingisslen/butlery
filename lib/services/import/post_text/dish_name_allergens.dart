import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// The allergens a dish says it has by its name, "chokladbollar" and
/// "jordnötskaka", held against those of the rows (BUT-2742).
///
/// The two sides lean apart: a name that may hold an allergen counts as having
/// it, and a row has it only when it is that food and nothing else.
abstract final class DishNameAllergens {
  /// Whether [word] is a dish made of what the [read] rows list: "chokladbollar"
  /// over butter and cocoa. Each allergen in its name has to be in a row, and
  /// so has what it is made of, whole or in a compound ("falukorv"). A dish the registry has is never one, other
  /// than [_common]: "fiskbullar" does not say that there is milk in them.
  static bool addNothing(String word, Iterable<String> read) {
    if (!_common.hasMatch(word)) {
      final of = _dish.firstMatch(word)?.group(1);
      if (of == null || _knownDishes.any(stemOf(word).endsWith)) return false;
      if (!_allergens.any((a) => a.named.stringMatch(of) == of) &&
          !read.any(
            (r) => PostFoodWords.wordsOf(
              r,
            ).any((w) => w.startsWith(of) || of.length > 3 && w.endsWith(of)),
          )) {
        return false;
      }
    }
    return _allergens
        .where((a) => a.named.hasMatch(word))
        .every((a) => read.any((row) => _has(row, a.food)));
  }

  /// Whether [word] names a food with an allergen.
  static bool mayHoldOne(String word) =>
      _allergens.any((a) => a.named.hasMatch(word));

  /// [mayHoldOne] for a text with no row yet: a food of [_joinsOnly] is added
  /// to a list and opens none. A text with no rows reads as free of nothing,
  /// and one row makes it read as free of every food that was left out.
  static bool mayOpenList(String word) =>
      mayHoldOne(word.replaceAll(_joinsOnly, ''));

  static final _joinsOnly = _re(_dairy);

  /// Whether [word] names a food with an allergen that no row in [rows] has,
  /// so that leaving it out could let the recipe read as free from it. Aged
  /// cheese says nothing of lactose.
  static bool addsOne(String word, Iterable<String> rows) => _allergens.any(
    (a) =>
        a.named.hasMatch(word) &&
        !rows.any((row) => !_agedCheese.hasMatch(row) && _has(row, a.food)),
  );

  static final _agedCheese = _re('parmesan|prästost|västerbotten|pecorino');

  /// [word] without its ending, so that "räka", "räkor" and "räkorna" are one.
  /// "Nötter" is never the "nöt" of beef.
  static String stemOf(String word) {
    final stem = _ending.firstMatch(word)?.group(1) ?? word;
    if (stem.endsWith('mandl')) {
      return '${stem.substring(0, stem.length - 1)}el';
    }
    return stem.endsWith('nött') && stem != 'nött'
        ? stem.substring(0, stem.length - 1)
        : stem;
  }

  static bool _has(String row, RegExp food) =>
      !_isWithout.hasMatch(row) &&
      PostFoodWords.wordsOf(row).any(
        (w) =>
            food.hasMatch(w) ||
            food.hasMatch(SwedishPluralization.normalizeToSingular(w)),
      );

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _ending = _re(
    r'^(\p{L}{3,}?)(?:arna|orna|erna|ar|or|er|en|et|an|na|n|a)$',
  );

  /// Only endings that say nothing about what else is in it: not "gratäng",
  /// "soppa" or "sås".
  static final _dish = _re(
    r'^(\p{L}{3,}?)s?(?:boll|bull|biff|kak|rut|bar|bröd|paj|tårt|muffin|gryt|'
    r'gröt|wok|curry|stroganoff|pasta|spett)'
    r'(?:arna|orna|erna|ar|or|er|en|et|an|na|n|a|s)?$',
  );

  /// Dishes with a registry entry whose allergens [_allergens] has in full.
  static final _common = _re(
    r'^(?:(?:köttbull|pannbiff)(?:e?n|ar|arna)?|kladdkak(?:a|an|or|orna)|'
    r'pasta(?:n)?)$',
  );

  static final _knownDishes = {
    for (final name in KnownIngredients.all)
      if (!name.contains(' ') && _dish.hasMatch(name.toLowerCase()))
        stemOf(name.toLowerCase()),
  };

  /// "Vegansk ost", "havre grädde", "mjölkfri", "utan ägg".
  static final _isWithout = _re(
    r'vegansk|vegetabilisk|växtbaserad|\p{L}fri(?:a|tt)?(?!\p{L})|'
    r'(?<!\p{L})(?:utan|kokos|havre|ris|mandel|cashew|soja)\s',
  );

  static const _dairy =
      r'fra[iî]che|smetana|kesella|kefir|skyr|yogurt|^(?:lång)?fil$|'
      'brie|camembert|gorgonzola|burrata|paneer|chèvre|'
      // Not among the rows' own foods below: aged, they say nothing of lactose.
      'cheddar|gouda|gruyère|manchego|emmentaler|pecorino|västerbotten';

  static final _allergens = [
    for (final (named, food) in const [
      (
        'köttbull|pannbiff|kladdkak|mjölk|grädd|smör|ost|pesto|yoghurt|kvarg|keso|choklad|kola|fudge|mozz|parm|'
            'feta|halloumi|ricotta|mascarpone|tzatziki|milk|butter|cream|cheese|$_dairy',
        '(?:standard|lätt|mellan|kärn|fil)?mjölk|(?:visp|mat|lag)?grädde|'
            'gräddfil|smör|(?:feta|färsk|grädd|get|präst|hushålls)?ost|'
            'yogh?urt|kvarg|keso|parmesan|mozzarella|halloumi|ricotta|'
            '(?:cr[eèé]me)?fra[iî]che|smetana|kesella|kefir|skyr|(?:lång)?fil|'
            'brie|camembert|gorgonzola|burrata|paneer|chèvre|mascarpone|'
            'tzatziki',
      ),
      (
        'köttbull|pannbiff|kladdkak|ostpaj|ägg|majonnäs|mayo|aioli|omelett|maräng|egg',
        'ägg(?:et|en|ul(?:a|or)|vit(?:a|or))?|majonnäs',
      ),
      (
        'vete|mjöl(?!k)|råg|korn|havre|dinkel|bröd|deg|paj|pizz|tårt|kak(?!ao)|'
            'muffin|kex|köttbull|pannbiff|'
            'pasta|nud(?:el|l)|spag|makaron|lasagn|ravioli|gnocchi|bulgur|'
            'couscous|toast|smörgås|burgar|tortilla|panerad|'
            'baguett|ciabatt|croissant|sojasås|soy\\s*sauce|bread|noodle',
        'vetemjöl|rågmjöl|dinkelmjöl|grahamsmjöl|kornmjöl|ströbröd|pasta|'
            'spaghetti|tagliatelle|penne|linguine|fettuccine|makaroner|'
            'lasagneplattor|bulgur|couscous|havregryn|formfranska|'
            '(?:surdegs)?baguett(?:e|en|er|erna)?|'
            'ciabatt(?:a|an|or|orna|abröd)?|croissant(?:en|er|erna)?',
      ),
      (
        'fisk|lax|torsk|sej|kolja|sill|strömming|tonfisk|gös|makrill|'
            'ansjovis|sardell|sardin|röding|forell|'
            r'(?<!\p{L})(?:lax|havs|sjö|bäck|regnbågs)?öring|'
            r'(?<!\p{L})(?:glas|havs|konger|sötvattens|jul)?ål(?:en|ar|arna|s|'
            r'filé(?:er)?|soppa|gryta|kaka|spett|smörgås|macka)?(?!\p{L})|'
            'rödspätt|abborr|fish|salmon|tuna',
        '(?:lax|torsk|sej|kolja|sill|strömming|tonfisk|gös|makrill|ansjovis|'
            'sardell|röding|(?:regnbågs)?forell|'
            '(?:lax|havs|sjö|bäck|regnbågs)?öring|'
            '(?:glas|havs|konger|sötvattens)?ål)(?:filé(?:er)?|en|er|ar|arna)?|'
            'rödspätt(?:a|an|or|orna|afilé(?:er)?)|'
            '(?:havs)?abborr(?:e|en|ar|arna|filé(?:er)?)',
      ),
      (
        'räk|kräft|krabb|hummer|scampi|skaldjur|skagen|shrimp|prawn|crab',
        'räk(?:a|or|orna)|kräftstjärtar|kräftor|krabba|hummer|scampi|crab',
      ),
      (
        'muss(?:el|l)|ostron|bläckfisk|skaldjur|vongole|oyster',
        '(?:blå)?muss(?:la|lor)|ostron|bläckfisk(?:ar)?',
      ),
      ('jordnöt|satay|peanut', r'jordnöt(?:ter)?|jordnötssmör'),
      (
        '(?<!jord|kokos|muskot)nöt|mand(?:el|l)|cashew|pistag|pekan|pecan|'
            'noug|nutella|marsipan|pralin|pesto|frangipan|(?<!pea|coco)nut',
        '(?:hassel|val|cashew|pistage|pekan|para|pinje)nöt(?:ter)?|mandel|mandlar|'
            'mandelmjöl|mandelmassa|cashew',
      ),
      ('sesam|tahini|hummus|halva', 'sesamfrö(?:n)?|sesamolja|tahini'),
      (
        'soja|soya|soy|tofu|miso|edamame|tempeh|teriyaki|hoisin|tamari',
        'sojasås|soja|tofu|edamame|misopasta|tempeh',
      ),
      ('senap|dijon|mustard', '(?:dijon|grov)?senap'),
      ('selleri|celery', '(?:rot|blek|stjälk)?selleri'),
      ('lupin', 'lupinmjöl'),
    ])
      (named: _re(named), food: _re('^(?:$food)\$')),
  ];
}
