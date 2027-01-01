import 'package:butlery/services/tagging/composite_food.dart';
import 'package:butlery/services/tagging/free_of_claim.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/services/tagging/own_parts.dart';
import 'package:butlery/services/tagging/words_beside.dart';

/// What a row says after one "med", "i" or "på"; see [FoodsBeside.asides].
typedef TextAside = ({String before, String text, bool afterMed});

/// What an ingredient row names beside the food it is read as: "räk" in "räk
/// ost", and what comes after "med" in "ris med räkor". Read as cheese and
/// rice alone, both rows are free of shellfish (BUT-2483).
abstract final class FoodsBeside {
  /// First parts of a compound that are spelled another way than their food,
  /// with the name the registry has for it and the property that says a match
  /// already holds it. "Skaldjur" is no registry food, so it is never known.
  static const _stems = <String, ({String food, String property})>{
    'räk': (food: 'räka', property: 'crustacean'),
    'kräft': (food: 'kräftor', property: 'crustacean'),
    'krabb': (food: 'krabba', property: 'crustacean'),
    'mussel': (food: 'mussla', property: 'mollusc'),
    'skaldjurs': (food: 'skaldjur', property: 'crustacean'),
    'jordnöts': (food: 'jordnöt', property: 'peanut'),
    'hasselnöts': (food: 'hasselnöt', property: 'tree-nut'),
    'valnöts': (food: 'valnöt', property: 'tree-nut'),
    'grädd': (food: 'grädde', property: 'dairy'),
    'senaps': (food: 'senap', property: 'mustard'),
  };

  /// Whether [stem], written together with a matched food, names a food that
  /// [properties] says nothing of: "räk|curry" as curry powder.
  static bool isLeftOut(String stem, Set<String> properties) {
    final named = _stems[stem];
    return named != null && !properties.contains(named.property);
  }

  /// Whether [word], alone, is a first part [namedApart] reads.
  static bool isAloneStem(String word) => _stems.containsKey(word);

  static const _before = '(?<![a-zåäöéèü])';
  static const _after = '(?![a-zåäöéèü])';

  static final _aloneStem = RegExp(
    '$_before(${_stems.keys.join('|')})(?:\\s*[-–]\\s*|\\s+)([a-zåäöéèü]+)',
    caseSensitive: false,
  );

  static final _sandwich = RegExp(
    '$_before(${_stems.keys.join('|')})(?:\\s*[-–]\\s*|\\s+)?'
    '(?:smörgås(?:en|ar|arna)?|mack(?:a|an|or|orna))$_after',
    caseSensitive: false,
  );

  /// The bread and the topping of "räksmörgås", which is no registry food. The
  /// word itself stays unread, so the row still proves nothing free. A row that
  /// says what it is without ("glutenfri räksmörgås") is left unknown, and
  /// "räkor till räksmörgåsen" holds no bread.
  static Iterable<({String parsed, String normalized})> _sandwichIn(
    String text,
  ) => [
    if (!FreeOfClaim.isSaidIn(text))
      for (final m in _sandwich.allMatches(text))
        if (!_use.hasMatch(text.substring(0, m.start)) &&
            !_link.hasMatch(text.substring(0, m.start))) ...[
          (parsed: m[1]!, normalized: _stems[m[1]!]!.food),
          (parsed: 'bröd', normalized: 'bröd'),
        ],
  ];

  static final _ownPart = RegExp(OwnParts.words, caseSensitive: false);
  static final _ownPartsTail =
      '(?:med|with)(?:\\s+(?:eller\\s+utan|or\\s+without))?\\s+'
      '${OwnParts.words}(?:\\s*(?:,|och|and|&)\\s*${OwnParts.words})*';
  static final _withOwnParts = RegExp(
    '(?:\\s*\\(\\s*$_ownPartsTail\\s*\\)|\\s+$_ownPartsTail(?=\\s*(?:[,;(]|\$)))',
    caseSensitive: false,
  );

  /// Whether the food [head] ends with has [part]. After an earlier "med" the
  /// part can belong to either food, so then nobody can say.
  static bool _hasPart(String head, String part) =>
      !_med.hasMatch(head) && OwnParts.has(_lastFood(head), part.toLowerCase());

  static String _lastFood(String head) => _wordsOf(
    head,
  ).lastWhere((w) => !_link.hasMatch(w) && !_isSilent(w), orElse: () => '');

  static bool _isSilent(String word) =>
      MatchCertainty.describes(word) ||
      WordsBeside.sayNothing(word, afterMed: false);

  /// Where [raw] says "med skinn och ben" of a food that has them.
  static Iterable<Match> _ownPartsIn(String raw) =>
      _withOwnParts.allMatches(raw).where((m) {
        final head = raw.substring(0, m.start).toLowerCase().split(_comma).last;
        return _ownPart
            .allMatches(m[0]!)
            .every((part) => _hasPart(head, part[0]!));
      });

  /// [raw] without "med skinn och ben".
  static String plain(String raw) {
    for (final m in _ownPartsIn(raw).toList().reversed) {
      raw = raw.replaceRange(m.start, m.end, '');
    }
    return raw;
  }

  /// What [written] names that the row read as [plain] may not. A first part
  /// written as its own word gives all it can stand for: its own food, the
  /// word after it, and the two as one name. "Räk pasta" is a registry name of
  /// shrimp paste, and still the pasta it says. A name before "med skinn" is
  /// taken as written, since [plain] is read in another form ("korinter" is
  /// another registry food than "korint").
  static Iterable<({String parsed, String normalized})> namedApart(
    String written, {
    required bool Function(String) isRead,
    required bool Function(String) isKnown,
  }) {
    final text = written.toLowerCase();
    return [
      ...preparedWith(written, isKnown),
      ..._sandwichIn(text),
      for (final m in _aloneStem.allMatches(text)) ...[
        (parsed: m[1]!, normalized: _stems[m[1]!]!.food),
        if (isKnown('${m[1]}${m[2]}'))
          (parsed: '${m[1]}${m[2]}', normalized: '${m[1]}${m[2]}'),
        if (isRead(m[2]!)) (parsed: m[2]!, normalized: m[2]!),
      ],
      for (final m in _ownPartsIn(text))
        if (_nameAtEnd(
              _wordsOf(text.substring(0, m.start)),
              const [3, 2, 1],
              isKnown,
            )
            case final name?)
          (parsed: name, normalized: name)
        // "Gris med svål": only the part says pork.
        else if (!isRead(_lastFood(text.substring(0, m.start))))
          for (final part in _ownPart.allMatches(m[0]!))
            if (isRead(part[0]!)) (parsed: part[0]!, normalized: part[0]!),
    ];
  }

  /// The first registry name that the last words of [words] make, tried in
  /// each of [lengths].
  static String? _nameAtEnd(
    List<String> words,
    List<int> lengths,
    bool Function(String) isKnown,
  ) => [
    for (final length in lengths)
      if (length <= words.length)
        words.sublist(words.length - length).join(' '),
  ].where(isKnown).firstOrNull;

  /// First parts that say how a food was cooked, not what with.
  static const _manner = {
    'hel', 'helt', 'halv', 'hård', 'lös', 'mjuk', 'lätt', 'färdig', 'för', //
    'ny', 'färsk', 'lång', 'snabb', 'ugns', 'ugn', 'ång', 'vatten', 'salt',
    'salts', 'pann', 'rå', 'knaper', 'krisp', 'väl', 'genom', 'grill', 'glöd',
    'folie', 'över', 'in', 'av', 'upp', 'sönder', 'djup', 'torr', 'vakuum',
    'krydd', 'socker', 'hem', 'ägghalvs', 'låg', 'varm', 'kall', 'dubbel',
    'o',
  };

  /// "Stekt" and "kokt" add what the word starts with; the others are made
  /// with more than that ("stuvad" with flour, "fylld" with anything).
  static final _prepared = RegExp(
    '$_before([a-zåäöéèü]*?)'
    '(?:(stekta?|kokta?|(?<!in)baka(?:d|t|de)|pensla(?:d|t|de)|'
    'fritera(?:d|t|de)|toppa(?:d|t|de))|'
    '(fyll(?:d|t|da)|stuva(?:d|t|de)|gratinera(?:d|t|de)|panera(?:d|t|de)|'
    'inbaka(?:d|t|de)|inlinda(?:d|t|de)|marinera(?:d|t|de)|'
    'glasera(?:d|t|de)|smaksatta?|(?<!o)krydda(?:d|t|de)|marinated|glazed|'
    '(?<!un)seasoned))$_after',
  );

  /// "Fylld med ost" goes on to say with what.
  static final _saidNext = RegExp('^\\s+(?:med|av|i|with|in)$_after');

  /// What was put on or in the food, which a registry name ("marinerad
  /// kyckling") says no more of than the row does.
  static final _putOn = RegExp(
    '^(?:mariner|glaser|smaksatt|krydd|marinated|glazed|seasoned)',
  );

  /// "Smaksatt kvarg med vanilj". "Marinerad kyckling med potatis" says
  /// nothing of the marinade.
  static final _flavourSaidLater = RegExp('$_before(?:med|av)$_after');

  /// Whether [rest], after the name of a food, says it was cooked in it
  /// ("smör|stekt"). Folded to ASCII.
  static bool isCookedIn(String rest) =>
      RegExp(r'^s?(?:stekta?|kokta?|bakad[et]?|penslade?)$').hasMatch(rest);

  /// What the words for how the food is made name: butter in "smörstekt", and
  /// for "räkfylld" both the prawns and a filling nobody has read.
  static List<({String parsed, String normalized})> preparedWith(
    String raw,
    bool Function(String) isKnown,
  ) {
    final found = <({String parsed, String normalized})>[];
    for (final m in _prepared.allMatches(raw.toLowerCase())) {
      final first = m[1]!;
      final word = m[0]!;
      if (first.isEmpty || _manner.contains(first)) {
        final withMore = m[3];
        final rest = raw.toLowerCase().substring(m.end);
        if (withMore != null &&
            !_saidNext.hasMatch(rest) &&
            !(withMore.startsWith('smaksatt') &&
                _flavourSaidLater.hasMatch(rest)) &&
            (_putOn.hasMatch(withMore) || !_isNamed(raw, word, isKnown))) {
          // The registry has "kryddad" in the name of a cheese.
          final name = withMore.startsWith('krydd') ? _flavouring : word;
          found.add((parsed: name, normalized: name));
        }
        continue;
      }
      final bare = first.endsWith('s')
          ? first.substring(0, first.length - 1)
          : first;
      final food =
          _stems[first]?.food ??
          (isKnown(first)
              ? first
              : isKnown(bare)
              ? bare
              : null);
      if (food != null) found.add((parsed: food, normalized: food));
      if (food == null || m[3] != null) {
        found.add((parsed: word, normalized: word));
      }
    }
    return found;
  }

  /// "Stuvade makaroner": the registry has the word and the food as one name.
  static bool _isNamed(
    String raw,
    String word,
    bool Function(String) isKnown,
  ) {
    final words = _wordsOf(raw);
    final at = words.indexOf(word);
    return at != -1 &&
        at + 1 < words.length &&
        isKnown('$word ${words[at + 1]}');
  }

  static final _comma = RegExp('[,;]');

  /// The names for something on the row nobody can say what it is.
  static const _unsaid = 'tillbehör';
  static const _flavouring = 'smaktillsats';
  static const _curryDish = 'curryanrättning';

  /// Whether [name] stands for what a row leaves unsaid, and is no food anyone
  /// can have at home.
  static bool saysNoFood(String name) =>
      const {_unsaid, _flavouring, _curryDish}.contains(name) ||
      _prepared.stringMatch(name) == name;

  /// "Yoghurt med 10 % fett".
  static final _fatShare = RegExp('(?:%|procent)\\s*fett$_after');

  static final _link = RegExp('$_before(?:med|with|i|på)$_after');
  static final _med = RegExp('$_before(?:med|with)$_after');

  /// "Smör att steka i pannan", "ost till gratängen och lite i såsen": what the
  /// food is for, not what is on the row.
  static final _use = RegExp(
    '$_before(?:till|för|att|se|hur|beroende|to|for)$_after',
  );

  /// "Lax för 4 personer i äggsås" says how many it feeds, and goes on.
  static final _servings = RegExp(
    '$_before(?:till|för|to|for)\\s+(?:ca\\s+)?'
    '(?:\\d+(?:\\s*[-–]\\s*\\d+)?|två|tre|fyra|fem|sex|åtta|tio)'
    '(?:\\s*(?:personer|pers|portioner|port|people|servings))?(?=\\s)',
  );

  /// What [raw] says after each "med", "i" and "på", outside its parentheses,
  /// without the parts of the food itself. After "i" and "på", text that tells
  /// what the food is for is left out.
  static List<TextAside> asides(String raw) {
    final text = raw
        .toLowerCase()
        .replaceAll(RegExp(r'\([^()]*\)'), ' ')
        // The registry has "nöt" as a stock cube.
        .replaceAll(RegExp('${_before}på nöt$_after'), 'på nötkött')
        // "I en ren bunke" is no reindeer.
        .replaceAll(RegExp('${_before}en ren$_after'), 'en');
    final links = _link.allMatches(text).toList();
    return [
      for (final (i, m) in links.indexed)
        if (_med.hasMatch(m[0]!) ||
            !_use.hasMatch(
              text
                  .substring(0, m.start)
                  .replaceAll(_servings, ' ')
                  .split(_comma)
                  .last,
            ))
          (
            before: text.substring(0, m.end),
            text: _withoutSilent(
              text.substring(
                m.end,
                i + 1 < links.length ? links[i + 1].start : text.length,
              ),
              head: text.substring(0, m.start).split(_comma).last,
              afterMed: _med.hasMatch(m[0]!),
            ),
            afterMed: _med.hasMatch(m[0]!),
          ),
    ];
  }

  static String _withoutSilent(
    String text, {
    required String head,
    required bool afterMed,
  }) => text
      .replaceAll(_fatShare, ' ')
      .replaceAllMapped(_flavourSaid, (m) => _isSilent(m[1]!) ? ' ' : m[0]!)
      .replaceAllMapped(
        _ownPart,
        (part) => _hasPart(head, part[0]!) ? ' ' : part[0]!,
      )
      // "Lake" is a fish too.
      .replaceAllMapped(
        _word,
        (w) =>
            !w[0]!.startsWith('smak') &&
                WordsBeside.sayNothing(w[0]!, afterMed: afterMed)
            ? ' '
            : w[0]!,
      );

  /// The food [text] names before "med", "i" or "på", or null when it has none
  /// of them or says only how much or what to do ("rikligt med dill", "servera
  /// med ris"). The parser can keep the food after it alone: "nudelwok med
  /// räkor" as prawns.
  static String? beforeLink(String text, bool Function(String) isKnown) {
    final link = _link.firstMatch(text);
    if (link == null) return null;
    final head = text.substring(0, link.start).trim();
    if (!_med.hasMatch(link[0]!) && _use.hasMatch(head)) return null;
    // "Pytt i panna" is one name.
    final last = _wordsOf(head).lastOrNull;
    final next = _wordsOf(text.substring(link.end)).firstOrNull;
    if (isKnown('$last ${link[0]} $next')) return null;
    final named = _wordsOf(
      head,
    ).any((w) => !_aboutTheMeal.contains(w) && !MatchCertainty.describes(w));
    return named ? head : null;
  }

  static const _aboutTheMeal = {
    'rikligt', 'lagom', 'massor', 'mycket', 'lite', 'gott', 'om', 'garnera', //
    'garneras', 'garnerad', 'servera', 'serveras', 'serverad', 'toppa',
    'toppas', 'toppad', 'strö', 'pensla', 'penslas', 'krydda', 'kryddas',
    'smaka', 'smaksätt', 'smaksätts', 'blanda', 'blandas', 'fyll', 'fylld',
    'tillsammans', 'avsluta', 'dekorera', 'ät', 'njut', 'gärna', 'serve',
    'served', 'garnish', 'top', 'topped', 'sprinkle', 'together', 'along',
  };

  static final _word = RegExp('[a-zåäöéèêüñ]+');
  static List<String> _wordsOf(String text) => [
    for (final m in _word.allMatches(text.toLowerCase())) m[0]!,
  ];

  static final _flavour = RegExp(r'(?:.smak|flavou?r)$');

  /// "Mild smak" says how it tastes, "med smak" that something was added.
  static final _flavourSaid = RegExp(
    '$_before([a-zåäöéèü]+)\\s+smak(?:en)?$_after(?!\\s+av)',
  );
  static final _flavourAlone = RegExp(r'^\s*smak(?:er)?\s*$');
  static final _flavourOf = RegExp('${_before}smak\\s+av$_after');

  static final _inCurry = RegExp('curry$_after');

  /// "Ägg från höns på Österlen".
  static final _origin = RegExp('${_before}från$_after');

  /// From here on the words say what is done with the food.
  static final _clause = RegExp(
    '$_before(?:som|att|när|innan|efter|under|över|tills|så|från|enligt|vid)'
    '$_after',
  );

  /// The words of [piece] that name what nobody can say the contents of: a
  /// dish or a flavour anywhere in it, and its last word, where Swedish puts
  /// the food, unless [isRead] has it as one or it says nothing of food.
  static List<({String parsed, String normalized})> unreadIn(
    String piece,
    TextAside aside, {
    required bool Function(String) isRead,
    required bool Function(String) isKnown,
  }) {
    bool leavesOpen(String word) =>
        aside.afterMed && WordsBeside.leavesOpen(word);
    bool saysNothing(String word) =>
        !leavesOpen(word) &&
        (MatchCertainty.describes(word) ||
            WordsBeside.sayNothing(word, afterMed: aside.afterMed));
    final named = <String>[
      // "Smak" alone is close enough to "riska" for the lookup to find it.
      if (_flavourOf.hasMatch(piece) ||
          aside.afterMed && _flavourAlone.hasMatch(piece))
        _flavouring,
      for (final word in _wordsOf(piece))
        if ((_flavour.hasMatch(word) || CompositeFood.isNamedIn(word)) &&
            !saysNothing(word) &&
            !isRead(word))
          word,
      // "Kyckling i röd curry" is the dish, "ris med curry" the spice, which
      // the lookup finds for the bare word.
      if (!aside.afterMed && _inCurry.hasMatch(piece)) _curryDish,
    ];
    final words = _wordsOf(piece.split(_clause).first);
    // "Med skivor av ost", "med citron i skivor" and "med rostad lök bitar" say
    // of what; "med bitar" does not.
    final saysOfWhat = words.any((w) => !saysNothing(w) && !leavesOpen(w));
    while (words.isNotEmpty &&
        (saysNothing(words.last) || saysOfWhat && leavesOpen(words.last))) {
      words.removeLast();
    }
    // After a comma the row goes on about something else.
    final isLinked = aside.text.split(_comma).first.contains(piece);
    if (isLinked &&
        !_origin.hasMatch(aside.before) &&
        words.isNotEmpty &&
        !isRead(words.last)) {
      // "Garam masala", "chipotle i adobo": a name of several words.
      final phrase = _nameAtEnd(
        [..._wordsOf(aside.before), ...words],
        const [4, 3, 2],
        isKnown,
      );
      if (phrase == null && !named.contains(words.last)) named.add(words.last);
    }
    // The lookup would find "bitar" in the name of a food made of egg, and
    // "blad" in a cut of beef.
    return [
      for (final n in named)
        if (leavesOpen(n) || _ownPart.hasMatch(n))
          (parsed: _unsaid, normalized: _unsaid)
        else
          (parsed: n, normalized: n),
    ];
  }
}
