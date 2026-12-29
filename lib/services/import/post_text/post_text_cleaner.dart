import 'package:butlery/services/import/page_lines/measured_foods.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_junk_words.dart';
import 'package:butlery/services/import/post_text/post_lines.dart';
import 'package:butlery/services/import/post_text/post_link_rows.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/import/post_text/recipe_place_phrases.dart';
import 'package:butlery/services/import/post_text/styled_letters.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// Takes the junk out of the text under a video or a post before the recipe
/// rules read it.
///
/// A line goes only when it is certain to be junk: a chapter time, a row of
/// nothing but hashtags, "follow me", a discount code, a row of links to the
/// writer's accounts. A line that could carry an ingredient or an allergen
/// stays, also when it looks like an advert, because a row lost here is lost
/// to the allergen check without anyone seeing it.
abstract final class PostTextCleaner {
  static String clean(String text) {
    final lines = _withoutTips(
      _withoutIntro(
        StyledLetters.plain(
              text,
            )
            .replaceAll(_invisible, '')
            .replaceAllMapped(_listFor, _asTwoHeadings)
            .split(RegExp(r'\r\n?|\n')),
      ),
    );
    final linkRows = PostLinkRows.of(lines, isStep: _isSaidLikeAStep);
    final chapters = {
      for (var i = 0; i < lines.length; i++)
        if (_chapterLabel(lines[i]) != null) i,
    };
    // One time at the start of a line can be anything; a list of them is a
    // video's chapters.
    if (chapters.length < 2) chapters.clear();

    final kept = <int, String>{
      for (var i = 0; i < lines.length; i++)
        if (!chapters.contains(i) &&
            !linkRows.contains(i) &&
            !_isJunk(lines[i]) &&
            !_isQuestionToViewers(lines, i))
          i: _saysNothing(lines[i])
              ? ''
              : _onlyPortions(_withoutTagSigns(lines[i])),
    };
    final said = {
      for (final line in kept.values) ...PostFoodWords.wordsOf(line),
    };
    for (final i in chapters) {
      final label = _chapterLabel(lines[i])!;
      if (_addsNothing(label, said)) continue;
      kept[i] = label;
    }
    return [
      for (var i = 0; i < lines.length; i++) ?kept[i],
    ].join('\n');
  }

  /// "Ingredienser - Köttfärssås" as the list's heading and the group's.
  static String _asTwoHeadings(Match m) => 'Ingredienser:\n${m[1]}:';

  static final _listFor = RegExp(
    r'^[^\p{L}\p{N}\n]*ingredienser\s*[-–—]\s*(\p{L}[\p{L} ]{2,30}?)[ :]*$',
    caseSensitive: false,
    multiLine: true,
    unicode: true,
  );

  /// "Ca 2 portioner - 8 st små pannkakor" as "2 portioner": the count after
  /// it was read as a row.
  static String _onlyPortions(String line) =>
      _portionsAndCount.firstMatch(line)?.group(1) ?? line;

  static final _portionsAndCount = RegExp(
    r'^\W*(?:ca\.?\s*|cirka\s+)?(\d{1,3}(?:\s*[-–]\s*\d{1,3})?\s*portioner)'
    r'\s*(?:[-–/=(]|eller)\s*(?:ca\.?\s*)?\d{1,3}\s*(?:st|bitar)(?![a-zåäö]).*$',
    caseSensitive: false,
  );

  // Zero-width signs some apps put on empty lines, and half an emoji.
  static final _invisible = RegExp(
    r'[\u200B\u200C\u2060\uFEFF\uFFFD]|'
    r'[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
  );

  /// The writer's talk between the title and the "Ingredienser" heading. Only
  /// in a text that also has a heading over its steps, since the talk could
  /// otherwise be the steps. A sentence with a number ("Gör 4 portioner för
  /// under 100 kr") goes only when it is no row and names no allergen that the
  /// list under the heading does not have: see [_isTalkWithNumber].
  static List<String> _withoutIntro(List<String> lines) {
    final list = lines.indexWhere(PostLines.isListHeading);
    if (list < 0) return lines;
    final stepsBelow = lines.skip(list + 1).any(PostLines.isStepsHeading);
    final stepsAbove = lines
        .take(list)
        .any((l) => RecipeSectionDetector.isInstructionHeader(l.toLowerCase()));
    if (!stepsBelow || stepsAbove) return lines;
    final title = lines.indexWhere((l) => l.trim().isNotEmpty);
    final stepsAt = lines.indexWhere(PostLines.isStepsHeading, list + 1);
    final listed = lines.sublist(
      list + 1,
      stepsAt < 0 ? lines.length : stepsAt,
    );
    return [
      for (var i = 0; i < lines.length; i++)
        if (i > title &&
            i < list &&
            (_digit.hasMatch(lines[i])
                ? _isTalkWithNumber(lines[i], listed)
                : PostFoodWords.wordsOf(lines[i]).length >= _wordsInASentence))
          ''
        else
          lines[i],
    ];
  }

  static const _wordsInASentence = 6;
  static const _wordsInASentenceWithNumber = 4;

  /// A line above the list that says a number in a sentence: "Det här ger 18
  /// pannkakor", "Budgetvänlig bowl för 4 portioner under 100 kr". It is not
  /// a row when it does not open on an amount, does not end on one ("Mjölk,
  /// 2 dl", "Smör 50 g"; a number of portions is no amount of a food), has no
  /// measured food mid-line ("Dust with 2 tbsp flour"), and every food it
  /// names is already in [listed] (never masked by the title). The one
  /// exception is a generic yield/dish word ("pannkakor", "pancakes") in a
  /// sentence with no measured food.
  static bool _isTalkWithNumber(String line, List<String> listed) {
    if (PostFoodWords.wordsOf(line).length < _wordsInASentenceWithNumber ||
        PostLines.opensWithAmount.hasMatch(line) ||
        _linkOrAccount.hasMatch(line) ||
        _endsOnAmount(line) ||
        MeasuredFoods.of(line, unitsOnly: true).isNotEmpty) {
      return false;
    }
    return ReadingCover.foodsMissing(
      line,
      listed,
    ).every(_isYieldDishWord);
  }

  static bool _isYieldDishWord(String word) => _yieldDishWords.contains(word);

  static const _yieldDishWords = {
    'pannkaka', 'pannkakor', 'pancake', 'pancakes', //
    'bulle', 'bullar', 'bun', 'buns',
    'biff', 'biffar', 'kaka', 'kakor', 'cookie', 'cookies',
    'muffin', 'muffins', 'bowl', 'bowls', 'portion', 'portioner',
    'serving', 'servings',
  };

  static final _inParentheses = RegExp(r'\s*\([^)]*\)');

  static final _amountLast = RegExp(
    r'(?:,\s*(?:ca\.?\s*)?\p{N}[\p{N}.,/–-]*\s*\p{L}{0,8}|'
    r'[\p{N}½¼¾⅓⅔⅛]\s*(\p{L}{1,12}))\.?\s*$',
    unicode: true,
  );

  static const _yields = {
    'port', 'portion', 'portioner', 'pers', 'personer', 'servings', //
    'serving', 'people', 'persons',
  };

  static bool _endsOnAmount(String line) {
    final m = _amountLast.firstMatch(
      line.replaceAll(_inParentheses, '').trim(),
    );
    if (m == null) return false;
    final unit = m.group(1)?.toLowerCase();
    return unit == null ||
        (UnitDefinitions.isKnownUnit(unit) && !_yields.contains(unit));
  }

  static final _tipsHeading = RegExp(
    r'^[^\p{L}]*(?:(?:mina|våra|bästa|extra|några)\s+)*(?:tips|tricks)'
    r'(?:\s+(?:för|till|på|for|to)(?:\s+[^\s:.!?]+){1,4}|\s+(?:&|och|and)\s+tric?ks)?'
    r'\s*[:!]?[^\p{L}\p{N}]*$',
    caseSensitive: false,
    unicode: true,
  );

  /// The advice under a "Tips" heading, up to the next blank line or heading,
  /// a group's ("Sås:") included.
  /// It talks about foods and temperatures, and the rules took it for rows
  /// and steps. A row that opens with an amount stays.
  static List<String> _withoutTips(List<String> lines) {
    final kept = <String>[];
    var inTips = false;
    for (final line in lines) {
      if (_tipsHeading.hasMatch(line)) {
        inTips = true;
        kept.add('');
        continue;
      }
      if (line.trim().isEmpty ||
          line.trim().endsWith(':') ||
          PostLines.isHeading(line)) {
        inTips = false;
      }
      if (!inTips || PostLines.opensWithAmount.hasMatch(line)) kept.add(line);
    }
    return kept;
  }

  /// [title] without emojis, or as it was when nothing else is left of it.
  static String cleanTitle(String title) {
    final cleaned = title
        .replaceAll(_pictureJoiner, '')
        .replaceAll(_picture, ' ')
        .replaceAll(_emptyBrackets, ' ')
        .replaceAll(_whitespace, ' ')
        .replaceAll(_danglingSigns, '')
        .trim();
    return _wordSign.hasMatch(cleaned) ? cleaned : title.trim();
  }

  // Written out as ranges: the analyzer in CI calls the emoji properties
  // (\p{Extended_Pictographic}) an invalid expression.
  static const _pictures =
      r'\u{1F000}-\u{1F1E5}\u{1F200}-\u{1FAFF}\u{2600}-\u{27BF}'
      r'\u{2B00}-\u{2BFF}\u{2300}-\u{23FF}\u{2194}-\u{21AA}\u{25AA}\u{25AB}'
      r'\u{25B6}\u{25C0}\u{25FB}-\u{25FE}\u{203C}\u{2049}\u{2122}\u{2139}'
      r'\u{3030}\u{303D}\u{3297}\u{3299}\u{A9}\u{AE}';
  static const _flags = r'\u{1F1E6}-\u{1F1FF}';

  static final _picture = RegExp('[$_pictures$_flags]', unicode: true);

  static final _emptyBrackets = RegExp(r'\(\s*\)|\[\s*\]');

  // What turns "3" into a keycap picture, among others: the "3" is kept.
  static final _pictureJoiner = RegExp(r'[\uFE0F\u200D\u20E3]');
  static final _drawing = RegExp('[$_pictures]', unicode: true);
  static final _danglingSigns = RegExp(r'^[\s|•·–—-]+|[\s|•·–—-]+$');

  static final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// A row that only divides the text: "Recept", a lone broken character. It
  /// leaves an empty line, so the parts around it stay apart. A row of
  /// pictures may be a food ("🥜") and stays.
  static bool _saysNothing(String line) {
    if (line.trim().isEmpty) return false;
    if (!_letterOrDigit.hasMatch(line)) return !_drawing.hasMatch(line);
    if (_digit.hasMatch(line) || _linkOrAccount.hasMatch(line)) return false;
    return _recipeLabels.contains(PostFoodWords.wordsOf(line).join(' '));
  }

  static const _recipeLabels = {
    'recept', 'receptet', 'hela receptet', 'recipe', 'the recipe', //
    'full recipe', 'recept nedan', 'receptet nedan', 'hela receptet nedan',
    'recept längre ner', 'recept och ingredienser nedan',
    'recept och ingredienser längre ner', 'recipe below', 'full recipe below',
  };

  // "0:00 Intro", "[01:23] - Såsen", "1:02:03 Servering". The seconds have
  // two digits, so "1:1 vatten" is a proportion and not a time.
  static final _chapter = RegExp(
    r'^[^\w\såäö]*[(\[]?(?:\d{1,2}:)?\d{1,2}:[0-5]\d(?![\d:])[)\]]?'
    r'[\s\-–—:|.•►▶]*(.*)$',
    caseSensitive: false,
  );

  // "1:30 h i ugnen" is a cooking time.
  static final _timeUnit = RegExp(
    r'^(?:h|tim\w*|min\w*|sek\w*|sec\w*|hours?|hrs?)(?![\wåäö])',
    caseSensitive: false,
  );

  static String? _chapterLabel(String line) {
    final label = _chapter.firstMatch(line.trim())?.group(1)?.trim();
    return label == null || _timeUnit.hasMatch(label) ? null : label;
  }

  /// Every word of [label] is a word any video uses for its parts, or is
  /// said elsewhere in the text. An unknown word may be a food no list here
  /// knows, so it keeps the line.
  static bool _addsNothing(String label, Set<String> said) =>
      !_measured.hasMatch(label) &&
      PostFoodWords.wordsOf(label).every(
        (w) =>
            w.length < 2 ||
            PostJunkWords.chapterWords.contains(w) ||
            said.any((s) => _sameWord(w, s)),
      );

  static bool _sameWord(String a, String b) {
    if (a == b) return true;
    final (short, long) = a.length < b.length ? (a, b) : (b, a);
    return short.length >= 4 &&
        long.startsWith(short) &&
        _endings.contains(long.substring(short.length));
  }

  static const _endings = {
    'n', 'en', 'et', 't', 'na', 'er', 'ar', 'or', 'r', 's', 'es', //
    'erna', 'arna', 'orna',
  };

  static bool _isJunk(String line) {
    final text = line.trim();
    if (text.isEmpty) return false;
    if (_isOnlyHashtags(text) || _isPlace(text) || _handle.hasMatch(text)) {
      return true;
    }
    // Read without its links and account names: neither is an ingredient.
    final words = text.replaceAll(_linkOrAccount, ' ').trim();
    // "200 g @oatly" is an amount of something sold under that name.
    if (words != text && !_digit.hasMatch(words) && _onlyAccountLabels(words)) {
      return true;
    }
    if (!_copyright.hasMatch(text) &&
        !_follow.hasMatch(text) &&
        !RecipePlacePhrases.isElsewhere(text) &&
        !_isOnlyAboutTheVideo(text) &&
        !_discount.hasMatch(text)) {
      return false;
    }
    return !PostFoodWords.namesFood(text) &&
        !_measured.hasMatch(text) &&
        !_namesUnknownGoods(text) &&
        !_isSaidLikeAStep(text);
  }

  // "Mitt PS5-handle: annalagar".
  static final _handle = RegExp(
    r'^[^\p{L}\p{N}]*mitt\s+\S+-handle(?:\s+är)?\s*:?\s*\S+$',
    caseSensitive: false,
    unicode: true,
  );

  // "📍 Malmö, Sverige". A pin over an amount or a food may be a row.
  static bool _isPlace(String text) =>
      text.startsWith('\u{1F4CD}') &&
      !_digit.hasMatch(text) &&
      !PostFoodWords.namesFood(text);

  static final _copyright = RegExp(
    r'^[^\wåäö]*(?:©|copyright(?![a-zåäö])|all\s+rights\s+reserved)',
    caseSensitive: false,
  );

  // "Hope you enjoy! Whisk it all together." holds a step after the wish.
  static bool _isOnlyAboutTheVideo(String text) =>
      (_signOff.hasMatch(text) || _aboutWriter.hasMatch(text)) &&
      !_goesOn.hasMatch(text);

  static final _goesOn = RegExp(r'[.!?:;–—]\s*\p{L}', unicode: true);

  // Only at the start of a row: "Smaklig måltid", "Hoppas det smakar".
  static final _signOff = RegExp(
    r'^[^\wåäö]*(?:smaklig\s+måltid|hoppas\s+(?:att|det|du|ni)|'
    r'tack\s+för\s+att|vi\s+ses|vi\s+hörs|thanks?\s+(?:you\s+)?for\s+'
    r'(?:watching|reading)|(?:i\s+)?hope\s+you|see\s+you)(?![a-zåäö])',
    caseSensitive: false,
  );

  // "Jag heter Anna", "På min blogg finns mer", "Tips i beskrivningen".
  static final _aboutWriter = RegExp(
    r'(?<![a-zåäö])(?:i\s+(?:video)?beskrivningen|'
    r'in\s+the\s+description|jag\s+heter|mitt\s+namn\s+är|min\s+(?:blogg|kanal|'
    r'hemsida|kokbok)|mina\s+(?:sociala|andra)\s+(?:medier|videor|recept)|'
    r'my\s+name\s+is|my\s+(?:blog|channel|website|cookbook))(?![a-zåäö])',
    caseSensitive: false,
  );

  // "Vad är din favoritpasta?" A question is no ingredient, whatever food it
  // names. "Smör eller margarin?" opens on no question word and stays.
  static final _question = RegExp(
    r'^[^\wåäö]*(?:vad|vilken|vilket|vilka|vem|hur|what|which|who|how|'
    r'(?:har|gillar|brukar|älskar|vill|kommer)\s+(?:du|ni|någon)|'
    r'(?:have|do|did|are|would|will)\s+you)(?![a-zåäö])'
    r'[^.!?:]*\?[^\wåäö]*$',
    caseSensitive: false,
  );

  /// "What you need?" over a list is the list's heading, and the text parser
  /// loses rows without an amount when it goes. So a question stays when it is
  /// a heading the parser knows, or when something to eat follows it.
  static bool _isQuestionToViewers(List<String> lines, int at) {
    final text = lines[at].trim();
    if (!_question.hasMatch(text) || _digit.hasMatch(text)) return false;
    final lower = text.toLowerCase();
    if (RecipeSectionDetector.isInstructionHeader(lower) ||
        RecipeSectionDetector.isIngredientHeader(lower)) {
      return false;
    }
    final next = lines
        .skip(at + 1)
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    return _question.hasMatch(next) ||
        !_digit.hasMatch(next) && !PostFoodWords.namesFood(next);
  }

  static final _whitespace = RegExp(r'\s+');
  static final _wordSign = RegExp(r'[\wåäöéü]', caseSensitive: false);

  static final _hashtags = RegExp(
    r'^[^\wåäö#]*(?:#[\wåäöéü]+[^\wåäö#]*)+$',
    caseSensitive: false,
  );

  static bool _isOnlyHashtags(String text) =>
      text.contains('#') &&
      text
          .split(_whitespace)
          .every((t) => !_wordSign.hasMatch(t) || _hashtags.hasMatch(t));

  static final _linkOrAccount = RegExp(
    r'https?://\S+|www\.\S+|(?<![\wåäö])@[\w.]+',
    caseSensitive: false,
  );

  static final _digit = RegExp(r'\p{N}', unicode: true);

  static bool _onlyAccountLabels(String words) => PostFoodWords.wordsOf(
    words,
  ).every((w) => w.length < 2 || PostJunkWords.accountWords.contains(w));

  /// "Spara receptet så vet du …" names no dish.
  static bool isPlea(String line) => _follow.hasMatch(line);

  static final _follow = RegExp(
    r'(?<![a-zåäö])(?:följ\s+(?:mig|oss|med|gärna|kanalen|@|\S+\s+för\s+(?:fler|mer|nya))|prenumerera|'
    r'glöm\s+inte\s+att\s+(?:följa|gilla|prenumerera|spara|dela)|'
    r'gilla\s+(?:och|videon|inlägget)|tagga\s+(?:mig|oss|en\s+vän)|'
    r'spara\s+(?:inlägget|receptet|videon)|tryck\s+på\s+(?:klockan|gilla)|'
    r'follow\s+(?:me|us|for|along|@|\S+\s+for\s+(?:more|a\s+new|new|daily))|subscribe|like\s+(?:and|this\s+video)|'
    r'hit\s+(?:the\s+)?(?:bell|like)|turn\s+on\s+notifications|'
    r'tag\s+(?:me|us|a\s+friend)|save\s+this\s+(?:post|video|recipe))'
    r'(?![a-zåäö])',
    caseSensitive: false,
  );

  static final _discount = RegExp(
    r'(?<![a-zåäö])(?:rabattkod(?:en)?|rabatt|med\s+koden?|använd\s+koden?|'
    r'discount|coupon|promo\s*code|(?:use|with)\s+(?:my\s+)?code|'
    r'\d+\s*%\s*off)(?![a-zåäö])',
    caseSensitive: false,
  );

  // "15% off Oatly", "rabatt på Fazer": what is sold may be a food this
  // file's lists do not know, so an unknown name after "on"/"på" keeps it.
  static final _goods = RegExp(
    r'(?:rabatt\s+på|%\s+på|discount\s+on|%\s*off(?:\s+on)?|off\s+on)\s+'
    r'([a-zåäöéü]+)',
    caseSensitive: false,
  );

  static bool _namesUnknownGoods(String text) => _goods
      .allMatches(text.replaceAll(_linkOrAccount, ' '))
      .any((m) => !PostJunkWords.shopWords.contains(m.group(1)!.toLowerCase()));

  /// An amount, a time or a temperature: the line does more than advertise.
  static final _measured = RegExp(
    r'(?:\d|[½¼¾⅓⅔⅛])\s*(?:°|grad|dl|cl|ml|msk|tsk|krm|kg|hg|g|st|l|burk|'
    r'pkt|min|tim|sek|cups?|tbsp|tsp|oz|lbs?|degrees?|[cf])(?![a-zåäö])|'
    r'(?:\d|[½¼¾⅓⅔⅛])\s*(?:grad|min|tim|sek)|[½¼¾⅓⅔⅛]',
    caseSensitive: false,
  );

  // "Följ mig! Grädda tills gyllene." holds a step after the plea.
  static bool _isSaidLikeAStep(String text) => text
      .split(RegExp(r'(?<=[.!?])\s+|\s+[|•]\s+'))
      .any(
        (s) =>
            !_follow.hasMatch(s) &&
            !_discount.hasMatch(s) &&
            RecipeSectionDetector.instructionScore(s) >= 2,
      );

  // "2 msk #sojasås": the text parser removes hashtags, and here that would
  // take the food and leave the amount.
  static final _taggedFood = RegExp(
    r'((?:\d|[½¼¾⅓⅔⅛])\s*(?:[a-zåäö]{1,7}\.?\s+(?:[a-zåäö]+\s+)?)?)'
    r'#([\wåäöéü]+)',
    caseSensitive: false,
  );

  static String _withoutTagSigns(String line) =>
      line.replaceAllMapped(_taggedFood, (m) => '${m[1]}${m[2]}');
}
