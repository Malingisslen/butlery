import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/page_lines/served_dishes.dart';
import 'package:butlery/services/import/page_lines/step_shapes.dart';
import 'package:butlery/services/import/page_lines/step_words.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';

/// What a recipe is eaten with and does not hold: "servera med bröd", "passar
/// till fisk" (Malin 2027-01-01). Food the step puts on the dish or serves it
/// in is no tip, and whatever this is unsure of is none either.
abstract final class ServingTips {
  /// The foods of the tips in [text]. [next] is the text after it, since
  /// "Strö över." can be about the tip before it, and [title] the recipe's.
  static List<Section> sectionsIn(
    String text, {
    String next = '',
    String title = '',
  }) {
    final sentences = StepWords.sentencesOf(text);
    final said = [
      for (final s in sentences) text.substring(s.start, s.end),
      for (final s in StepWords.sentencesOf(next))
        next.substring(s.start, s.end),
    ];
    return [
      for (final (i, (:start, end: _)) in sentences.indexed)
        if (_inSentence(said[i], title).toList() case final foods
            when foods.isNotEmpty && !StepShapes.putOnAfter(said.skip(i + 1)))
          for (final s in [...foods, ..._soupIn(said[i], foods.first.start)])
            (start: start + s.start, end: start + s.end),
    ];
  }

  static Iterable<Section> _inSentence(String said, String title) sync* {
    final s = _listed(said);
    bool isSide(Section f) => _isASide(s.substring(f.start, f.end));
    for (final m in _opens.allMatches(s)) {
      if (StepShapes.isHarmless(m.namedGroup('gap').orEmpty(), title: title) &&
          StepShapes.isKnownLead(s.substring(0, m.start))) {
        final foods = _foods(StepShapes.wholeList(s, m.end));
        yield* _mayBeSwap(m, s) ? foods.where(isSide) : foods;
      }
    }
    for (final m in _maybeOpens.allMatches(s)) {
      if (StepShapes.isKnownLead(s.substring(0, m.start))) {
        yield* _foods(
          StepShapes.wholeList(s, m.end),
        ).where(isSide);
      }
    }
    for (final m in _closes.allMatches(s)) {
      final from = _serves.firstMatch(s)?.end ?? 0;
      if (from > m.start || m.namedGroup('tail') != null && from == 0) continue;
      final rest = s.substring(m.end);
      if (StepShapes.isHarmless(rest, title: title) ||
          _comma.matchAsPrefix(rest) != null &&
              StepShapes.isKnownStep(rest.replaceFirst(_comma, ''))) {
        final foods = _between(s, from, m.start);
        // "Ägg är bra att doppa i" is about breading, and "räkor passar lika
        // bra till" about a swap.
        final isUnsure =
            m.namedGroup('dips') != null ||
            _asWell.hasMatch(s) ||
            from == 0 && _alsoOrReal.hasMatch(s);
        yield* isUnsure ? foods.where(isSide) : foods;
      }
    }
    for (final shape in _around) {
      final m = shape.firstMatch(s);
      if (m == null) continue;
      final from = m.namedGroup('lead').orEmpty().length;
      final foods = _between(
        s,
        from,
        from + m.namedGroup('what').orEmpty().length,
      );
      // "Perfekt att doppa fisk i" can be a batter.
      yield* shape == _dipped ? foods.where(isSide) : foods;
    }
    // "Värm brödet och servera till": a side is one also when it is named as
    // "the bread". Anything else a step makes ready is a part of the recipe:
    // "gör en röra av ägg att servera till".
    if (_prepared.firstMatch(s) case final m?) {
      final from = m.namedGroup('lead').orEmpty().length;
      final end = from + m.namedGroup('what').orEmpty().length;
      final list = StepWords.listIn(s.substring(0, end), from);
      final foods = [
        for (final item in list.items)
          if (s.substring(item.start, item.end) case final what
              when item.isKnown ? _isTheSide.hasMatch(what) : _isASide(what))
            (start: item.start, end: item.end),
      ];
      if (list.end == end && foods.isNotEmpty) {
        // With its verb, since "toast" is a dish too.
        yield (start: 0, end: from);
        yield* foods;
      }
    }
    final course = _course.firstMatch(s);
    if (course != null && !_namesAny(s.substring(course.end), title)) {
      yield* _foods(StepShapes.wholeList(s, course.end));
    }
  }

  /// "Till efterrätt passar äppelpaj" can be said of the recipe itself.
  static bool _namesAny(String s, String title) {
    final ofTitle = PostFoodWords.wordsOf(title);
    return PostFoodWords.wordsOf(
      s,
    ).any((w) => ofTitle.any((t) => ReadingCover.isSameWord(t, w)));
  }

  /// "Passar lika bra med räkor som med kyckling", "works just as well with
  /// peanut butter" and "gott med riktigt smör" say what the dish can be made
  /// with. "Till" says what it is eaten to.
  static bool _mayBeSwap(RegExpMatch m, String s) {
    if (!_endsOnWith.hasMatch(m[0].orEmpty())) return false;
    if (_asWell.hasMatch(s)) return true;
    final isServed =
        m.groupNames.contains('gap') && m.namedGroup('gap') != null;
    return !isServed &&
        (_worksWith.hasMatch(m[0].orEmpty()) || _alsoOrReal.hasMatch(s));
  }

  static bool _isASide(String what) {
    final side = _isSide.firstMatch(what);
    if (side == null) return false;
    final before = what.substring(0, side.start);
    return !PostFoodWords.namesFood(before) &&
        !PostFoodWords.wordsOf(before).any(
          (w) => ServedDishes.formOf(w) != null,
        );
  }

  /// The foods from [from] to [end], when every word there is known.
  static Iterable<Section> _between(String s, int from, int end) {
    final said = s.substring(0, end);
    final list = StepWords.listIn(said, from);
    return list.end == said.length ? _foods(list.items) : const [];
  }

  static Iterable<Section> _foods(List<StepItem> items) => [
    for (final item in items)
      if (!item.isKnown && !item.isMeasured) (start: item.start, end: item.end),
  ];

  /// "Servera soppan med bröd": the soup is the recipe also when its title
  /// says "Minestrone". Nothing is served on a soup, as it is on a pizza.
  static Iterable<Section> _soupIn(String s, int before) => [
    for (final m in _soup.allMatches(s.substring(0, before)))
      (start: m.end - m.namedGroup('soup').orEmpty().length, end: m.end),
  ];

  /// [s] with a comma for the words that join two foods of one tip: "en sallad
  /// på tomat", "till musslor som till kyckling". Every index stays the same.
  static String _listed(String s) => s
      .replaceAllMapped(
        _sideOf,
        (m) => '${m[1]}${','.padRight(m[2].orEmpty().length)}',
      )
      .replaceAllMapped(_asWith, (m) => ','.padRight(m[0].orEmpty().length));

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  static final _comma = _re(r'\s*(?:,|(?:och|and)(?!\p{L}))\s*');

  /// Not "sallad på pastan" or "på toppen", and not "en sås på grädde", which
  /// says how the sauce of the recipe is made.
  static final _sideOf = _re(
    r'((?<!\p{L})(?:en|ett|a|an)\s+(?:\p{L}+\s+)?\p{L}*(?:sallad|gryta|stuvning|röra|soppa|salad|stew|curry|soup))'
    r'(\s+(?:på|av|of)(?=\s)(?!\s+(?:\p{L}+\s+){0,2}\p{L}*(?:bröd|bread|toast|mack\p{L}+|smörgås\p{L}*|kex|rån|ris|pasta|nudlar|bädd)(?!\p{L})))',
  );
  static final _asWith = _re(
    r'(?<=(?<!\p{L})(?:lika|as)\s.*)\s+(?:som|as)\s+(?:till|med|ihop\s+med|with|to|alongside)(?=\s)',
  );

  static final _soup = _re(
    r'(?:(?:servera[s]?|serve|ät|eat|enjoy)\s+(?:gärna\s+)?(?:(?:den|the|this)\s+)?(?:\p{L}+a\s+)?|'
    r'^\s*(?:(?:till|den|här|the|this)\s+)*)(?<soup>soppan|soup)(?!\p{L})',
  );

  static const _well =
      r'(?:bra|fint|perfekt|utmärkt|även|också|lika|väldigt|mycket|särskilt|'
      r'jättebra|gott|bäst|både|really|very|perfectly|well|great|nicely|'
      r'beautifully|wonderfully|equally|just\s+as|as|both)';
  static const _with =
      r'(?:(?:tillsammans|ihop)\s+med|med|till|(?:together\s+|along\s+)?with|'
      r'alongside)';
  static const _beside =
      r'(?:till|därtill|bredvid|vid\s+sidan(?:\s+(?:av|om))?|alongside|'
      r'on\s+the\s+side|with\s+it)';

  /// "Blir godare med grädde" is about what to put in.
  static const _asItIs =
      r'(?<!(?<!\p{L})(?:bli|blir|blev|smakar|becomes?|tastes?|gets?|makes?)\s+(?:\p{L}+\s+){0,3})';

  static final _serves = _re(
    r'^\s*(?:servera[s]?|serve)(?:\s+(?:gärna|också|även|then))?(?=\s)',
  );

  static final _opens = _re(
    r'(?<!\p{L})(?:'
    r'(?:servera(?:s|d|t|r|de)?|server(?:as|at|ad)|served?|serves|serving|'
    r'ät(?:er|s|a|as)?|åt|njut|avnjut(?:a|e?s)?|enjoy(?:ed)?|eat(?:en)?)'
    r'(?<gap>(?:\s+med\s+fördel)?(?:\s+(?:till|for|to)\s+\d+(?:\s*[–-]\s*\d+)?\s+(?:personer|pers|portioner|people))?'
    '(?:\\s+(?!$_with(?!\\p{L}))\\p{L}+){0,6}?)\\s+$_with|'
    '(?:passar|goes|go|pairs?(?:\\s+(?:it|this))?|gör\\s+sig)(?:\\s+$_well){0,3}\\s+$_with|'
    '(?:funkar|fungerar)(?:\\s+$_well){0,3}\\s+till|'
    r'works\s+(?:really\s+|very\s+|equally\s+|just\s+as\s+|as\s+)?(?:well|great|beautifully)\s+with|'
    r'accompan(?:y|ied)(?:\s+(?:it|this))?\s+(?:with|by)|'
    r'\p{L}*gott\s+till|goda?\s+till|perfekta?\s+till|bra\s+till|'
    '$_asItIs(?:gott|goda?|jättegott|perfekta?|lovely|delicious|great|good|nice|perfect)\\s+(?:med|with|alongside)|'
    r'som\s+(?:\p{L}+\s+)?tillbehör\s+till|'
    r'as\s+an?\s+(?:\p{L}+\s+)?(?:side|accompaniment)(?:\s+dish)?\s+(?:to|for|with)|'
    r'(?<=^\s*)till\s+(?:\p{L}+\s+){1,2}(?:serveras|serverar\s+(?:vi|jag))(?:\s+(?:gärna|även|också))?|'
    '(?<=^\\s*)(?:(?:till|som)\\s+(?:maten|detta|den\\s+här|rätten|(?:\\p{L}+\\s+)?tillbehör))\\s+(?:passar|serveras)(?:\\s+$_well){0,2}|'
    r'(?:tillbehör|serveringsförslag|serveringstips|serving\s+(?:suggestions?|tips?)|'
    r'suggested\s+sides?)\s*(?::|är(?!\p{L}))|'
    r'(?:great|good|nice|perfect)\s+sides?\s+(?:is|are))(?=\s)',
  );

  /// As often about what to put in, or which kind to use: "smakar bäst med
  /// riktigt smör", "till grytan passar högrev". Only for what is eaten beside
  /// any dish.
  static final _maybeOpens = _re(
    r'(?<!\p{L})(?:'
    '(?:smakar|tastes?)(?:\\s+(?:$_well|fantastiskt|underbart|delicious|lovely|best)){1,2}\\s+$_with|'
    '(?<=^\\s*)best\\s+$_with|'
    r'komplettera(?:s)?(?:\s+gärna)?\s+med|'
    '(?:funkar|fungerar)(?:\\s+$_well){0,3}\\s+med|'
    '(?<=^\\s*)till\\s+(?:\\p{L}*(?:grytan|soppan|curryn))\\s+passar(?:\\s+$_well){0,2})(?=\\s)',
  );
  static const _breads =
      r'(?:pita|tunn|knäcke|surdegs|lant|råg|fullkorns|tortilla|hamburger|naan|rost|'
      r'fick|form|vete|stenugns|vit)?bröd';
  static final _isSide = _re(
    '(?<!\\p{L})(?:$_breads|(?:flat|crisp)?bread|'
    r'(?:färsk|klyft|ugns|bak|söt|kok)?potatis(?:ar)?|(?:grön|tomat|gurk|sido)?sallad|pasta|'
    r'(?:jasmin|basmati|rå|blomkåls|full?korns)?ris|'
    r'rice|nudlar|noodles|spaghetti|potatoes|salad|naan|baguette|ciabatta|'
    r'focaccia|frites|fries|bulgur|couscous|quinoa)$',
  );

  static final _endsOnWith = _re(r'(?:med|with|alongside)$');
  static final _asWell = _re(
    r'(?<!\p{L})(?:lika|likväl|equally|(?:just\s+)?as\s+\p{L}+(?:\s+\p{L}+)?\s+(?:with|as))(?!\p{L})',
  );
  static final _worksWith = _re(r'^(?:works|gör\s+sig)(?!\p{L})');
  static final _alsoOrReal = _re(
    r'(?<!\p{L})(?:även|också|also|too|istället|instead|riktigt?a?\s+\p{L}+$|äkta|real|proper)(?!\p{L})',
  );

  static final _closes = _re(
    '\\s+(?:(?:är|smakar|blir)\\s+(?:$_well\\s+)?(?:gott|goda?|bra)\\s+(?:till|bredvid)|'
    '(?:är|is)\\s+(?:ett|a)\\s+\\p{L}+\\s+(?:tillbehör|side)|'
    'är\\s+ett\\s+måste\\s+(?:till|bredvid)|'
    'passar\\s+(?:$_well\\s+){0,3}(?:att\\s+servera\\s+)?(?:till|därtill|bredvid)|'
    'gör\\s+sig\\s+(?:$_well\\s+){1,2}(?:till|därtill|bredvid)|'
    'serveras\\s+(?:gärna\\s+|ofta\\s+|alltid\\s+)?(?:till|därtill|bredvid|vid\\s+sidan(?:\\s+(?:av|om))?)|'
    '(?:is|are)\\s+(?:usually\\s+|often\\s+|always\\s+)?served\\s+(?:alongside|on\\s+the\\s+side|'
    'with(?=\\s+(?:it|this|them|the\\s+(?:stew|curry|chili|casserole|soup|dish))\\s*\$))|'
    '(?<dips>(?:är|is|are)\\s+(?:$_well\\s+)?(?:perfekt|gott|bra|perfect|great|good|lovely)\\s+'
    '(?:att\\s+(?:doppa|dippa)(?:\\s+(?:i|med))?|for\\s+(?:dipping|dunking)))|'
    '(?:is|are)\\s+(?:$_well\\s+){0,2}good\\s+with\\s+(?:it|this|them)|'
    '(?:is|are)\\s+(?:$_well\\s+){1,2}to\\s+serve\\s+with\\s+(?:it|this|them)|'
    'goes?\\s+(?:$_well\\s+){0,2}with\\s+(?:it|this|them)|'
    r'(?<tail>till|därtill|alongside)(?=\s*(?:$|[,)]))|'
    r'(?:bredvid|vid\s+sidan(?:\s+(?:av|om))?|on\s+the\s+side)(?=\s*(?:$|[,)]|(?:gör|är|makes|is|are)(?!\p{L}))))(?!\p{L})',
  );

  /// "Rosta lite bröd att servera till", "toast some bread to serve alongside".
  static final _prepared = _re(
    r'^(?<lead>\s*(?:(?:rosta|koka|grilla|baka|värm|stek|skiva|gör|förbered|toast|grill|cook|slice|'
    r'boil|warm|bake|make|prepare|steam)(?:\s+(?:gärna|också|även|sedan|also))?\s+)'
    r'(?:the\s+(?=(?:\p{L}*bread|naan|rice|pasta|noodles|potatoes)\s+(?:and|to)\s))?)'
    r'(?<what>[^:]+?)\s+(?:(?:att|to)\s+(?:servera|ha|äta|serve|have|eat)|(?:och|and)\s+(?:servera|serve))\s+'
    '$_beside(?:\\s+(?:maten|grytan|soppan|såsen))?\\s*\$',
  );
  static final _isTheSide = _re(
    '^(?:${_breads}e[tn]|pastan|riset|nudlarna|potatisen)\$',
  );

  /// "Gott att doppa bröd i", "great for dunking bread into".
  static final _dipped = _re(
    r'^(?<lead>\s*(?:(?:den|det|såsen|soppan|it|this|sauce|soup|the)\s+)*(?:(?:är|is)\s+)?'
    r'(?:(?:extra|riktigt|också|really|also)\s+)?'
    r'(?:gott|god|perfekt|bra|utmärkt|great|good|perfect|lovely|ideal|delicious)\s+'
    r'(?:(?:att|for|to)\s+)(?:doppa|dippa|dunk(?:ing)?|dip(?:ping)?)\s+)'
    r'(?<what>[^:]+?)\s+(?:i|in|into)'
    r'(?:\s+(?:den|såsen|soppan|grytan|it|the\s+(?:sauce|soup|stew|curry)))?\s*$',
  );

  /// Whole sentences that say the food is beside, whatever it is.
  static final _around = [
    _dipped,
    _re(
      r'^(?<lead>\s*(?:(?:bjud(?:\s+gärna)?\s+på|(?:ställ|duka|sätt)(?:\s+gärna)?\s+fram|'
      'ha\\s+gärna|offer)\\s+))(?<what>[^:]+?)\\s+$_beside\\s*\$',
    ),
    // "Med en skiva ost till blir det perfekt", "ett glas mjölk till är gott".
    _re(
      '^(?<lead>\\s*(?:(?:med|with)\\s+)?)(?!$_moreOfIt)'
      r'(?<what>[^:,]+?)\s+(?:till|bredvid|on\s+the\s+side)\s+'
      r'(?:(?:blir|är|smakar)(?:\s+(?:det|den|rätten|maten|måltiden))?|makes\s+(?:it|this))\s+'
      r'(?:(?:riktigt|extra|helt|a|en)\s+)?'
      r'(?:perfekt|komplett|fulländat|gott|underbart|perfect|complete|'
      r'(?:(?:hel|komplett|riktig|fin|härlig|complete|full)\s+)?(?:måltid|middag|lunch|meal|dinner))\s*$',
    ),
    // Another course.
    _re(
      r'^(?<lead>\s*)(?<what>[^:,]+?)\s+(?:makes|is)\s+an?\s+(?:\p{L}+\s+)?(?:dessert|starter|pudding)\s+'
      r'(?:to\s+follow|afterwards|after(?:\s+it)?)\s*$',
    ),
    _re(
      r'^(?<lead>\s*)(?<what>[^:,]+?)\s+(?:passar|blir|är)\s+(?:(?:bra|fint|perfekt|en)\s+)?(?:(?:god|fin|bra)\s+)?'
      r'(?:(?:som|till)\s+)?(?:efterrätt|dessert)\s+(?:efteråt|sen|sedan|därefter)\s*$',
    ),
  ];

  /// "Lite smör till" and "ett ägg till" are as often one more in the dish.
  static const _moreOfIt =
      r'(?:[^:]*?(?<!\p{L}))?(?:(?:lite|mer|mera|extra|klick\p{L}*|nypa|skvätt|dropp\p{L}*|\p{L}*sked\p{L}*|'
      r'msk|tsk|krm|dl|ägg|eggs?|\p{L}*klyft\p{L}*|more|little|dash|pinch|knob)(?!\p{L})|\d)';

  static final _course = _re(
    '^\\s*(?:(?:till|som)\\s+(?:efterrätt|dessert|förrätt)\\s+(?:passar|serveras)(?:\\s+$_well){0,2}|'
    r'for\s+(?:dessert|starters|afters),?\s+(?:serve|try|offer))(?=\s)',
  );
}
