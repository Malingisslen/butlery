import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';

/// Dishes a recipe names beside its own: "smula kakor över", "servera på
/// mackor", "Kyckling med pizza" (BUT-2812). Read from texts without their
/// serving tips.
abstract final class ServedDishes {
  /// The dishes in [texts] that are not in [rows]. [beside] is one eaten with
  /// the recipe called [title], or put in it. Any other is the recipe's own.
  ///
  /// A dish is the recipe's own when the title names it, when a step makes it
  /// or when the recipe says how many it gives. Anything else is one beside it.
  static List<({String word, String named, bool beside})> namedIn(
    Iterable<String> texts,
    List<String> rows, {
    required String title,
  }) {
    final head = PostFoodWords.wordsOf(title.split(_titleGoesOn).first);
    final inRows = [for (final row in rows) ...PostFoodWords.wordsOf(row)];
    final named = <_Dish>[
      for (final text in texts) ..._dishesIn(text, isTitle: text == title),
    ];
    final ownWords = [
      ...head,
      for (final dish in named)
        if (dish.frame == _Frame.made) dish.word,
    ];
    final own = {for (final word in ownWords) ?_Dish.of(word)?.stem};
    bool isIn(List<String> words, _Dish dish) =>
        words.any((word) => ReadingCover.isSameWord(word, dish.word));

    return [
      for (final dish in named)
        if (!isIn(inRows, dish) &&
            !(dish.named.isEmpty &&
                inRows.any((word) => _Dish.of(word)?.stem == dish.stem)))
          (
            word: dish.word,
            named: dish.named,
            beside: switch (dish.frame) {
              _Frame.made || _Frame.aside => false,
              _Frame.bought => true,
              _Frame.restated => !own.contains(dish.stem),
              _ when dish.isDefinite => !own.contains(dish.stem),
              _Frame.served =>
                !(dish.named.isEmpty && own.contains(dish.stem)) &&
                    !isIn(ownWords, dish) &&
                    !ownWords.any((word) => _Dish.isKindOf(word, dish)),
              _Frame.beside => !isIn(head, dish),
            },
          ),
    ];
  }

  /// Whether the registry has [word] itself and can say what is in it.
  static bool isListed(String word) => KnownIngredients.all.contains(word);

  /// Whether [word] names a dish, and one already spoken of ("pajen").
  static ({bool isDefinite})? formOf(String word) => switch (_Dish.of(word)) {
    (:final isDefinite, named: _, stem: _) => (isDefinite: isDefinite),
    null => null,
  };

  static Iterable<_Dish> _dishesIn(
    String text, {
    required bool isTitle,
  }) sync* {
    for (final sentence in PostFoodWords.withoutLinks(
      text,
    ).toLowerCase().split(_sentenceEnd)) {
      for (final word in _words.allMatches(sentence)) {
        final said = word[0]!;
        final dish = _Dish.of(said);
        if (dish == null || _tool.hasMatch(sentence.substring(word.end))) {
          continue;
        }
        final before = sentence.substring(0, word.start);
        final isDefinite = dish.isDefinite || _the.hasMatch(before);
        yield _Dish(
          said,
          named: dish.named,
          stem: dish.stem,
          isDefinite: isDefinite,
          frame:
              (isTitle ? _titleFrameOf(before) : null) ??
              _frameOf(
                before,
                sentence.substring(word.end),
                isDefinite: isDefinite,
                isMadeOfBread: _Dish.isMadeOfBread(dish.stem),
              ),
        );
      }
    }
  }

  /// "Kyckling med ostpaj" has two dishes, and "Ugnspannkaka: klassisk
  /// fläskpannkaka" one. Null before the title goes on.
  static _Frame? _titleFrameOf(String before) =>
      switch (_titleGoesOn.allMatches(before).lastOrNull?[0]?.trim()) {
        null => null,
        final sign when _letter.hasMatch(sign) || sign == '&' || sign == '+' =>
          _Frame.beside,
        _ => _Frame.restated,
      };

  static _Frame _frameOf(
    String before,
    String after, {
    required bool isDefinite,
    required bool isMadeOfBread,
  }) {
    if (_boughtBefore.hasMatch(before) ||
        _boughtAfter.hasMatch(after) ||
        _toCrumbs.hasMatch(after)) {
      return _Frame.bought;
    }
    if (_onPackage.hasMatch(after) ||
        (isDefinite ? _bought : _boughtOrReady).hasMatch(before)) {
      return _Frame.beside;
    }
    final isServed = _pairs.hasMatch(before) || _pairs.hasMatch(after);
    // A step puts a sandwich together from bread and makes none.
    if (!isMadeOfBread) {
      if (isDefinite) {
        if (_cooks.hasMatch(before) || _isCooked.hasMatch(after)) {
          return _Frame.made;
        }
        if (!isServed &&
            _opens.hasMatch(before) &&
            _tells.hasMatch(after) &&
            (_this.hasMatch(before) || !_isOne.hasMatch(after))) {
          return _Frame.aside;
        }
      } else if (_bakes.hasMatch(before) ||
          _shapesInto.hasMatch(before) ||
          _gives.hasMatch(before)) {
        return _Frame.made;
      } else if (!isServed &&
          ((_onTray.hasMatch(before) &&
                  (_putsIn.hasMatch(before) || _isBaked.hasMatch(after))) ||
              _ontoTray.hasMatch(after) ||
              _itIs.hasMatch(before) ||
              (_opensWithOne.hasMatch(before) && _isLeftOpen.hasMatch(after)) ||
              _isLike.hasMatch(before))) {
        return _Frame.aside;
      }
    }
    return _marker.allMatches(before).lastOrNull?.namedGroup('with') != null
        ? _Frame.beside
        : _Frame.served;
  }

  static final _words = _re(r'\p{L}+');
  static final _letter = _re(r'\p{L}');
  static final _sentenceEnd = RegExp(r'[.!?\n;()]+');
  static final _titleGoesOn = _re(
    // "Potatis- och purjolökssoppa" is one dish.
    r'[,:;(&+/–]|\s-\s|(?<!-)\s(?:med|på|och|till|samt|with|on|and)\s',
  );

  static const _serves =
      r'servera\p{L}*|serve[sd]?|serving|bjud|ät|njut|toppa|garnera|smula|strö|'
      r'bred|lägg|eat|enjoy|top|garnish|crumble|spread|spoon|add';

  /// The sentence is about what to eat with the recipe: "ett bra tillbehör är
  /// scones", "servera något gott, som en kaka".
  static final _pairs = _re(
    r'(?<!\p{L})(?:(?:servera|bjud|avnjut|njut|toppa|garnera|smula|tillbehör|passa|komplettera|komplement|avslut|'
    r'matcha|kombiner|sällskap|serv(?:e|ing)|enjoy|garnish|crumble|accompan|companion|complement|pair)\p{L}*|'
    r'(?:ät|äts|eat|eaten|top|sides?|goes|go|going|finish|end|match(?:es)?|alongside|together|'
    r'bredvid|därtill|tillsammans|ihop\s+med|gör\s+sig|go(?:tt|da?)\s+(?:till|med|ihop)|'
    r'vid\s+sidan|fram|duka|bordet|table|något|nåt|någonting|something)'
    r'(?!\p{L}))',
  );

  /// What comes last before a dish says what it is doing there.
  static final _marker = _re(
    '(?<!\\p{L})(?:(?<with>med|with|till|to|alongside)|'
    '(?:$_serves|på|i|över|on|in|over))(?!\\p{L})',
  );

  /// A word between a verb and the dish it makes: "två små", "4 large". Any
  /// that leads on to something else ends it: "klicka röran på mackor", "gör en
  /// sallad och servera paj".
  static const _word =
      '(?!(?:$_serves|och|and|samt|plus|eller|or|med|with|på|i|in|into|on|onto|'
      'over|över|under|till|to|av|of|från|from|mellan|between|among|medan|'
      'while|sedan|sen|then|som|that|utan|för|for|alongside|bredvid|beside|'
      'besides|next|near|by|jämte|intill|vid|at|'
      'förutom|utöver|innan|efter|before|after|like|as|'
      r'är|is|are|var|was|vore|be|kan|can|could|would)(?!\p{L}))[\p{L}\d½–-]+\s+';
  static const _makes =
      'forma(?:s|r)?|rulla(?:s|r)?|rundriv|trilla|kavla|spritsa|grädda(?:s|r)?|baka(?:s|r)?|'
      'stek(?:a|er|s)?|platta|shape|form|roll|bake|pipe|fry|flip';
  static final _bakes = _re(
    '(?<!\\p{L})(?:$_makes)\\s+(?:$_word){0,3}\$',
  );

  /// "Forma degen till små kakor", "dela den i 8 bullar".
  static final _shapesInto = _re(
    '(?<!\\p{L})(?:(?:$_makes|klicka|vik|tryck|dela|skär|press|fold|scoop|'
    r'drop|turn|divide|cut)\s+'
    r'(?:(?:degen|deg|smeten|smet|massan|färsen|röran|blandningen|den|det|dem|'
    r'allt|ut|ihop|varje|var|biten|bit|bitarna|delen|del|delarna|hälften|'
    r'försiktigt|lätt|it|them|each|every|the|dough|batter|mixture|pieces?|'
    'out|up|half)\\s+){0,5}(?:till|into|to)|'
    r'dela\s+(?:(?:degen|smeten|den|upp)\s+){0,2}i)'
    '\\s+(?:$_word){0,3}\$',
  );

  /// A count alone is no sign: "servera med 2 scones".
  static final _gives = _re(
    r'(?<!\p{L})(?:räcker\s+till|blir(?:\s+det)?|ger|gör|makes?|yields?)\s+'
    r'(?:(?:ca|cirka|ungefär|omkring|about|around|approximately)\s+)?'
    '\\d+\\s*(?:[–-]\\s*\\d+\\s*)?(?:st\\s+)?(?:$_word){0,2}\$',
  );

  /// "Grädda pajen", "låt kakan svalna": the recipe's own, whatever it is
  /// called.
  static final _cooks = _re(
    '(?<!\\p{L})(?:$_makes|koka|sjud|mixa|pensla|glasera|jäs|cook|boil|'
    'simmer|blend|glaze|frost|ladle|häll\\s+upp)\\s+(?:$_word){0,2}\$',
  );
  static final _isCooked = _re(
    '^\\s+(?:$_word){0,2}(?:'
    r'svalna|jäsa|stelna|gräddas|gräddats|kokas?|puttra|sjuda|cool|rise|'
    r'simmer|bake)(?!\p{L})|'
    r'^\s+(?:ur|out\s+of|from)\s+(?:the\s+)?(?:formen|ugnen|oven|tin|pan)'
    r'(?!\p{L})',
  );

  /// "Den här kakan är", "the cake is".
  static final _opens = _re(
    r'^\s*(?:(?:den|de|det|denna|dessa|här|this|these|the)\s+)*$',
  );
  static final _tells = _re(
    r'^\s+(?:är|blir|is|are|ska(?:ll)?\s+(?:inte\s+)?(?:bli|vara)|'
    r'should\s+(?:not\s+)?be)(?!\p{L})',
  );

  /// "Kakan är ett gott slut på middagen" can be of another one, and "den här
  /// kakan är en klassiker" is not.
  static final _this = _re(r'(?<!\p{L})(?:här|denna|detta|dessa|this|these)\s');
  static final _isOne = _re(
    r'^\s+(?:är|blir|is|are)\s+(?:\p{L}+\s+)?(?:en|ett|a|an)(?!\p{L})',
  );
  static final _the = _re(
    r'(?<!\p{L})(?:the|this|these|your)\s+(?:\p{L}+\s+)?$',
  );

  static const _shop =
      r'köp\p{L}*|\p{L}*köpta?|tina\p{L}*|\p{L}*fryst\p{L}*|buy|'
      r'(?:store|shop)?-?bought|frozen|thaw\p{L}*|store';

  /// "Den köpta ostpajen", "pajen du köpte": bought, whatever the recipe is.
  static final _boughtBefore = _re(
    r'(?<!\p{L})(?:\p{L}*köpta?|bought|ready-made)\s+'
    '(?:$_word){0,2}\$',
  );
  static final _boughtAfter = _re(
    r'^\s+(?:(?:som|that|which)\s+)?(?:du|ni|man|vi|you|we)\s+'
    r'(?:\p{L}+\s+){0,2}(?:köp\p{L}*|buy|bought)(?!\p{L})',
  );

  /// "Mixa kakorna till smul": the base of another dish.
  static final _toCrumbs = _re(
    r'^\s+(?:\p{L}+\s+)?(?:till|to|into)\s+(?:\p{L}+\s+)?(?:smul|crumb)',
  );
  static final _bought = _re('(?<!\\p{L})(?:$_shop)(?!\\p{L})');

  /// "Den färdiga kakan" is the recipe's own, and "färdiga kakor" are not.
  static final _boughtOrReady = _re(
    '(?<!\\p{L})(?:$_shop|färdig\\p{L}*|ready)(?!\\p{L})',
  );
  static final _onPackage = _re(
    r'förpackning|paketet|package|packet|(?<!\p{L})(?:köp|buy|bought)',
  );

  static final _onTray = _re(
    r'(?:plåt(?:en|ar|arna)?\s+med|(?:sheet|tray)\s+(?:of|with))\s+$',
  );
  static final _putsIn = _re(
    r'(?<!\p{L})(?:ställ|sätt|skjut|put|slide)\p{L}*\s+in',
  );
  static final _isBaked = _re(r'(?<!\p{L})(?:ugn|oven|grädda|bake)');
  static final _ontoTray = _re(
    r'^\s+(?:på|on|onto)\s+(?:\p{L}+\s+){0,3}'
    r'(?:\p{L}*plåt(?:en|ar|arna)?|sheets?|baking\s+trays?|\p{L}*galler|racks?)'
    r'(?!\p{L})',
  );

  /// "Det här är en paj": told of the recipe.
  static final _itIs = _re(
    r'^\s*(?:(?:det|den|detta|denna|här|this|it|here)\s+)+'
    '(?:är|is)\\s+$_one\$|^\\s*it[\'’]s\\s+$_one\$',
  );

  /// "En saftig kaka som alla gillar" tells of the recipe. "En paj rundar av
  /// middagen" says something else of the dish, and "en bit paj" is served.
  static final _opensWithOne = _re('^\\s*$_one\$');
  static const _one =
      r'(?:en|ett|a|an)\s+(?!(?:\p{L}+\s+)?(?:bit|skiva|par|slice|piece|couple|'
      r'few)(?!\p{L}))'
      '(?:$_word){0,3}';
  static final _isLeftOpen = _re(
    r'^\s*(?:$|,)|^\s+(?:som|med|utan|i|på|från|av|för|att|that|which|'
    r'with|without|in|from|of|for|to|made|full)(?!\p{L})',
  );

  /// "Cut it in eighths, like a pizza".
  static final _isLike = _re(
    r'(?<!\p{L})(?:like|som)\s+(?:en|ett|a|an)\s+(?:\p{L}+\s+)?$',
  );

  /// "Cake tin" and "pie dish" are no dishes, nor is the batter of one. Cases,
  /// shells and wrappers can be eaten.
  static final _tool = _re(
    r'^[\s-]+(?:sheets?|trays?|tins?|pans?|dish(?:es)?|stands?|racks?|'
    r'moulds?|molds?|boards?|kni(?:fe|ves)|slicers?|cutters?|liners?|'
    r'plates?|stones?|ovens?|peels?|wheels?|makers?|irons?|weights?|batter|'
    r'mixture|sten|stål|form|formar|spade|ugn)(?!\p{L})',
  );

  static RegExp _re(String source) => RegExp(source, unicode: true);
}

enum _Frame {
  /// The recipe makes it.
  made,

  /// Said of the recipe or of something else, and no food there.
  aside,

  /// Bought, so another one than the recipe makes.
  bought,

  /// Another name for it, or another dish, in a title that goes on.
  restated,

  /// "Servera scones": one beside the recipe, unless it makes them.
  served,

  /// "Servera med scones".
  beside,
}

class _Dish {
  const _Dish(
    this.word, {
    required this.named,
    required this.stem,
    required this.isDefinite,
    required this.frame,
  });

  final String word;

  /// What the name says before the dish: "ost" in "ostpaj".
  final String named;
  final String stem;
  final bool isDefinite;
  final _Frame frame;

  /// Dish names, in the forms that name one and the forms that speak of one
  /// already named. "Gryta" and "casserole" are pots, and "wrap" and "stew" are
  /// verbs.
  static const _table = [
    ('paj', 'paj pajer', 'pajen pajerna'),
    ('pizza', 'pizza pizzor pizzas', 'pizzan pizzorna'),
    ('tårta', 'tårta tårtor', 'tårtan tårtorna'),
    ('kaka', 'kaka kakor', 'kakan kakorna'),
    ('scone', 'scone scones', 'sconesen sconsen'),
    ('muffin', 'muffin muffins', 'muffinen muffinsen muffinsarna'),
    ('quiche', 'quiche quicher quiches', 'quichen quicherna'),
    ('pirog', 'pirog piroger', 'pirogen pirogerna'),
    ('våffla', 'våffla våfflor', 'våfflan våfflorna'),
    ('plätt', 'plätt plättar', 'plätten plättarna'),
    ('crepe', 'crepe crepes crêpe crêpes', 'crepen crepesen crêpesen'),
    ('bakelse', 'bakelse bakelser', 'bakelsen bakelserna'),
    ('smörgås', 'smörgås smörgåsar', 'smörgåsen smörgåsarna'),
    ('macka', 'macka mackor', 'mackan mackorna'),
    ('bulle', 'bulle bullar', 'bullen bullarna'),
    ('semla', 'semla semlor', 'semlan semlorna'),
    ('gratäng', 'gratäng gratänger', 'gratängen gratängerna'),
    ('pudding', 'pudding puddingar puddings', 'puddingen puddingarna'),
    ('omelett', 'omelett omeletter omelette omelettes', 'omeletten'),
    ('soppa', 'soppa soppor', 'soppan sopporna'),
    ('taco', 'taco tacos', 'tacon tacosen'),
    ('burgare', 'burgare', 'burgaren burgarna'),
    ('toast', 'toast toasts', 'toasten'),
    ('mousse', 'mousse mousser', 'moussen'),
    ('frittata', 'frittata frittatas', 'frittatan'),
    ('moussaka', 'moussaka', 'moussakan'),
    ('risotto', 'risotto', 'risotton'),
    ('paella', 'paella', 'paellan'),
    ('sushi', 'sushi', 'sushin'),
    ('falafel', 'falafel falaflar falafels', 'falafeln falaflarna'),
    ('dumpling', 'dumpling dumplings', 'dumplingsen'),
    ('burrito', 'burrito burritos', 'burriton burritosen'),
    ('quesadilla', 'quesadilla quesadillas quesadillor', 'quesadillan'),
    ('enchilada', 'enchilada enchiladas enchilador', 'enchiladan'),
    ('tiramisu', 'tiramisu', 'tiramisun'),
    ('pannacotta', 'pannacotta', 'pannacottan'),
    ('pie', 'pie pies', ''),
    ('cake', 'cake cakes', ''),
    ('cookie', 'cookie cookies', ''),
    ('biscuit', 'biscuit biscuits', ''),
    ('brownie', 'brownie brownies', 'brownien browniesen'),
    ('waffle', 'waffle waffles', ''),
    ('donut', 'donut donuts doughnut doughnuts', ''),
    ('bun', 'bun buns', ''),
    ('bagel', 'bagel bagels', 'bageln'),
    ('sandwich', 'sandwich sandwiches', ''),
    ('burger', 'burger burgers', ''),
    ('soup', 'soup soups', ''),
  ];

  static final _forms = {
    for (final (stem, plain, defined) in _table) ...{
      for (final form in plain.split(' ')) form: (stem, false),
      for (final form in defined.split(' '))
        if (form.isNotEmpty) form: (stem, true),
    },
  };

  /// Words that only end like one: "skaka" is to shake.
  static const _noDish = {'skaka', 'skakan', 'skakor', 'omskaka'};

  /// Endings of other words: "copies", "tribun".
  static const _wholeWords = {'pie', 'pies', 'bun', 'buns'};

  static bool isMadeOfBread(String stem) => _madeOfBread.contains(stem);

  static const _madeOfBread = {
    'macka', 'smörgås', 'taco', 'toast', 'burrito', 'quesadilla', //
    'enchilada', 'sandwich',
  };

  /// "Fluffiga frukostpannkakor" are the "Pannkakor" of a title.
  static bool isKindOf(String word, _Dish dish) => switch (of(word)) {
    (:final named, :final stem, isDefinite: _) =>
      named.isNotEmpty && stem == dish.stem && dish.named.endsWith(named),
    null => false,
  };

  /// The dish [word] ends on, with what stands before it in the word.
  static ({String named, String stem, bool isDefinite})? of(String word) {
    if (_noDish.contains(word)) return null;
    for (var i = 0; i < word.length - 2; i++) {
      final form = word.substring(i);
      if (_forms[form] case (
        final stem,
        final isDefinite,
      ) when i == 0 || !_wholeWords.contains(form)) {
        return (
          named: word.substring(0, i),
          stem: stem,
          isDefinite: isDefinite,
        );
      }
    }
    return null;
  }
}
