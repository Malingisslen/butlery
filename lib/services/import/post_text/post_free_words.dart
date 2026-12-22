import 'package:butlery/services/import/post_text/post_food_tokens.dart';

/// The words [PostFreeClaims] knows for taking a claim such as "nötfri" back.
abstract final class PostFreeWords {
  static const crosses = {
    '❌', '✗', '✘', '🚫', '⛔', '✖', '✕', '❎', '👎', '🙅', //
  };

  /// "Nej", "neeej", "nänä", "nope": these are only ever an answer.
  static final plainNo = RegExp(
    r'^(?:(?:ne+j+(?:då|men)?|nä+e?|nix+|nä+pp+|nepp+|nja+e?|no+pe+s?|na+h+)-?)+$|'
    r'^(?:nay|noo+|negativt?|negative)$',
  );

  static final _doubt = RegExp(
    '^(?:knappast|knappt|nästan|sällan|hardly|barely|rarely|almost|nearly|'
    'ifrån|tyvärr|dessvärre|beklagar|sadly|unfortunately|sorry|kanske|'
    'osäkert?|oklart|tveksamt|förlåt|ledsen|afraid|alas|regrettably|omöjligt|'
    r'beror|depends|depending|ingetdera|ingendera|maybe|perhaps|unsure|unlikely|impossible|unable)$',
  );

  /// These govern the word after them: "no fuss gluten free bread".
  static const determiners = {
    'no', 'ingen', 'inga', 'inget', 'ingenting', 'varken', 'none', 'nothing', //
    'neither', 'nor', 'non', 'nowhere',
  };

  /// A no or a doubt that never says that the next word is not there. "Nej
  /// mandel i botten" and "sadly almonds" tell of almonds.
  static bool isAnswer(String word) =>
      crosses.contains(word) || plainNo.hasMatch(word) || _doubt.hasMatch(word);

  static bool isNegation(String word) =>
      isAnswer(word) ||
      determiners.contains(word) ||
      PostFoodTokens.isNot(word);

  /// "Ja, om du byter smöret", "yes, except the butter". Only [_mild] words
  /// may come before an "if", since "ja, och goda om man är trött" is a yes.
  static bool isConditional(List<String> afterYes) {
    if (afterYes.any(_except.contains)) return true;
    for (var i = 0; i < afterYes.length; i++) {
      if (_except.contains(
        '${afterYes[i]} ${afterYes.elementAtOrNull(i + 1)}',
      )) {
        return true;
      }
    }
    final first = afterYes.where((w) => !_mild.contains(w)).firstOrNull;
    return const {
      'om', 'ifall', 'såvida', 'förutsatt', 'if', 'unless', 'provided', //
    }.contains(first);
  }

  static const _except = {
    'förutom', 'utom', 'except', 'apart from', 'aside from', 'other than', //
    'så länge', 'as long',
  };
  static const _mild = {
    ',', '-', '–', '—', '(', '…', 'men', 'but', 'fast', 'though', 'bara', //
    'endast', 'only', 'helt', 'det', 'den', 'it', 'is', 'är', 'går', 'can',
    'be', 'dock',
  };

  static bool isYes(String word) => const {
    'ja', 'jo', 'japp', 'jajamän', 'jajamensan', 'yes', 'yep', 'yup', //
    'yeah',
  }.contains(word);

  /// What settles a question only when no "no" is beside it: "absolut!", but
  /// not "absolut inte" or "✅ inte helt".
  static bool isAssent(String word) =>
      isYes(word) ||
      const {
        '✅', '✔', '☑', '👍', 'klart', 'självklart', 'såklart', 'givetvis', //
        'absolut', 'absolutely', 'definitely', 'sure', 'course',
      }.contains(word);

  static const _degree =
      r'helt|hel|riktigt|direkt|fullt|totalt|strikt|tekniskt|alltid|ens|alls|'
      r'längre|precis|exakt|säkert|garanterat|egentligen|heller|så|även|nära|'
      r'det minsta|ett dugg|på något (?:sätt|vis)|'
      r'\p{L}*(?:ständigt|vis|procentigt|ligen)|\p{N}|%|-|procent|percent|'
      r'\p{L}{2,}ly|quite|always|even|yet|certified|in fact|at all|very|that|'
      r'so|an?|by any means|close to|near';

  /// Words that say how much, and with them a "not" is about the claim
  /// whatever stands around: "inte helt nötfri", "not even close to".
  static final onlyDegree = RegExp(
    '^(?:$_degree)(?: (?:$_degree))*\$',
    unicode: true,
  );

  /// Words that may open "obs ej nötfri" and "dock inte nötfri".
  static const opens = {
    'dock', 'obs', 'och', 'and', 'samt', 'though', 'however', 'still', //
    'varning', 'warning', 'note', 'notera', 'men', 'but',
  };
}
