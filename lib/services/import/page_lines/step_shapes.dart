import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/page_lines/served_dishes.dart';
import 'package:butlery/services/import/page_lines/step_words.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/words_beside_amount.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// Whether the words around a tip or an optional food are ones that leave it
/// beside the dish. Every word from the tip on has to be known: one that is not
/// may be what puts the food on the dish ("servera överöst med
/// parmesan"), and then the food counts.
abstract final class StepShapes {
  /// The foods from [from], or none unless the sentence [s] is known to its
  /// end.
  static List<StepItem> wholeList(
    String s,
    int from, {
    bool isStrict = false,
  }) {
    final (:items, :end) = StepWords.listIn(s, from, isStrict: isStrict);
    return end == s.length || items.isNotEmpty && isKnownStep(s.substring(end))
        ? items
        : const [];
  }

  /// "Toppa med persilja", "rör ner grädden och servera": a step with a food
  /// of its own. "Sedan strö dem över" and "blanda ner" are about the food
  /// before them.
  static bool isKnownStep(String part) {
    final step = part.trim();
    if (step.isEmpty) return true;
    final said = _and.matchAsPrefix(step)?.end ?? 0;
    final rest = step.substring(said);
    if (_leaves.hasMatch(rest)) return true;
    final m = _withFood.firstMatch(rest) ?? _foodIn.firstMatch(rest);
    if (m == null || !_opensStep(rest)) return false;
    if (!isHarmless(m.namedGroup('what').orEmpty())) return false;
    final where = m.groupNames.contains('where') ? m.namedGroup('where') : null;
    final foods = rest.replaceFirst(_trailing, '');
    // "Strö över och persilja" leaves out what is put on.
    if (foods.length < m.end || _joins.hasMatch(foods.substring(m.end))) {
      return false;
    }
    final (:items, :end) = StepWords.listIn(foods, m.end, isStrict: true);
    final first = items.firstOrNull;
    if (first == null || first.isDish) return false;
    // "Blanda i salladen", "häll över grytan": what goes there is the food
    // before it. "Häll över dressing" pours the dressing.
    if (where != null && _into.hasMatch(where)) {
      final what = foods.substring(0, first.end);
      final isPut = _ontoDish.hasMatch(where) && _isPoured.hasMatch(what);
      if (first.isKnown || StepWords.endsOnSide(what) && !isPut) return false;
    }
    return end == foods.length || isKnownStep(foods.substring(end));
  }

  /// Whether [lead], what a sentence says before its tip, puts nothing on that
  /// it does not name: "garnera och servera med nötter" does.
  static bool isKnownLead(String lead) {
    final parts = lead.split(_goesOn);
    for (final (i, part) in parts.indexed) {
      if (part.trim().isEmpty || isHarmless(part)) continue;
      final isSubject = i == parts.length - 1;
      if (isSubject && !StepWords.saysWhere(part) && _opensOnThe(part)) {
        continue;
      }
      if (_rolls.hasMatch(part) ||
          _cooks.hasMatch(part) && !StepWords.putsOn(part)) {
        continue;
      }
      if (!hasOwnFood(part)) return false;
    }
    return true;
  }

  static bool _opensOnThe(String part) =>
      _subject.hasMatch(part) && !_opensStep(part);

  /// Whether the sentences [after] a tip put its food on the dish. "Strö över
  /// persilja" has a food of its own. "Strö över och garnera med persilja" has
  /// a step without one, and "strö dem över persiljan" points back.
  static bool putOnAfter(Iterable<String> after) => after.take(3).any((said) {
    if (_isStored.hasMatch(said) && !StepWords.putsOn(said)) return false;
    final step = said.replaceAll(_noPlace, ' ');
    if (_thins.hasMatch(step)) return true;
    if (_back.hasMatch(step) && StepWords.saysWhere(step)) return true;
    return step.split(_goesOn).any((s) => _lacksObject(s.trim()));
  });

  /// Whether the step [part] does something to a food it does not name.
  static bool _lacksObject(String part) {
    if (isHarmless(part) || _dishesUp.hasMatch(part)) return false;
    final isStep =
        StepWords.saysWhere(part) ||
        _opensStep(part) &&
            !_ofTheDish.hasMatch(part) &&
            !_leaves.hasMatch(part);
    if (!isStep) return false;
    // "Skär kycklingen" cuts it, and "toppa kycklingen" puts something on it.
    if (!StepWords.saysWhere(part) && _namesDish(part)) return false;
    // "Blanda med persilja": what is mixed with it is not said.
    final said = _takesWith.hasMatch(part) ? part : part.split(_withWord).first;
    return !hasOwnFood(said);
  }

  static bool _namesDish(String part) => PostFoodWords.wordsOf(
    part,
  ).any((w) => _pot.hasMatch(w) || ServedDishes.formOf(w) != null);

  /// Whether [part] names a food other than the one it is put on: "strö över
  /// persilja", and neither "strö över fisken" nor "toppa fisken".
  static bool hasOwnFood(String part) {
    final words = PostFoodWords.wordsOf(part);
    final needsWith =
        words.isNotEmpty &&
        words.any(_dresses.hasMatch) &&
        !words.any(_with.hasMatch);
    if (needsWith) return false;
    final from = words.any(_dresses.hasMatch)
        ? words.indexWhere(_with.hasMatch)
        : 0;
    for (final (:at, :food) in PostFoodWords.foodsAt(words)) {
      if (at < from || ReadingCover.isCookingWord(food)) continue;
      if (ServedDishes.formOf(food) != null || _pot.hasMatch(food)) continue;
      final before = [
        for (var i = at - 1; i >= 0 && i >= at - 3; i--) words[i],
      ];
      final isPlace =
          before.isNotEmpty &&
          (_onto.hasMatch(before.first) ||
              before.length > 1 &&
                  _article.hasMatch(before.first) &&
                  _onto.hasMatch(before[1]));
      // "Vänd i dressing" is a step, and "variationer på kycklinggryta" none.
      final isSide =
          StepWords.endsOnSide(food) &&
          _opensStep(part) &&
          !(before.any(_ontoDish.hasMatch) && _isPoured.hasMatch(food));
      if (!isPlace ||
          !_isDefinite.hasMatch(food) && !_hasThe(before) && !isSide) {
        return true;
      }
    }
    return false;
  }

  static bool _hasThe(List<String> before) =>
      before.isNotEmpty && _article.hasMatch(before.first);

  /// Whether [gap] only says when, how warm, in what or of which dish.
  static bool isHarmless(String gap, {String title = ''}) {
    if (StepWords.putsOn(gap)) return false;
    final inDishes = gap
        .replaceAll(_iSay, ' ')
        .replaceAll(_forPeople, ' ')
        .replaceAll(_inBowls, ' ')
        .replaceAll(_onTable, ' ');
    final words = PostFoodWords.wordsOf(inDishes);
    final ofTitle = PostFoodWords.wordsOf(title);
    for (final (i, word) in words.indexed) {
      if (_quiet.contains(word) || RegExp(r'^\d+$').hasMatch(word)) continue;
      if (_base.hasMatch(word)) return false;
      final isLast = i == words.length - 1 || _quiet.contains(words[i + 1]);
      final isThe = i > 0 && words.take(i).any((w) => w == 'the');
      if ((ServedDishes.formOf(word)?.isDefinite ?? false) ||
          isThe && ServedDishes.formOf(word) != null ||
          _pot.hasMatch(word) ||
          ofTitle.any((t) => ReadingCover.isSameWord(t, word)) ||
          PostFoodWords.isFood(word) &&
              (!isLast || isThe || _isDefinite.hasMatch(word))) {
        continue;
      }
      return false;
    }
    return true;
  }

  static const _then = {'sedan', 'sen', 'så', 'därefter', 'then', 'gärna'};

  static bool _opensStep(String part) {
    final words = PostFoodWords.wordsOf(
      part,
    ).where((w) => !_then.contains(w)).toList();
    return words.isNotEmpty &&
        (WordsBesideAmount.opensStep(words.first) ||
            IngredientRowJudge.opensOnVerb('${words.join(' ')} ') ||
            _moreVerbs.contains(words.first));
  }

  /// Whether a step starts at the head of [part].
  static bool opensStep(String part) => _opensStep(part);

  static const _moreVerbs = {
    'strö', 'riv', 'hyvla', 'bryt', 'garnera', 'dekorera', 'smaksätt', //
    'pudra', 'sprinkle', 'drizzle', 'scatter', 'crumble', 'grate', 'pour',
    'stir',
    'mix',
    'toss',
    'add',
    'garnish',
    'top',
    'serve',
    'servera',
    'toppa',
    'rör',
    'skär', 'skiva', 'hacka', 'finhacka', 'strimla', 'tärna', 'dela', 'mal',
    'krossa', 'mosa', 'smula', 'slice', 'cut', 'chop', 'dice', 'crush',
  };

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _goesOn = _re(
    r'[,()/&+:–]|(?<!\p{L})(?:och|samt|eller|men|sedan|sen|därefter|and|or|but|then)(?!\p{L})',
  );
  static final _and = _re(
    r'(?:(?:och|and|men|but|sedan|sen|därefter|så|then)\s+)+',
  );

  /// "Och njut", "and enjoy".
  static final _leaves = _re(
    r'^(?:njut|enjoy|ät|servera|serve)(?:\s+(?:genast|direkt|varmt?|immediately|'
    r'hot|warm|at\s+once))?\s*$|^smaklig\s+måltid\s*$',
  );
  static final _withFood = _re(
    r'^(?:servera|serve|toppa|garnera|dekorera|avsluta|krydda|top|garnish|finish|sprinkle)'
    r'(?<what>(?:\s+(?!(?:med|with)(?!\p{L}))\p{L}+){0,3}?)\s+(?:med|with)(?=\s)',
  );
  static final _foodIn = _re(
    r'^(?<what>)\p{L}+(?:\s+(?<where>ner|ned|i|över|på|ovanpå|in|over|on))?(?=\s)',
  );
  static final _joins = _re(
    r'^\s*(?:[,/&+(]|(?:och|samt|eller|and|or|plus|med|with)(?!\p{L}))',
  );
  static final _into = _re(r'^(?:i|in|över|på|ovanpå|over|on)$');
  static final _isPoured = _re(r'(?:sås|sauce|gravy|dressing)$');
  static final _ontoDish = _re(r'^(?:över|på|ovanpå|over|on)$');
  static final _trailing = _re(r'\s+(?:över|ovanpå|på\s+toppen|on\s+top)\s*$');

  /// Steps about the dish, with no food of their own.
  static final _cooks = _re(
    r'^\s*(?:låt|sänk|höj|sila|dra|lower|reduce|drain|forma|shape|koka|stek|grädda|skiva|skär|smaka|sjud|puttra|värm|bryn|baka|'
    r'salta|peppra|ta|lyft|rör\s+om|häll\s+upp|lägg\s+upp|fräs|simmer|bake|cook|'
    r'boil|cool|slice|cut|season|rest|let|leave|remove|ladle|divide|heat|taste)'
    r'(?!\p{L})',
  );

  /// Steps that are about the dish also when they name nothing. "Skiva tunt"
  /// and "divide among the plates" are about the food just named.
  static final _ofTheDish = _re(
    r'^\s*(?:låt|sänk|höj|koka|sjud|puttra|salta|peppra|smaka|grädda|baka|'
    r'lower|reduce|simmer|bake|cook|boil|cool|season|rest|let|leave|taste)'
    r'(?!\p{L})',
  );
  static final _rolls = _re(
    r'^\s*(?:rulla\s+(?:ihop|upp)|roll\s+(?:it\s+|them\s+)?up)\s*$',
  );
  static final _subject = _re(
    r'^\s*(?:(?:den|det|this|the|här|en|ett|our|vår)\s+)*'
    r'(?:\p{L}+\s+){0,3}?\p{L}*(?:en|et|an|na|n|is|are|dish|recipe)'
    r'(?:\s+(?:är|is|are|blev|passar|extra|också|även|really|so))*\s*$',
  );
  static final _thins = _re(
    r'^\s*(?:späd|droppa|pressa|dutta|thin|squeeze)(?!\p{L})|'
    r'(?<!\p{L})(?:smält\p{L}*|melt\p{L}*|absorb\p{L}*|sugas|suger)(?!\p{L})',
  );

  /// "The walnuts" by another word.
  static final _back = _re(
    r'(?<!\p{L})(?:den|det|dem|dom|dessa|denna|detta|de|allt|alltihop|alltsammans|'
    r'hälften|resten|it|them|these|those|this|half|everything|the\s+rest|'
    // "Lägg några på varje tallrik": some of what was just named.
    r'(?:några|lite|en\s+del|ett\s+par|en\s+näve|some|a\s+(?:few|little|handful)|'
    r'most)(?=\s+(?:på|över|i|ner|ned|ovanpå|runt|on|over|in|into)(?!\p{L})|\s*$))'
    r'(?!\p{L})',
  );
  static final _withWord = _re(r'(?<!\p{L})(?:med|with)(?!\p{L})');
  static final _takesWith = _re(
    r'(?<!\p{L})(?:topp|garn|dekor|pynt|avslut|finish|top|krydd|smaks|pensl|'
    r'marin|glaser|fyll|pudra|sprinkl|season|dust|brush|fill|drizzl|servera|serve)'
    r'\p{L}*',
  );
  static final _dishesUp = _re(
    r'^\s*(?:häll|lägg|fördela|skeda)\s+upp(?:\s+(?:\p{L}+(?:en|et|an|na)))?\s*$',
  );

  /// How long, how hot and in which pot: no place on the dish.
  static final _noPlace = _re(
    r'(?<!\p{L})(?:i|in|på|on|under|over)\s+(?:ca\s+|cirka\s+|about\s+)?(?:'
    r'\d+(?:\s*[–-]\s*\d+)?\s*(?:min\p{L}*|tim\p{L}*|sek\p{L}*|hours?|sec\p{L}*|grader|°\p{L}?)|'
    r'(?:\p{L}+\s+)?(?:bitar|skivor|strimlor|tärningar|klyftor|pieces|slices|strips|cubes)|'
    r'tiden|omrörning|omgångar|(?:\p{L}+\s+)?(?:\p{L}*värme|heat)|'
    r'(?:(?:en|ett|a|an|the)\s+)?(?:\p{L}+\s+)?(?:\p{L}*kastrull|\p{L}*panna|\p{L}*skål|'
    r'\p{L}*form|ugnen|kylen|skålar|tallrikar|fat|pan|pot|saucepan|bowls?|plates?|oven))(?!\p{L})',
  );
  static final _isStored = _re(
    r'(?<!\p{L})(?:förvara\p{L}*|håller|spara|frys\p{L}*|store|keeps?|freeze)(?!\p{L})|'
    r'(?<!\p{L})(?:i|in)\s+(?:the\s+)?(?:kylen|kylskåp\p{L}*|frysen|ugnen|fridge|freezer|oven)(?!\p{L})',
  );

  static final _dresses = _re(
    r'^(?:topp|garn|dekor|pynt|avslut|finish|top$|topped)\p{L}*$',
  );
  static final _with = _re(r'^(?:med|with)$');
  static final _onto = _re(
    r'^(?:över|på|ovanpå|i|under|bredvid|beside|over|on|in|into|onto|runt|around)$',
  );
  static final _article = _re(r'^(?:den|det|de|the|en|ett|a|varje|each)$');
  static final _isDefinite = _re(r'(?:en|et|na|an|[aeiouyåäö]n)$');

  static final _forPeople = _re(
    r'(?<!\p{L})(?:till|for|to)\s+\d+(?:\s*[–-]\s*\d+)?\s+(?:personer|pers|portioner|people)',
  );
  static final _inBowls = _re(
    r'(?<!\p{L})(?:i|på|in|on)\s+(?:(?:djupa?|stora?|små|varma?|ett|en|a|deep|'
    r'large|small|warm|individual|uppvärmda?|fina?)\s+)*'
    r'(?:skålar|skål|tallrikar|tallrik|fat|glas|koppar|bowls?|plates?|dishes|'
    r'platter|cups)(?!\p{L})|'
    r'(?<!\p{L})(?:över|på|over)\s+(?:is|ice)(?!\p{L})|'
    r'(?<!\p{L})(?:direkt\s+|straight\s+)?(?:från|ur|from)\s+(?:the\s+)?(?:ugnen|oven)(?!\p{L})',
  );

  /// "I usually serve it with": the Swedish "i" says where.
  static final _iSay = RegExp(
    r"(?<!\p{L})I(?=['’]|\s+(?:usually|always|often|also|like|just|can)(?!\p{L})|\s*$)",
    unicode: true,
  );
  static final _onTable = _re(r'(?<!\p{L})vid\s+bordet(?!\p{L})');

  /// "Grytan", "köttfärssåsen", "the stew".
  static final _pot = _re(
    r'^(?:\p{L}*(?:grytan|såsen|stuvningen|stroganoffen|biffarna|biffen|färsen|lasagnen|'
    r'woken|limpan|currygrytan|curryn|chilin|maten|rätten|köttbullarna|kycklingen|'
    r'laxen|fisken|köttet|röran|salladen|gratängen)|'
    r'stew|curry|chili|casserole|lasagne|lasagna|dish|sauce|salad|chicken|meat|fish)$',
  );

  /// "Servera pastan med lax": the pasta is the side, and the salmon the dish.
  static final _base = _re(
    r'^\p{L}*(?:pasta|pastan|spagettin?|spaghettin?|nudlar(?:na)?|riset?|ris|'
    r'potatis(?:en|ar|arna)?|bröde[tn]|mackorna|smörgåsarna|tortilla\p{L}*|'
    r'couscousen|bulguren|noodles|rice|bread|toast|tacos(?:en)?)$',
  );

  static const _quiet = {
    'en',
    'ett',
    'a',
    'an',
    'den',
    'det',
    'dem',
    'de',
    'denna',
    'detta',
    'dessa',
    'här',
    'vi', //
    'jag', 'man', 'du', 'ni', 'brukar', 'kan', 'ska', 'är', 'var', 'alltid',
    'ofta', 'gärna', 'även', 'också', 'genast', 'direkt', 'varm', 'varmt',
    'varma', 'ljummen', 'ljummet', 'ljumma', 'kall', 'kallt', 'kalla',
    'rumstempererad', 'nygräddad', 'nykokt', 'med', 'fördel', 'helst',
    'allra', 'bäst', 'godast', 'extra', 'riktigt', 'så', 'väldigt', 'perfekt',
    'perfekta', 'går', 'bra', 'att', 'av', 'till', 'maten', 'ihop',
    'tillsammans', 'hel', 'som', 'passar', 'fint', 'gott', 'tips',
    'serveringstips', 'servering', 'tillbehör', 'förslag', 'lunch', 'middag',
    'it', 'them', 'this', 'these', 'that', 'the', 'we', 'you', 'usually',
    'always', 'often', 'can', 'be', 'is', 'are', 'so', 'immediately', 'hot',
    'warm', 'cold', 'at', 'once', 'right', 'away', 'straight', 'best',
    'also', 'delicious', 'lovely', 'great', 'good', 'perfect', 'really',
    'very', 'works', 'well', 'goes', 'tip', 'serving', 'to', 'just',
    'alltså', 'eller', 'and', 'och', 'makes', 'gör', 'blir', 'complete',
    'komplett', 'simply', 'freshly', 'either', 'antingen', 'då', 'sen',
    'steg', 'step', 'förslagsvis', 'lämpligen', 'omedelbart', 'rykande', 'het',
    'heta', 'hett', 'nygräddade', 'nygräddat', 'efterrätt', 'dessert',
    'förrätt', 'starter', 'huvudrätt', 's', 'like', 'both', 'både', 'lika',
  };
}
