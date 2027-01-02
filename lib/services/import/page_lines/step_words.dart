import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/page_lines/bread_words.dart';
import 'package:butlery/services/import/page_lines/served_dishes.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// A part of a text, from [start] up to [end].
typedef Section = ({int start, int end});

/// A food in a step's list, with the words that tell what it is like.
class StepItem {
  const StepItem(
    this.start,
    this.end, {
    required this.isKnown,
    required this.isMeasured,
    required this.endsOnFood,
    required this.isDish,
  });

  final int start;
  final int end;

  /// "The walnuts", "osten": one the recipe has already spoken of.
  final bool isKnown;
  final bool isMeasured;
  final bool endsOnFood;

  /// "Soppan", "sås": what a step puts a food on or in, and no food it puts.
  final bool isDish;
}

/// How a step lists foods. A list goes on only over foods and words that
/// describe them, so that a word this does not know ends it (BUT-2821).
abstract final class StepWords {
  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _sentenceEnd = _re(
    r'[!?;\n]|(?<!(?<!\p{L})(?:t|ex|ca|ev|el|resp|bl))\.(?=\s|$|\p{Lu})',
  );

  static List<Section> sentencesOf(String text) {
    final found = <Section>[];
    var from = 0;
    for (final m in _sentenceEnd.allMatches(text)) {
      found.add((start: from, end: m.start));
      from = m.end;
    }
    return [
      for (final s in [...found, (start: from, end: text.length)])
        if (text.substring(s.start, s.end).trim().isNotEmpty) s,
    ];
  }

  static final _token = _re(
    r'\p{L}+-\p{L}+ed(?!\p{L})|\p{L}+|[\d½¼¾⅓⅔⅛]+(?:[.,/–-]\d+)*|[^\s\p{L}]',
  );
  static final _isSeparator = _re(
    r'^(?:[,/&+()]|och|samt|eller|plus|and|or|med|with)$',
  );
  static final _isQuiet = _re(
    r'''^(?:[.'’´`®™"”“\u200D\uFE0F-]|\p{Extended_Pictographic}|\p{Emoji_Modifier})$''',
  );
  static final _number = RegExp(r'^[\d½¼¾⅓⅔⅛]');

  /// The foods listed in [s] from [from], and where the list ends: at the end
  /// of [s], or where an item that is no plain food starts. [isStrict] when a
  /// word without a food ends it too: "rikligt med nötter" is about how much.
  static ({List<StepItem> items, int end}) listIn(
    String s,
    int from, {
    bool isStrict = false,
  }) {
    final items = <StepItem>[];
    var words = <RegExpMatch>[];
    var end = from;
    for (final t in [..._token.allMatches(s, from), null]) {
      if (t != null && !_isSeparator.hasMatch(t[0]!)) {
        words.add(t);
        continue;
      }
      if (words.isNotEmpty) {
        final item = _itemOf(words);
        if (item == null || isStrict && !item.hasFood) {
          return (items: items, end: words.first.start);
        }
        if (item.hasFood) items.add(item.item);
        words = [];
      }
      end = t?.end ?? s.length;
    }
    return (items: items, end: end);
  }

  static ({StepItem item, bool hasFood})? _itemOf(List<RegExpMatch> tokens) {
    // "Tomat- och löksalladen" is one food, and the recipe's own.
    if (tokens.last[0] == '-') return null;
    var said = [
      for (final t in tokens)
        if (!_isQuiet.hasMatch(t[0]!)) t,
    ];
    if (said.isEmpty) return null;
    var words = [for (final t in said) t[0]!.toLowerCase()];
    if (_ending.firstMatch(words.join(' '))?[0] case final ending?) {
      final left = words.length - ending.trim().split(' ').length;
      if (left == 0) return null;
      said = said.sublist(0, left);
      words = words.sublist(0, left);
    }
    if (_alsoVerbs.contains(words.first)) return null;
    final inFood = <int>{};
    var isKnown =
        _the.hasMatch(words.first) &&
        !(words.length > 1 && _favourite.hasMatch(words[1]));
    for (final (:at, :food) in PostFoodWords.foodsAt(words)) {
      if (ReadingCover.isCookingWord(food) && !_sauce.hasMatch(food)) continue;
      for (var i = 0; i < food.split(' ').length; i++) {
        inFood.add(at + i);
      }
      isKnown = isKnown || _isDefinite(food);
    }
    var isMeasured = false;
    var isDish = false;
    for (final (i, word) in words.indexed) {
      if (inFood.contains(i)) continue;
      if (ServedDishes.formOf(word) case final form?) {
        inFood.add(i);
        isKnown = isKnown || form.isDefinite;
        isDish = isDish || form.isDefinite;
      } else if (_number.hasMatch(word)) {
        continue;
      } else if (_bread.hasMatch(word) || BreadWords.isBread(word)) {
        inFood.add(i);
        isKnown = isKnown || BreadWords.isDefinite(word);
      } else if (_besideDish.hasMatch(word)) {
        inFood.add(i);
        isDish = true;
      } else if (i > 0 &&
          _number.hasMatch(words[i - 1]) &&
          _unit.hasMatch(word)) {
        isMeasured = true;
      } else if (_spoon.hasMatch(word)) {
        isMeasured = true;
      } else if (_compound.hasMatch(word)) {
        inFood.add(i);
      } else if (i > 0 && _ofName.contains(word)) {
        continue;
      } else if (inFood.any((at) => at < i)
          ? !_cuts.contains(word)
          : !_describes(word)) {
        // "Nötter nedblandade": what stands after the food is done with it.
        return null;
      }
    }
    return (
      item: StepItem(
        said.first.start,
        said.last.end,
        isKnown: isKnown,
        isMeasured: isMeasured,
        endsOnFood: inFood.contains(words.length - 1),
        isDish: isDish,
      ),
      hasFood: inFood.isNotEmpty,
    );
  }

  /// What stands after a food and says nothing of it.
  static final _ending = _re(
    r'(?:^|\s)(?:(?:före|innan|vid|before|for) (?:servering(?:en)?|serving)|'
    r'för (?:en|ett) (?:\p{L}+ )?(?:variant|version|måltid|middag|lunch)|'
    r'för (?:extra|lite|mer) (?:fräschör|färg)|'
    r'for a (?:\p{L}+ )?(?:version|meal|dinner|lunch)|'
    r'till|bredvid|vid sidan(?: om| av)?|on the side|'
    r'också|även|also|too|till doppning|att (?:doppa|dippa)(?: (?:i|med))?(?: (?:såsen|soppan|grytan|spadet))?|'
    r'att (?:suga|torka|sopa) upp (?:såsen|soppan|spadet|buljongen)(?: med)?|'
    r'(?:for (?:dipping|dunking)|to (?:dip|dunk))(?: in(?:to)? (?:it|the (?:sauce|soup|stew)))?|'
    r'(?:to|for) (?:mop|soak)(?:ping|ing)? up (?:the )?(?:sauce|juices|gravy|broth|soup)|'
    r'om (?:du|ni|man) (?:vill|önskar)|om så önskas|'
    r'if you (?:like|want|wish)|if desired)$',
  );

  static bool _isDefinite(String food) =>
      food != 'chicken' &&
      !KnownIngredients.all.contains(food) &&
      _definite.hasMatch(food) &&
      // "Mangon" is the mango, and "salmon" no food called "salmo".
      (!_maybeDefinite.hasMatch(food) ||
          PostFoodWords.isFood(food.substring(0, food.length - 1)));

  static final _maybeDefinite = _re(r'[oiuy]n$');

  static final _definite = _re(r'(?:en|et|na|an|[aeiouyåäö]n)$');
  static final _the = _re(
    r'^(?:den|det|de|the|this|these|resten|rest|dina|ditt|your)$',
  );
  static final _favourite = _re(r'^favou?rite?');

  /// "... och skiva mozzarellan" is a step of its own, "en skiva ost" is not.
  static const _alsoVerbs = {'skiva', 'slice', 'portion', 'piece'};
  static final _sauce = _re(r'^såsen?$');

  /// "Crispbread", "flatbread".
  static final _bread = _re(r'^\p{L}+bread$');

  /// What is eaten beside a dish and that no food list has. None of them is a
  /// step's word for what it does.
  static final _besideDish = _re(
    r'^(?:\p{L}*(?:grytor|gryta|stuvning|röra)|sås|sallad|salads?|slaw|coleslaw|'
    r'stews?|curry|tarts?|nachos|casserole|gravy|sauce|dressing|raita|chips|frites|'
    r'fries|herrings?)$',
  );

  /// Whether [text] ends on a dish like "sallad", that food is mixed in.
  static bool endsOnSide(String text) =>
      _besideDish.hasMatch(text.trim().split(' ').last.toLowerCase());
  static final _unit = _re('^${RunTogetherSigns.unit}\$');
  static final _spoon = _re(
    r'^(?:mat|te)?sked(?:ar)?$|^(?:deciliter|tablespoons?|teaspoons?|cups?)$',
  );

  static bool _describes(String word) =>
      _small.contains(word) ||
      _cuts.contains(word) ||
      !putsOn(word) &&
          (_isCooked.hasMatch(word) ||
              _isLike.hasMatch(word) && !_noLike.hasMatch(word));

  /// "Krispigt", "crusty". No verb in a step has these endings.
  static final _isLike = _re(r'^\p{L}{2,}(?:igt?|iga|aktiga?|y)$');
  static final _noLike = _re(
    r'^(?:fry|dry|lay|try|apply|carry|stay|spray)$',
  );

  /// What has been done to a food before it is served. Any other participle
  /// may say that it is put in: "nedblandade", "ivispad", "strewn".
  static final _isCooked = _re(
    r'^(?:ny|nyss|lätt|fin|grov|ugns|smör|vitlöks|ång|hel|o|tunn|hård|halv|rå|'
    r'varm|kall|torr|hem|extra)?(?:'
    r'(?:rost|grill|hack|visp|bak|smul|strimla?|skiv|tärn|press|mos|kross|salt|tork|'
    r'pickl|friter|pocher|sauter|panera?|skal|lag|mal|frost|kyl|bräser|'
    r'karamelliser)(?:ad|at|ade)|(?:stek|kok|rök|bräck|bak)ta?|riv(?:en|et|na)|'
    r'inlag[dt]a?)$|'
    r'^(?:\p{L}+-)?(?:toast|roast|grill|bak|boil|steam|chopp|grat|slic|dic|'
    r'smok|crush|crumbl|fri|pickl|mash|butter|whipp|poach|sear|cook|dri|salt|unsalt|'
    r'shredd|shav|crack|scrambl|charr|warm|powder|caramelis|caramelz|'
    r'carameliz|candi|blanch|peel|minc|cur|brais)ed$',
  );

  /// "Blomkålsris", "limeklyftor": a food no list has, and no verb.
  static final _compound = _re(
    r'^\p{L}{3,}(?:ris|bröd|sallad|sås|pasta|potatis|potatisar|röra|mos|glass|'
    r'sylt|kompott|klyftor|skivor|bitar|ringar|blad|kvistar|spån)$',
  );

  static const _cuts = {
    'flakes', 'shavings', 'crumbs', 'wedges', 'chunks', 'cubes', 'strips', //
    'slices', 'pieces', 'flingor', 'strimlor', 'tärningar', 'stavar',
    'smulor',
    'klyftor',
    'skivor',
    'bitar',
    'platter',
    'plate',
    'board',
    // "A glass of milk": "glass" is ice cream to the food lists.
    'of',
    't',
    'ex',
    'ice',
  };

  /// "Crème de balsamico", "pico de gallo".
  static const _ofName = {'de', 'di', 'la', 'al'};

  static const _small = {
    'en', 'ett', 'någon', 'något', 'några', 'lite', 'litet', 'gärna', //
    'kanske', 'helst', 'även', 'också', 't', 'ex', 'exempelvis', 'exempel',
    'god', 'gott', 'goda', 'bra', 'färsk', 'färskt', 'färska', 'nybakta',
    'kokt', 'kokta', 'stekt', 'stekta', 'varm', 'varmt', 'varma', 'kall',
    'kallt', 'kalla', 'ljummen', 'ljummet', 'ljumma', 'rustik', 'rustikt',
    'rustika', 'enkel', 'enkelt', 'enkla', 'grön', 'grönt', 'gröna', 'stor',
    'stort', 'stora', 'liten', 'små', 'hel', 'hela', 'mjuk', 'mjukt', 'mjuka',
    'grov', 'grovt', 'grova', 'vit', 'vitt', 'vita', 'röd', 'rött', 'röda',
    'mörk', 'mörkt', 'mörka', 'ljus', 'ljust', 'ljusa', 'tunn', 'tunt',
    'tunna', 'fullkorns', 'surdegs', 'hemgjord', 'hemgjort', 'hemgjorda',
    'hemmagjord', 'hemmagjort', 'hemmagjorda', 'nykokt', 'nykokta', 'riven',
    'rivet', 'rivna', 'skuren', 'skuret', 'skurna', 'klick', 'klickar', 'bit',
    'bitar', 'skiva', 'skivor', 'näve', 'skvätt', 'portion', 'klyfta',
    'klyftor', 'valfri', 'valfritt', 'valfria', 'annan', 'annat', 'andra',
    'olika', 'tillbehör', 'par', 'extra', 'favorit', //
    'a', 'an', 'some', 'any', 'of', 'good', 'nice', 'great', 'plain',
    'simple', 'fresh', 'warm', 'hot', 'cold', 'green', 'white', 'brown',
    'red', 'homemade', 'little', 'slice', 'slices', 'piece', 'pieces',
    'dollop', 'dollops', 'handful', 'side', 'sides', 'other', 'favorite',
    'favourite', 'plenty', 'lots', 'couple', 'few', 'optional', 'boiled',
    'your', 'sour', 'sweet', 'wholegrain', 'wholemeal', 'vegan',
    'vegansk',
    'veganskt',
    'veganska',
    'kula',
    'kulor',
    'scoop',
    'scoops',
    'wedge',
    'glas', 'mugg', 'kvist', 'kvistar', 'fräsch', 'fräscht', 'fräscha', 'både',
    'both', 'vanilla', 'black', 'svart', 'gul', 'gula', 'gult', 'yellow',
  };

  /// Words of food on the dish or in it, wherever they stand.
  static bool putsOn(String text) => _putOn.hasMatch(text);

  static final _putOn = _re(
    r'(?<!\p{L})(?:(?:be|på)?(?:topp|strö|ringl|fyll|varv|garn|sked|bland|rör|täck|'
    r'pensl|marin|glaser|gratin|smaks|krydda|rulla|dränk|drizzl|sprinkl|stir|'
    r'swirl|fill|stuff|mix|layer|coat|toss|dress(?!ing)|spoon|brush|spread|'
    r'scatter|dekor|decorat|garnish|häll|lägg|vänd|vik(?!t)|bred(?!vid)|sprid|'
    r'pour|fold|dust|finish|avslut|pudra|pynt|riv(?!en|et)|hyvl|smul(?!ad)|crumbl(?!ed)|grate(?!d)|'
    r'fördela|distribut|tillsätt|tillsatt|gömd|inbak|inlind)\p{L}*|'
    r'add(?:ed)?|som\s+topping)(?!\p{L})',
  );

  static final _where = _re(
    r'(?<!\p{L})(?:i|in|into|på|on|onto|över|over|ovanpå|under|underneath|'
    r'inuti|inside|mellan|between|ner|ned|down|top|toppen|ytan|omkring|runt)'
    r'(?!\p{L})',
  );

  /// Whether [text] says where on or in the dish something goes.
  static bool saysWhere(String text) =>
      putsOn(text) || _where.hasMatch(text.replaceAll(_beside, ' '));

  static final _beside = _re(
    r'(?<!\p{L})(?:på\s+sidan|on\s+the\s+side|vid\s+sidan)(?!\p{L})',
  );
}
