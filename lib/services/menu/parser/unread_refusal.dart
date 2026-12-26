/// What the week's wish left unread that may say no to a food. The app asks
/// about it instead of making a menu that serves the food (BUT-2652).
/// Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/plain_words.dart';
import 'package:butlery/services/search/refusal_reader.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/risk_slip.dart';
import 'package:butlery/services/search/side_food.dart';
import 'package:butlery/services/search/wish_text.dart';

final _wordsRe = RegExp(r'[a-zåäö]+');

/// Adds a doubt for each part of the wish [text] that may refuse something the
/// parser did not keep out:
///
/// - a word shaped like an allergy ("räkfritt", "sesamallergiker"),
/// - an allergen a no before it did not reach ("utan lök, en massa nötter"),
///   or, when the wish [keepsOut] an allergen, a food that is rarely wished for
///   beside it ("smör, nötallergi"),
/// - a food with a word beside it that may say no ("räkor utgår"),
/// - a misspelled food among those [leftOut], which matches no ingredient as
///   it is written ("utan räkkor"),
/// - a word a slip hides the allergy or the no in ("glutefnritt",
///   "utannötter").
///
/// An allergen with none of them ("3 middagar med fisk") is a wish the app
/// cannot read yet, not a doubt.
void addUnreadRefusals(
  String text,
  List<String> unreadParts,
  Lexicon lexicon,
  List<AllergyDoubt> doubts, {
  required bool Function(String word) afterNo,
  required bool keepsOut,
  required Set<String> leftOut,
}) {
  final nouns = lexicon.of(LexiconCategory.allergenNounStems);
  final folded = DeniedFood.allergenNouns(lexicon);
  final slip = RiskSlip(lexicon);
  final newDay = _changesDay(text, lexicon);
  final notUnderstood = _withNoBeside(
    text,
    unreadParts,
    lexicon,
    newDay: newDay,
    isFood: (word) =>
        PlainWish.isFood(word, folded) || slip.near(word).isNotEmpty,
    isRisk: (word) =>
        PlainWish.isRiskFood(word, folded) || slip.near(word).isNotEmpty,
  );
  final beside = {if (keepsOut) ..._rarelyWishedIn(text, lexicon, folded)};
  for (final entry in notUnderstood) {
    for (final m in _wordsRe.allMatches(entry)) {
      final word = m.group(0)!;
      final allergen = nouns[word] ?? inflectedAllergenNoun(word, lexicon);
      final glued = slip.gluedNo(WishText.fold(word));
      final slipped = slip.nearAllergyWord(WishText.fold(word));
      final doubted =
          glued != null ||
          slipped != null ||
          looksLikeAllergyWord(word) ||
          ((allergen != null || slip.near(WishText.fold(word)).isNotEmpty) &&
              afterNo(word)) ||
          (RiskSlip.isYoungNo(text, word) &&
              PlainWish.isRiskFood(WishText.fold(word), folded)) ||
          beside.contains(word);
      if (!doubted) continue;
      if (doubts.any((d) => d.phrase.contains(word))) continue;
      doubts.add(
        AllergyDoubt(
          phrase: word,
          suggestedAllergen:
              allergen ??
              allergenFreeKey(word, lexicon) ??
              (glued == null ? null : slip.allergenOf([glued])) ??
              slipped ??
              suggestAllergen(word, lexicon),
        ),
      );
    }
  }

  for (final word in leftOut) {
    final typed = WishText.fold(word);
    // "utan mandl" already keeps the nuts out.
    final kept = DeniedFood.allergenNamed(typed, folded);
    if (kept != null && !DeniedFood.isNoAllergen(kept)) continue;
    final foods = {...slip.near(typed), ?slip.startOf(typed)};
    // "utan ägg och glutefnritt".
    final slipped = slip.nearAllergyWord(typed);
    if (slipped == null && foods.isEmpty && !PlainWish.isNearRiskFood(typed)) {
      continue;
    }
    if (doubts.any((d) => d.phrase.contains(word))) continue;
    doubts.add(
      AllergyDoubt(
        phrase: word,
        suggestedAllergen: slipped ?? slip.allergenOf(foods),
      ),
    );
  }

  bool isRisk(String word) => PlainWish.isRiskFood(WishText.fold(word), folded);
  bool isFood(String word) => PlainWish.isFood(WishText.fold(word), folded);
  // "jprdnötter är förbjudet" is asked about as the same words with the food
  // it slipped from would be.
  final slips = {
    for (final word in WishText.tokens(text))
      if (!isFood(word)) word: slip.near(WishText.fold(word)),
  }..removeWhere((_, near) => near.isEmpty);
  final before = doubts.length;
  for (final entry in notUnderstood) {
    for (final MapEntry(key: word, value: near) in slips.entries) {
      // Three letters lie near too much to ask about on their own.
      if (word.length < 4 || !WishText.tokens(entry).contains(word)) continue;
      if (doubts.any(
        (d) => entry.contains(d.phrase) || d.phrase.contains(entry),
      )) {
        break;
      }
      // The no can stand in another part: "5 middagar tan mjökl".
      final meant = notUnderstood.join(' ').replaceAll(word, near.first);
      if (!_mayRefuse(meant, lexicon, newDay: newDay)) continue;
      // A yes puts "utan soja" in place of the whole entry, so another food in
      // it would be forgotten.
      final only = slips.length == 1 && !WishText.tokens(text).any(isFood);
      doubts.add(
        AllergyDoubt(
          phrase: entry,
          suggestedAllergen: only ? slip.allergenOf(near) : null,
        ),
      );
    }
  }
  // "fsik och sohja ger mig besvär" is read in two parts, and only the last
  // one says no.
  if (doubts.length > before) {
    final unread = notUnderstood.expand(WishText.tokens).toSet();
    for (final MapEntry(key: word, value: near) in slips.entries) {
      if (!unread.contains(word)) continue;
      if (doubts.any((d) => d.phrase.contains(word))) continue;
      doubts.add(
        AllergyDoubt(phrase: word, suggestedAllergen: slip.allergenOf(near)),
      );
    }
  }

  final foods = WishText.tokens(text).where(isFood).toSet();
  if (foods.isEmpty) return;
  // "Räkor, ta bort dem" leaves out "dem", which no recipe holds, and the
  // parser drops the "nej" of "räkor, nej".
  if (_saysNoAlone(text, lexicon) || leftOut.any(_pointsBack)) {
    final unread = notUnderstood.expand(WishText.tokens).toSet();
    for (final word in foods) {
      if (leftOut.contains(word)) continue;
      if (afterNo(word) && !unread.contains(word)) continue;
      if (doubts.any((d) => d.phrase.contains(word))) continue;
      doubts.add(
        AllergyDoubt(
          phrase: word,
          suggestedAllergen:
              nouns[word] ?? inflectedAllergenNoun(word, lexicon),
        ),
      );
    }
  }
  final turnedDown = _turnedDownIn(text, folded);
  // The parser cuts "hellre kyckling än räkor" in pieces, and the piece with
  // the food then says nothing about it.
  final more = PlainWish.unknownIn(_withoutHarmless(text, lexicon), lexicon);
  final saysMore = more != null;
  for (final entry in notUnderstood) {
    final words = WishText.tokens(entry);
    if (!words.any(turnedDown.contains) &&
        !(saysMore && words.any(isRisk)) &&
        !_mayRefuse(entry, lexicon, newDay: newDay)) {
      continue;
    }
    if (doubts.any(
      (d) => entry.contains(d.phrase) || d.phrase.contains(entry),
    )) {
      continue;
    }
    // "nötter ger utslag" becomes "utan nötter" when the user says yes, so
    // the guess is made only when the wish names that one food.
    final only = slips.isNotEmpty
        ? null
        : foods.length == 1 && entry.contains(foods.single)
        ? foods.single
        : _refusedAlone(entry, text, foods, notUnderstood);
    doubts.add(
      AllergyDoubt(
        phrase: entry,
        suggestedAllergen: only == null
            ? null
            : nouns[only] ?? inflectedAllergenNoun(only, lexicon),
      ),
    );
  }
  // The parser read these as dishes, so no unread part names them: "kyckling
  // hatar mamma", "kyckling bara för pappa".
  for (final word in turnedDown) {
    if (doubts.isNotEmpty || isRisk(word) || leftOut.contains(word)) continue;
    doubts.add(AllergyDoubt(phrase: word));
  }
  if (more != null && doubts.isEmpty && !foods.any(isRisk)) {
    doubts.add(AllergyDoubt(phrase: more));
  }
}

/// [unread] with each food that stands alone in it joined to the no beside it
/// in [text]: "nä nötter", "nötter nä". Beside a number of dishes the parser
/// keeps the words apart and drops the shortest ones, so the no is gone from
/// what it left unread ("4 middagar nä nötter").
List<String> _withNoBeside(
  String text,
  List<String> unread,
  Lexicon lexicon, {
  required bool newDay,
  required bool Function(String word) isFood,
  required bool Function(String word) isRisk,
}) {
  final parts = [
    for (final m in WishText.wordOrComma.allMatches(text)) m.group(0)!,
  ];
  final read = lexicon.of(LexiconCategory.negationWords);
  final days = lexicon.of(LexiconCategory.dayNames);
  bool isNo(int at) =>
      at >= 0 &&
      at < parts.length &&
      !read.containsKey(parts[at]) &&
      (_nejWord.hasMatch(parts[at]) ||
          WishText.tokens(
            WishText.prepare(parts[at]),
          ).any((word) => RefusalReader.isNo(WishText.fold(word), lexicon)));
  final joined = <String, String>{};
  final taken = <String>{};
  for (final (i, word) in parts.indexed) {
    if (joined.containsKey(word) || !unread.contains(word) || isNo(i)) continue;
    if (!isFood(WishText.fold(word))) continue;
    var before = i - 1;
    while (before > 0 &&
        (_links.contains(parts[before]) || days.containsKey(parts[before]))) {
      before--;
    }
    final (from, to) = isNo(before)
        ? (before, i)
        : isNo(i + 1) &&
              !_isFoodAt(parts, i + 2, isRisk) &&
              !(newDay &&
                  (parts[i + 1] == 'nej' || _nejWord.hasMatch(parts[i + 1])) &&
                  i + 2 < parts.length &&
                  days.containsKey(parts[i + 2]))
        ? (i, i + 1)
        : (i, i);
    if (from == to) continue;
    joined[word] = parts.sublist(from, to + 1).join(' ');
    taken.add(parts[from == i ? to : from]);
  }
  return [
    for (final entry in unread)
      if (!taken.contains(entry)) joined[entry] ?? entry,
  ];
}

bool _isFoodAt(List<String> parts, int at, bool Function(String) isFood) =>
    at < parts.length && isFood(WishText.fold(parts[at]));

/// What may stand between a no and its food: "nä till nötter".
const _links = {'med', 'för', 'på', 'till', 'mot', 'av'};

/// The one food of [foods] that [entry] refuses in a part of its own after the
/// dishes the wish names, "nä fisk" in "pasta på fredag, nä fisk". Null when
/// the no may reach another food as well: one left unread ("lax, nä fisk"), one
/// said after it, or one before a no that stands last ("pasta, fisk ger
/// utslag").
String? _refusedAlone(
  String entry,
  String text,
  Set<String> foods,
  List<String> notUnderstood,
) {
  final words = WishText.tokens(entry);
  if (words.length < 2 || !foods.contains(words.last)) return null;
  final at = text.lastIndexOf(entry);
  if (at < 0) return null;
  final before = text.substring(0, at).trimRight();
  if (before.isEmpty || !before.endsWith(',')) return null;
  final after = WishText.tokens(text.substring(at + entry.length));
  final unread = notUnderstood.expand(WishText.tokens).where(foods.contains);
  return unread.toSet().length == 1 && !after.any(foods.contains)
      ? words.last
      : null;
}

/// Whether [text] holds a "nej" that is neither to a food after it ("nej till
/// räkor") nor a change of day or number ("räkor på tisdag, nej onsdag").
bool _saysNoAlone(String text, Lexicon lexicon) {
  final days = lexicon.of(LexiconCategory.dayNames);
  final numbers = lexicon.of(LexiconCategory.numbers);
  bool isNumber(String word) =>
      int.tryParse(word) != null || numbers.containsKey(word);
  Iterable<String> before(Match m) =>
      WishText.tokens(text.substring(0, m.start));
  return _lone.allMatches(text).any((m) {
        final next = m.group(1);
        if (next == null) return true;
        if (days.containsKey(next)) return !before(m).any(days.containsKey);
        return !isNumber(next) || !before(m).any(isNumber);
      }) ||
      _noThenDay(text, lexicon).any((m) => !before(m).any(days.containsKey));
}

Iterable<Match> _noThenDay(String text, Lexicon lexicon) => _noThenWord
    .allMatches(text)
    .where((m) => lexicon.of(LexiconCategory.dayNames).containsKey(m[1]));

/// Whether [text] says no before a day, always after a day already named, so it
/// changes the day: "byt tisdag till pasta, nej onsdag". "Nötter nä fredag"
/// names no day to change, so its no may be to the nuts.
bool _changesDay(String text, Lexicon lexicon) {
  final days = lexicon.of(LexiconCategory.dayNames);
  final found = _noThenDay(text, lexicon);
  return found.isNotEmpty &&
      found.every(
        (m) =>
            WishText.tokens(text.substring(0, m.start)).any(days.containsKey),
      );
}

/// "Nej" as it is said and as it is typed in a hurry.
const _nej = '(?:nä+h?|näe|nee?|naj)';
final _nejWord = RegExp('(?<![a-zåäö])$_nej(?![a-zåäö])');

/// A "nej", and the word after it when that word ends the clause.
final _lone = RegExp(
  '(?<![a-zåäö])(?:nej|$_nej(?=\\s*(?:[,.;!?]|\$)))'
  r'(?![a-zåäö])(?!\s+(?:tack\s+)?till(?![a-zåäö]))'
  r'(?:,?\s+(?:på\s+)?([a-zåäö]+|\d+)(?=\s*(?:[,.;!?]|$|till\s|mot\s)))?',
);

/// Whether [word], which the wish leaves out, names nothing itself and so is
/// about a food said elsewhere: "dem", "sånt", "allt", "maten", the "gott" of
/// "räkor inte gott" or the "bollar" of "räkor inte bollar".
bool _pointsBack(String word) {
  final folded = WishText.fold(word);
  return _pointers.contains(folded) ||
      PlainWords.praise.contains(folded) ||
      PlainWords.shapes.contains(folded) ||
      _saidOfFood.contains(folded);
}

const _saidOfFood = {'endast', 'enbart', 'racker', 'doftar'};

const _pointers = {
  'dem', 'den', 'det', 'dom', 'de', 'denna', 'denne', 'detta', 'dessa', //
  'sadan', 'sadant', 'sadana', 'san', 'sant', 'sana', 'dylikt', 'dylika',
  'all', 'allt', 'alla', 'allihop', 'allihopa', 'samtliga', 'bada', 'bagge',
  'badadera', 'hela', 'helt', 'resten', 'rester', 'nan', 'nat', 'nagon',
  'nagot', 'nagra', 'nara', 'ingetdera', 'mat', 'maten', 'matratt',
  'matratten', 'matratter', 'matratterna', 'ratt', 'ratten', 'ratter',
  'ratterna', 'sak', 'saken', 'saker', 'sakerna', 'grej', 'grejen', 'grejer',
  'grejor', 'grejerna', 'maltid', 'maltiden', 'maltider', 'middagen',
  'lunchen', 'recept', 'receptet', 'recepten', 'variant', 'varianten',
  'varianter', 'alternativ', 'alternativet', 'alternativen',
};

/// The foods of [text] that a no follows after a verb ("gluten klarar inte
/// sonen", "mjölk går inte ner") or that are to be swapped ("byt ut räkor").
/// The menu's own negations take what comes after them, so there the no lands
/// on "sonen". "Pappa äter räkor men inte jag" may be about any food in it.
Set<String> _turnedDownIn(String text, Map<String, String> folded) => {
  if (_notForSomeone.hasMatch(text)) ...WishText.tokens(text),
  for (final m in _noAfterVerb.allMatches(text)) m.group(1)!,
  for (final m in _swapped.allMatches(text)) m.group(1)!,
  for (final m in _nejThenFood.allMatches(text)) m.group(1)!,
  for (final m in _noAfterFood.allMatches(text))
    if (!PlainWish.isFood(WishText.fold(m.group(2)!), folded)) m.group(1)!,
}..removeWhere((word) => !PlainWish.isFood(WishText.fold(word), folded));

final _notForSomeone = RegExp(
  r'(?<![a-zåäö])(?:inte|ej|aldrig|utom|förutom)\s+(?:för\s+)?'
  '(?:jag|vi|mig|oss|han|hon|hen|mamma|pappa|sonen|dottern|barnen)'
  '(?![a-zåäö])',
);

final _noAfterVerb = RegExp(
  r'(?<![a-zåäö])(?=([a-zåäö]+)\s+'
  '(?!(?:och|eller|samt|men|fast|som|med|i|på|till|för|utan|gärna|helst|tack)'
  '(?![a-zåäö]))'
  r'[a-zåäö]+\s+(?:(?:jag|vi|man|hon|han|hen|de|dom)\s+)?'
  r'(?:inte|inget|ingen|ej|aldrig)(?![a-zåäö]))',
);

/// "Räkor hatar mamma": the no is to the food before it when what follows is no
/// food. "Kyckling, inget krångel" says nothing of the chicken.
final _noAfterFood = RegExp(
  r'(?<![a-zåäö])(?=([a-zåäö]+)\s+'
  '(?:hatar|ogillar|slipper|undviker)'
  r'\s+([a-zåäö]+))',
);
final _noThenWord = RegExp('(?<![a-zåäö])(?:nej|$_nej),?\\s+([a-zåäö]+)');
final _nejThenFood = RegExp('(?<![a-zåäö])$_nej\\s+([a-zåäö]+)');
final _swapped = RegExp(r'(?<![a-zåäö])byta?\s+ut\s+([a-zåäö]+)');

Set<String> _rarelyWishedIn(
  String text,
  Lexicon lexicon,
  Map<String, String> folded,
) {
  final parts = [
    for (final m in WishText.wordOrComma.allMatches(text)) m.group(0)!,
  ];
  return {
    for (final (i, word) in parts.indexed)
      if (SideFood.isRarelyWished(WishText.fold(word), folded) &&
          !SideFood.isInDish(parts, i, text, folded, lexicon))
        word,
  };
}

/// Whether [entry] says no in a way the menu's own negations do not cover, or
/// holds a word that may do so beside a food people are allergic to.
bool _mayRefuse(String text, Lexicon lexicon, {required bool newDay}) {
  // Only a whole "nej" is taken for a change of day here; "tisdag pasta,
  // nötter nä fredag" is asked about.
  final entry = text.replaceAllMapped(
    _noThenWord,
    (m) =>
        newDay &&
            m[0]!.startsWith('nej') &&
            lexicon.of(LexiconCategory.dayNames).containsKey(m.group(1))
        ? ''
        : m[0]!,
  );
  final said = _withoutHarmless(entry, lexicon);
  return _nejWord.hasMatch(said) ||
      WishText.tokens(
        WishText.prepare(said),
      ).map(WishText.fold).any((word) => RefusalReader.isNo(word, lexicon)) ||
      PlainWish.unknownIn(said, lexicon) != null;
}

/// [entry] without the phrases that hold a no and refuse no food in a wish for
/// the week: "mindre kött", "vi åker bort". Beside a food the same words do:
/// "mindre räkor", "räkor ska bort", "trött på räkor".
String _withoutHarmless(String entry, Lexicon lexicon) {
  final folded = DeniedFood.allergenNouns(lexicon);
  bool isFood(String? word) =>
      word != null && RefusalWords.isFood(WishText.fold(word), folded);
  bool isRisk(String? word) =>
      word != null && PlainWish.isRiskFood(WishText.fold(word), folded);
  return entry
      .replaceAll(_swapOut, 'byt')
      .replaceAllMapped(
        _takeAway,
        (m) => isFood(m.group(1)) ? m[0]! : ' ${m.group(1)}',
      )
      .replaceAllMapped(
        _less,
        (m) => m.group(1) == 'än' || isFood(m.group(1)) && !isRisk(m.group(1))
            ? ' ${m.group(1)}'
            : m[0]!,
      )
      .replaceAllMapped(
        _away,
        (m) =>
            isFood(m.group(1)) ||
                _whileAway.hasMatch(m.input.substring(0, m.end))
            ? m[0]!
            : ' ',
      );
}

/// "Fisk när pappa är borta", but not "pasta när vi är borta".
final _whileAway = RegExp(
  r'(?<![a-zåäö])(?:när|om|medan)\s+(?!(?:vi|jag|alla)\s)[a-zåäö]+\s+är\s+borta?$',
);

final _swapOut = RegExp(r'(?<![a-zåäö])byta?\s+ut(?![a-zåäö])');
final _takeAway = RegExp(r'(?<![a-zåäö])ta\s+bort\s+([a-zåäö]+)');
final _less = RegExp(r'(?<![a-zåäö])mindre\s+([a-zåäö]+)');

/// "Vi åker bort", "vi är trötta", "äter ute" and "det blir nog", with the word
/// before them.
final _away = RegExp(
  r'(?<![a-zåäö])(?:([a-zåäö]+)\s+)?(?:'
  r'(?:är|ska|åker|reser|drar)\s+(?:(?:vi|jag|vara|åka|resa)\s+)?borta?'
  r'|(?:är\s+)?(?:så\s+)?trötta?(?!\s+(?:på|av|med))'
  r'|(?:äter|äta)\s+ute?'
  r'|(?:blir|vill|kan)\s+(?:(?:det|vi)\s+)?nog(?!\s+(?:med|av|nu))'
  r')(?![a-zåäö])',
);
