/// Binds a trailing bare allergy statement ("ingen kiwi, jag är allergisk",
/// "ingen kiwi, Lisa är allergisk", "no kiwi, I'm allergic") to the single
/// refused food right before it, and rewrites English allergy statements
/// ("allergic to X", "no X, I am allergic") so the parser gives them the same
/// protection as "tål inte X" without touching ordinary "no soy" doubts.
/// Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/parser/global_extractor.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';
import 'package:butlery/services/menu/parser/wish_phrasing.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/shopping/shopping_dietary_hints.dart';

/// One food item refused by [extractAllergenNegations], positioned in the
/// working string it scanned.
typedef RefusedSpan = ({
  String token,
  String? allergen,
  int start,
  int end,
});

const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';

const _allergyAdjective =
    r'(?:allergisk[a]?|allergic|intolerant[a]?|överkänslig[a]?|overkanslig[a]?|hypersensitive)';
const _pronounObject = r'(?:den|det|dem|dom|it|them)';
const _connector =
    r'(?:då|eftersom|för\s+att|pga|på\s+grund\s+av|because|since|as)';
const _selfSubject = r"(?:(?:jag|i)\s+(?:är|blir|am)|i['’]?m)";
const _otherSubject =
    r'(?:(?:vi|han|hon|hen|de|dom|man|en|nån|någon|barnen|barnet|we|he|she|they|someone|somebody|'
    r"(?:min|mitt|mina|vår|vårt|våra|my|our)\s+[a-zåäö]+|[a-zåäö]+)\s+(?:är|blir|is|are)|we['’]?re)";

/// "Väldigt allergisk", "jätteallergisk": how allergic, never whether.
const _degree =
    r'(?:(?:väldigt|mycket|jätte|super|svårt|starkt|gravt|kraftigt|extremt|också|även|ju|nämligen|'
    r'very|severely|really|highly|also)\s+)*';
const _degreePrefix = r'(?:jätte|super|mega)?';

const _bareAllergyClause =
    '(?:(?:(?<self>$_selfSubject)|(?<other>$_otherSubject)|(?:är|blir|is|are))\\s+)?'
    '$_degree(?<word>$_degreePrefix$_allergyAdjective)'
    '(?:\\s+(?:mot|för|to)\\s+(?<obj>$_pronounObject))?';

/// "Pga allergi", "allergi": a reason for the food before it.
const _bareAllergyNoun =
    r'(?<noun>allergi|överkänslighet|intolerans|allergy|intolerance)';

final _bareAllergyClauseRe = RegExp(
  '^\\s*(?:(?:$_connector|för)\\s+)?$_bareAllergyClause\\s*\$|'
  '^\\s*(?:(?:$_connector|due\\s+to|because\\s+of)\\s+(?:(?:en|an)\\s+)?)?$_bareAllergyNoun\\s*\$',
  caseSensitive: false,
);

/// Where "ingen kiwi för jag är allergisk" goes over to its reason.
final _reasonStartsRe = RegExp(
  '\\s+(?=(?:$_connector|för|due\\s+to|because\\s+of)\\s+'
  '[^,;.!?\\n()–—]*(?:$_allergyAdjective|allergi|överkänslighet|intolerans|allergy|intolerance)'
  '\\s*(?:\$|[,;.!?\\n()–—]))',
  caseSensitive: false,
);

/// Pronouns that point back to a food already named in the wish.
const backRefPronouns = {'den', 'det', 'dem', 'dom', 'it', 'them'};

/// Whether a bare allergy-clause subject word starts at [cursor] inside [text].
bool startsAllergyClause(String text, int cursor) =>
    _startsAllergyRe.hasMatch(text.substring(cursor));

final _startsAllergyRe = RegExp(
  '^(?:(?:$_connector|för|due\\s+to|because\\s+of)\\s+)?'
  '(?:(?:$_selfSubject|$_otherSubject|(?:är|blir|is|are))\\s+)?'
  '$_degree(?:$_degreePrefix$_allergyAdjective|allergi|intolerans|celiaki|allergy)$_r',
  caseSensitive: false,
);

/// Rewrites English `"allergic to X"` -> `"allergisk mot X"` and
/// `"no/without X,|. |(...) I am allergic"` -> `"utan X, ..."` BEFORE
/// [normalize] strips `.!?`, so sentence stops and parentheses stay intact and
/// negated statements (`"I am not allergic to peanuts"`) are never rewritten.
String rewriteEnglishAllergyPhrasing(String raw) {
  var s = raw;
  final hasPositiveBare = _bareEnglishWordRe
      .allMatches(s)
      .any((m) => !_precededByNegationOrPast(s, m.start));
  if (hasPositiveBare) {
    s = s.replaceAllMapped(_enNoBeforeAllergyRe, (m) => 'utan ${m.group(1)}, ');
  }
  s = s.replaceAllMapped(_englishAllergicToRe, (m) {
    if (_precededByNegationOrPast(s, m.start)) return m.group(0)!;
    final rawTarget = m.group(1)!.trim();
    if (_pronounOnlyRe.hasMatch(rawTarget)) return m.group(0)!;
    final items = rawTarget.replaceAllMapped(
      _enJoinerRe,
      (j) => j.group(1)!.toLowerCase() == 'and' ? 'och' : 'eller',
    );
    final after = m.end < s.length ? s.substring(m.end) : '';
    final comma = RegExp(r'^\s*[.!?]').hasMatch(after) ? ',' : '';
    return ' allergisk mot $items$comma';
  });
  return s;
}

bool _precededByNegationOrPast(String text, int at) =>
    _negOrPastBeforeRe.hasMatch(text.substring(0, at));

final _negOrPastBeforeRe = RegExp(
  '$_l(?:not|never|no|neither|nor|isn[\'’]?t|aren[\'’]?t|wasn[\'’]?t|weren[\'’]?t|'
  'was|were|var|inte|ej)\\s*\$|'
  '$_l(?:(?:i|we|he|she|they)\\s+(?:am|are|is|was|were)|i[\'’]m|we[\'’]re)\\s+'
  '(?:not|never)\\s*\$',
  caseSensitive: false,
);

final _englishAllergicToRe = RegExp(
  '$_l(?:(?:i|we|he|she|they)\\s+(?:am|are|is)\\s+|i[\'’]m\\s+|we[\'’]re\\s+|'
  '(?:my\\s+[a-zåäö]+|[a-zåäö]+)\\s+is\\s+)?'
  '(?:allergic|intolerant|hypersensitive)\\s+to\\s+([^,;\\n.!?()]+)',
  caseSensitive: false,
);
final _enJoinerRe = RegExp('$_l(and|or)$_r', caseSensitive: false);
final _bareEnglishWordRe = RegExp(
  '$_l(?:allergic|intolerant|hypersensitive)$_r(?!\\s+to\\s+(?!$_pronounObject$_r))',
  caseSensitive: false,
);
final _enNoBeforeAllergyRe = RegExp(
  '$_l(?:no|without)\\s+([^,;\\n.!?()]+?)(?=\\s*[.,;!?\\n(]+\\s*(?:$_connector\\s+)?'
  '(?:(?:$_selfSubject|$_otherSubject|(?:är|blir|is|are))\\s+)?'
  '(?:allergic|intolerant|hypersensitive|$_allergyAdjective))',
  caseSensitive: false,
);

/// Drops doubts and `notUnderstood` entries produced solely by a trailing bare
/// allergy clause when it unambiguously binds to the single refused food before
/// it. Existing [globalAllergenAvoid] and [globalExcludedTags] stay intact.
({List<AllergyDoubt> doubts, List<String> notUnderstood})
resolveTrailingAllergy({
  required String originalPrompt,
  required String working,
  required List<RefusedSpan> refusedSpans,
  required List<AllergyDoubt> doubts,
  required List<String> notUnderstood,
  required Lexicon lexicon,
}) {
  final cleanedDoubts = _withoutEnglishNotDoubt(originalPrompt, doubts);
  if (cleanedDoubts.isEmpty || refusedSpans.length != 1) {
    return (doubts: cleanedDoubts, notUnderstood: notUnderstood);
  }
  final refused = refusedSpans.single;
  final foldedNouns = DeniedFood.allergenNouns(lexicon);
  final clauses = _clausesOf(originalPrompt);
  if (clauses.isEmpty) {
    return (doubts: cleanedDoubts, notUnderstood: notUnderstood);
  }

  final keptDoubts = List<AllergyDoubt>.from(cleanedDoubts);
  final keptUnread = List<String>.from(notUnderstood);
  var changed = false;

  for (final clause in clauses) {
    final bare = _matchBareClause(clause, foldedNouns);
    if (bare == null) continue;
    if (!_bindsToRefused(
      originalPrompt: originalPrompt,
      working: working,
      clause: clause,
      bare: bare,
      refused: refused,
      foldedNouns: foldedNouns,
      lexicon: lexicon,
    )) {
      continue;
    }
    changed |= _dropClauseEntries(
      bare: bare,
      clause: clause,
      doubts: keptDoubts,
      notUnderstood: keptUnread,
    );
  }

  return changed
      ? (doubts: keptDoubts, notUnderstood: keptUnread)
      : (doubts: cleanedDoubts, notUnderstood: notUnderstood);
}

final _enNotBeforeAllergyRe = RegExp(
  '(?:$_l(?:am|is|are|was|were)\\s+|i[\'’]m\\s+|we[\'’]re\\s+|^\\s*|[,;.!?\\n]\\s*)'
  'not(?=\\s+(?:allergic|intolerant|hypersensitive)$_r)',
  caseSensitive: false,
);
final _anyNotWordRe = RegExp('${_l}not$_r', caseSensitive: false);

/// Drops a bogus `phrase == 'not'` doubt (Swedish `'not'` = `'nöt'`) when every
/// `'not'` in [originalPrompt] is English `"not allergic/intolerant"`, while
/// preserving Swedish `"not allergi"` and `"utan not"`.
List<AllergyDoubt> _withoutEnglishNotDoubt(
  String originalPrompt,
  List<AllergyDoubt> doubts,
) {
  if (!doubts.any((d) => d.phrase == 'not')) return doubts;
  final allNots = _anyNotWordRe.allMatches(originalPrompt).length;
  final enNots = _enNotBeforeAllergyRe.allMatches(originalPrompt).length;
  if (allNots == 0 || enNots < allNots) return doubts;
  return [
    for (final d in doubts)
      if (d.phrase != 'not') d,
  ];
}

/// Returns tracked profile allergen keys that the user explicitly attributed to
/// **themselves** (`"jag är allergisk"`, `"I am allergic"`, `"I'm allergic"`).
/// Never offers someone else's allergy or an unrelated compound allergen
/// (`"laktosfri meny, ingen kiwi, jag är allergisk"` -> `{}`).
Set<String> selfAllergensToOffer(
  String originalPrompt,
  ParsedMenuRequest parsed,
  Lexicon lexicon,
) {
  if (parsed.trace.allergyDoubts.isNotEmpty ||
      parsed.globalAllergenAvoid.isEmpty) {
    return const {};
  }
  final lower = originalPrompt.toLowerCase();
  if (_negatedOrPastSelfRe.hasMatch(lower)) return const {};

  final foldedNouns = DeniedFood.allergenNouns(lexicon);
  final offered = <String>{};

  // Case 1: explicit "jag är allergisk mot X" / "I am allergic to X".
  for (final m in _selfAllergicToRe.allMatches(lower)) {
    final target = m.group(1)!.trim();
    if (_pronounOnlyRe.hasMatch(target)) continue;
    for (final word in WishText.tokens(target)) {
      final key =
          lexicon.of(LexiconCategory.allergenNounStems)[word] ??
          DeniedFood.allergenNamed(WishText.fold(word), foldedNouns);
      if (_isOfferable(key) && parsed.globalAllergenAvoid.contains(key)) {
        offered.add(key!);
      }
    }
  }

  // Case 2: bare self-allergy clause ("inga nötter, jag är allergisk") — tied
  // strictly to the RefusedSpan.allergen that the bare clause bound to.
  if (offered.isEmpty) {
    final bound = _selfBoundRefusedAllergen(originalPrompt, lexicon);
    if (_isOfferable(bound) && parsed.globalAllergenAvoid.contains(bound)) {
      offered.add(bound!);
    }
  }

  return offered;
}

String? _selfBoundRefusedAllergen(String originalPrompt, Lexicon lexicon) {
  final foldedNouns = DeniedFood.allergenNouns(lexicon);
  final clauses = _clausesOf(originalPrompt);
  final bareClauses = [
    for (final c in clauses)
      if (_matchBareClause(c, foldedNouns) case final bare?) (c, bare),
  ];
  if (bareClauses.isEmpty ||
      !bareClauses.any((e) => e.$2.isSelf) ||
      bareClauses.any((e) => !e.$2.isSelf)) {
    return null;
  }

  final en = rewriteEnglishAllergyPhrasing(originalPrompt);
  var working = WishText.joinEndings(normalize(WishText.readSigns(en)));
  working = stripSpokenFillers(working);
  working = stripPolitePreamble(
    working,
    lexicon.of(LexiconCategory.politePreamble).keys,
  );
  working = rewriteWishPhrasing(working, lexicon);

  final spans = <RefusedSpan>[];
  extractAllergenNegations(
    working,
    lexicon,
    <String>{},
    <String>{},
    <TraceEntry>[],
    refusedSpans: spans,
  );
  if (spans.length != 1) return null;
  final refused = spans.single;
  if (refused.allergen == null) return null;

  for (final (clause, bare) in bareClauses) {
    if (bare.isSelf &&
        _bindsToRefused(
          originalPrompt: originalPrompt,
          working: working,
          clause: clause,
          bare: bare,
          refused: refused,
          foldedNouns: foldedNouns,
          lexicon: lexicon,
        )) {
      return refused.allergen;
    }
  }
  return null;
}

bool _bindsToRefused({
  required String originalPrompt,
  required String working,
  required String clause,
  required _BareClause bare,
  required RefusedSpan refused,
  required Map<String, String> foldedNouns,
  required Lexicon lexicon,
}) {
  final inWorking = _locateInWorking(working, clause, bare);
  if (inWorking == null || inWorking <= refused.start) return false;

  final lowerPrompt = originalPrompt.toLowerCase();
  final clauseAt = lowerPrompt.lastIndexOf(clause);
  final foodAt = clauseAt < 0
      ? -1
      : lowerPrompt.substring(0, clauseAt).lastIndexOf(refused.token);

  final betweenWorking = working.substring(refused.end, inWorking);
  final betweenOriginal = (clauseAt >= 0 && foodAt >= 0)
      ? lowerPrompt.substring(foodAt + refused.token.length, clauseAt)
      : '';
  return !_containsFood(betweenWorking, foldedNouns, lexicon) &&
      !_containsFood(betweenOriginal, foldedNouns, lexicon);
}

final _negatedOrPastSelfRe = RegExp(
  '$_l(?:jag|i)\\s+(?:var|was)\\s+(?:allergisk|allergic)|'
  '$_l(?:jag|i)(?:\\s+(?:är|am)|[\'’]m)\\s+(?:inte|ej|not|never)\\s+(?:allergisk|allergic)|'
  '$_l(?:förut|inte\\s+längre|anymore)$_r',
);

final _selfAllergicToRe = RegExp(
  '$_l(?:jag\\s+är|i\\s+am|i[\'’]m)\\s+'
  '(?:allergisk|intolerant|överkänslig|overkanslig|allergic|hypersensitive)'
  '\\s+(?:mot|för|to)\\s+([^,;\\n.!?()]+)',
);

final _pronounOnlyRe = RegExp('^$_pronounObject\$');

bool _isOfferable(String? key) =>
    key != null &&
    AllergenPreferenceOptions.allergens.containsKey(key) &&
    !ShoppingDietaryHints.ignoredKeys.contains(key);

typedef _BareClause = ({bool isSelf, String word, String? obj, String raw});

List<String> _clausesOf(String prompt) => [
  for (final part in prompt.split(RegExp(r'[,;.!?\n()–—]+')))
    for (final clause in part.split(_reasonStartsRe))
      if (clause.trim().isNotEmpty) clause.trim().toLowerCase(),
];

const _nonFoodFirstWords = {
  'jag', 'vi', 'han', 'hon', 'hen', 'de', 'dom', 'i', 'we', 'he', 'she', //
  'they', 'min', 'mitt', 'mina', 'vår', 'vårt', 'våra', 'my', 'our', 'då',
  'eftersom', 'pga', 'because', 'since', 'as', 'är', 'blir', 'is', 'are',
};

_BareClause? _matchBareClause(String clause, Map<String, String> foldedNouns) {
  final m = _bareAllergyClauseRe.firstMatch(clause);
  if (m == null) return null;
  final firstWord = RegExp(r'[a-zåäö]+').firstMatch(clause)?.group(0);
  if (firstWord != null &&
      !_nonFoodFirstWords.contains(firstWord) &&
      PlainWish.isFood(WishText.fold(firstWord), foldedNouns)) {
    return null;
  }
  return (
    isSelf: m.namedGroup('self') != null,
    word: (m.namedGroup('word') ?? m.namedGroup('noun'))!,
    obj: m.namedGroup('obj'),
    raw: clause,
  );
}

int? _locateInWorking(String working, String clause, _BareClause bare) {
  final full = working.indexOf(clause);
  if (full >= 0) return full;
  final wordAt = RegExp(
    '$_l${RegExp.escape(bare.word)}$_r',
  ).firstMatch(working);
  return wordAt?.start;
}

const _nonFoodBetween = {
  'den', 'det', 'dem', 'dom', 'it', 'them', 'och', 'eller', 'samt', 'men', //
  'jag', 'vi', 'är', 'blir', 'min', 'mitt', 'mina', 'vår', 'vårt', 'våra',
  'my', 'our', 'gäst', 'son', 'dotter', 'barn', 'man', 'fru', 'sambo',
  'kompis', 'vän', 'guest', 'då', 'eftersom', 'pga', 'because', 'since',
  'för', 'att', 'i', 'am', 'is', 'are', 'på', 'grund', 'av', 'väldigt',
  'mycket', 'svårt', 'starkt', 'gravt', 'kraftigt', 'extremt', 'också', 'även',
  'ju', 'nämligen', 'very', 'severely', 'really', 'highly', 'also',
};

const _reasonWords = {
  'för',
  'att',
  'då',
  'eftersom',
  'pga',
  'på',
  'grund',
  'av',
};

bool _containsFood(
  String text,
  Map<String, String> foldedNouns,
  Lexicon lexicon,
) {
  for (final token in WishText.tokens(text)) {
    final folded = WishText.fold(token);
    if (folded.length < 2 ||
        _nonFoodBetween.contains(token) ||
        _nonFoodBetween.contains(folded)) {
      continue;
    }
    if (lexicon.of(LexiconCategory.allergenNounStems).containsKey(token) ||
        lexicon.of(LexiconCategory.formatStems).containsKey(token) ||
        PlainWish.isFood(folded, foldedNouns)) {
      return true;
    }
  }
  return false;
}

bool _dropClauseEntries({
  required _BareClause bare,
  required String clause,
  required List<AllergyDoubt> doubts,
  required List<String> notUnderstood,
}) {
  final clauseTokens = WishText.tokens(clause).toSet();
  bool belongsToClause(String text, {bool ofReason = false}) {
    final clean = text.replaceAll(RegExp(r'[()\[\]]'), '').trim().toLowerCase();
    if (clean.isEmpty) return false;
    final tokens = WishText.tokens(clean);
    if (tokens.isEmpty) return false;
    if (ofReason && tokens.every(_reasonWords.contains)) {
      return tokens.every(clauseTokens.contains);
    }
    if (!tokens.contains(bare.word) &&
        !(bare.obj != null && tokens.contains(bare.obj))) {
      return false;
    }
    return tokens.every(clauseTokens.contains);
  }

  final beforeDoubts = doubts.length;
  doubts.removeWhere((d) => belongsToClause(d.phrase));
  notUnderstood.removeWhere((said) => belongsToClause(said, ofReason: true));
  return doubts.length < beforeDoubts;
}
