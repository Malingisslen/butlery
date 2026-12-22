import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';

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
    final lines = text.split(RegExp(r'\r\n?|\n'));
    final chapters = {
      for (var i = 0; i < lines.length; i++)
        if (_chapterLabel(lines[i]) != null) i,
    };
    // One time at the start of a line can be anything; a list of them is a
    // video's chapters.
    if (chapters.length < 2) chapters.clear();

    final kept = <int, String>{
      for (var i = 0; i < lines.length; i++)
        if (!chapters.contains(i) && !_isJunk(lines[i]))
          i: _withoutTagSigns(lines[i]),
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
            _chapterWords.contains(w) ||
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
    if (_isOnlyHashtags(text)) return true;
    // Read without its links and account names: neither is an ingredient.
    final words = text.replaceAll(_linkOrAccount, ' ').trim();
    // "200 g @oatly" is an amount of something sold under that name.
    if (words != text && !_digit.hasMatch(words) && _onlyAccountLabels(words)) {
      return true;
    }
    if (!_follow.hasMatch(text) && !_discount.hasMatch(text)) return false;
    return !PostFoodWords.namesFood(text) &&
        !_measured.hasMatch(text) &&
        !_namesUnknownGoods(text) &&
        !_isSaidLikeAStep(text);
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
  ).every((w) => w.length < 2 || _accountWords.contains(w));

  static final _follow = RegExp(
    r'(?<![a-zåäö])(?:följ\s+(?:mig|oss|med|gärna|kanalen|@)|prenumerera|'
    r'glöm\s+inte\s+att\s+(?:följa|gilla|prenumerera|spara|dela)|'
    r'gilla\s+(?:och|videon|inlägget)|tagga\s+(?:mig|oss|en\s+vän)|'
    r'spara\s+(?:inlägget|receptet|videon)|tryck\s+på\s+(?:klockan|gilla)|'
    r'follow\s+(?:me|us|for|along|@)|subscribe|like\s+(?:and|this\s+video)|'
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
      .any((m) => !_shopWords.contains(m.group(1)!.toLowerCase()));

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

  static const _accountWords = {
    'instagram', 'insta', 'ig', 'tiktok', 'facebook', 'fb', 'youtube', //
    'pinterest', 'snapchat', 'twitter', 'threads', 'blogg', 'blog', 'hemsida',
    'website', 'web', 'webb', 'mail', 'email', 'mejl', 'e', 'min', 'mitt',
    'mina', 'my', 'och', 'and', 'på', 'on', 'följ', 'follow', 'mig', 'me',
    'oss', 'us', 'kontakt', 'contact', 'kanal', 'channel', 'konto',
  };

  static const _shopWords = {
    'allt', 'hela', 'din', 'ditt', 'dina', 'första', 'köp', 'köpet', //
    'beställning', 'beställningen', 'everything', 'your', 'the', 'first',
    'order', 'all', 'any', 'site', 'sitewide', 'with', 'using', 'at', 'when',
    'use', 'code', 'discount', 'med', 'hos', 'sortimentet', 'valfri', 'on',
  };

  static const _chapterWords = {
    // Swedish.
    'intro', 'introduktion', 'inledning', 'hej', 'välkommen', 'välkomna', //
    'start', 'början', 'slut', 'slutet', 'avslutning', 'sammanfattning',
    'tack', 'outro', 'ingredienser', 'ingredienserna', 'tillagning',
    'tillagningen', 'förberedelse', 'förberedelser', 'recept', 'receptet',
    'instruktioner', 'steg', 'servering', 'servera', 'uppläggning',
    'provsmakning', 'smakprov', 'smakar', 'smaka', 'resultat', 'resultatet',
    'tips', 'trix', 'bonus', 'förvaring', 'utrustning', 'redskap', 'reklam',
    'gör', 'göra', 'så', 'här', 'hur', 'man', 'vad', 'är', 'och', 'med',
    'du',
    'ni',
    'av',
    'på',
    'för',
    'till',
    'den',
    'det',
    'de',
    'vi',
    'jag',
    'en',
    'ett',
    'dags', 'nu', 'klart', 'färdig', 'färdigt', 'del', 'allt', 'ihop',
    'steka', 'stekning', 'koka', 'kokning', 'baka', 'bakning', 'grädda',
    'gräddning', 'blanda', 'skära', 'hacka', 'montera', 'montering', 'knåda',
    'knådning', 'jäsning', 'jäsa', 'vila', 'ugnen', 'forma', 'formning',
    // English.
    'the', 'an', 'to', 'of', 'in', 'on', 'for', 'with', 'how', 'what',
    'is', 'my', 'your', 'our', 'it', 'this', 'and', 'or', 'we', 'you',
    'welcome', 'introduction', 'overview', 'ingredients', 'ingredient',
    'recipe', 'method', 'directions', 'instructions', 'step', 'steps',
    'prep', 'preparation', 'preparing', 'prepare', 'making', 'make',
    'cooking', 'cook', 'baking', 'bake', 'frying', 'fry', 'boiling', 'boil',
    'mixing', 'mix', 'cutting', 'cut', 'chopping', 'chop', 'slicing',
    'adding', 'add', 'assembling', 'assembly', 'assemble', 'kneading',
    'knead', 'resting', 'rest', 'proofing', 'shaping', 'shape', 'plating',
    'serving', 'serve', 'tasting', 'taste', 'test', 'final', 'result',
    'results', 'tip', 'tricks', 'storage', 'storing', 'equipment', 'tools',
    'sponsor', 'ad', 'end', 'ending', 'conclusion', 'thanks', 'thank',
    'bye', 'first', 'second', 'last', 'next', 'part', 'everything', 'all',
    'together', 'let', 'cool', 'cooling', 'oven', 'pan',
  };
}
