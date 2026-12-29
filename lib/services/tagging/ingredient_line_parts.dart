import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/services/tagging/foods_beside.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/services/tagging/merged_row.dart';
import 'package:butlery/services/tagging/plus_food.dart';
import 'package:butlery/services/tagging/words_beside.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:butlery/utils/text/ingredient_normalizer.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';

abstract final class IngredientLineParts {
  /// The ingredient names in one raw line, each as parsed and as normalized:
  /// "2 dl mjölk" is "mjölk", "salt och peppar" is two names, and the parsed
  /// name keeps words the normalizer drops ("rökt lax" normalizes to "lax").
  static List<({String parsed, String normalized})> of(
    String raw, {
    Set<String>? additionalKnown,
  }) {
    // M2: Parse raw ingredient to extract name (strips quantity and unit)
    // BUT-1496: parse och-conjunctions ("salt och peppar") into separate
    // ingredients — the compound parser existed but was never used here, so
    // conjunction lines stayed one unmatchable blob.
    // LOW-2: Wrap parsing in try-catch to prevent failures from bad input
    List<String> namesToNormalize;
    try {
      final parsedParts = IngredientParser.parseCompoundIngredient(raw);
      namesToNormalize = [
        for (final parsed in parsedParts)
          if (parsed.name.isNotEmpty) parsed.name,
      ];
      if (namesToNormalize.isEmpty) namesToNormalize = [raw];
    } catch (e) {
      AppLogger.warning(
        'LOW-2: Failed to parse ingredient "$raw": $e, using raw string',
      );
      namesToNormalize = [raw];
    }
    return [
      for (final name in namesToNormalize)
        (
          parsed: name,
          normalized: _uncut(
            IngredientNormalizer.normalize(
              name,
              additionalKnown: additionalKnown,
            ).normalized,
            raw,
          ),
        ),
    ].where((part) => part.normalized.isNotEmpty).toList();
  }

  /// The names a verdict on [raw] has to see: the line's saved name
  /// ([IngredientProcessor], what tagging read before), each part of an
  /// "och" line, and every alternative the line offers, since the cook may
  /// pick any ("smör eller margarin" is "smör" and "margarin")
  /// (BUT-2549).
  static List<({String parsed, String normalized})> withAlternatives(
    String raw, {
    Set<String>? additionalKnown,
  }) => read(raw, additionalKnown: additionalKnown).names;

  /// [withAlternatives]' names, and for a line that offers its alternatives
  /// in place of one another ([IngredientAlternatives.choices]) each
  /// alternative's name and a label for it, in the order written. Both come
  /// out of the same reading, so a choice never names a food the line's verdict
  /// did not see. [choice] is null when the line offers no choice, when an
  /// alternative does not read as exactly one food, or when a name the verdict
  /// sees belongs to no alternative: such a line is never narrowed to one part.
  /// [joins] holds the [splitNames] that are to be read as one word; null
  /// joins them all.
  static ({
    List<({String parsed, String normalized})> names,
    List<ChoiceNames>? choice,
  })
  read(String raw, {Set<String>? additionalKnown, Set<String>? joins}) {
    // Before the English tail goes, "(low fat)" among it.
    raw = raw.replaceAllMapped(_lightMargarine, (m) {
      final open = m[1] ?? m[2];
      return open == null ? 'lättmargarin' : 'lättmargarin $open';
    });
    raw = PlusFood.asAnd(_withoutEnglishTail(raw.replaceAll(_fullStop, ', ')))
        .replaceAll(RegExp(r'\ssamt\s', caseSensitive: false), ' och ')
        .replaceFirstMapped(_toServe, (m) => m[1]!)
        .replaceAllMapped(_pure, (m) => m[1]!)
        .replaceAllMapped(_garlicClove, (m) => m[1]!);
    if (_otherChocolate.hasMatch(raw)) {
      raw = raw.replaceAllMapped(_darkChocolate, (m) => m[1]!);
    }
    raw = raw.replaceAllMapped(
      _whiteOrChocolate,
      (m) => _eggWhiteWord.hasMatch(raw.substring(0, m.start))
          ? m[0]!
          : '${m[1]} chocolate ${m[2]} ${m[3]}',
    );
    if (_lowFat.hasMatch(raw)) {
      raw = raw.replaceAll(_margarine, 'lättmargarin');
    }
    final known = additionalKnown ?? KnownIngredients.all;
    bool isKnown(String name) => known.contains(name.toLowerCase());
    raw = _joined(raw, _splitsIn(raw, isKnown), joins);
    List<({String parsed, String normalized})> partsOf(String text) =>
        of(text, additionalKnown: additionalKnown);
    bool isRead(String word) => partsOf(word).any((p) => _names(p, isKnown));
    final written = raw;
    raw = FoodsBeside.plain(raw);
    final pieces = MergedRow.pieces(raw);
    if (pieces.length > 1) {
      return (
        names: _namesOfMerged(pieces, additionalKnown, joins),
        choice: null,
      );
    }
    final alternatives = IngredientAlternatives.split(raw, isKnown: isKnown);
    final seen = <String>{};
    // The saved name can be cut out of another word. Out of a describing word
    // or a brand it is no food of the line ("mal", a fish, in "mald
    // spiskummin"; "ris" in "Risenta müsli"); out of a food's name the food
    // itself is still to be read ("kex" in "kexchoklad") (BUT-2483).
    var savedNameCut = false;
    bool isOfLine(({String parsed, String normalized}) part) {
      final from = _word
          .allMatches(raw.toLowerCase())
          .map((m) => m[0]!)
          .where((w) => w.startsWith(part.normalized));
      final onlyDescribed =
          from.isNotEmpty &&
          from.every(
            (w) => MatchCertainty.describes(w) || GroceryBrands.isBrand(w),
          );
      if (!onlyDescribed &&
          (!isKnown(part.normalized) ||
              _names((parsed: raw, normalized: part.normalized), isKnown) ||
              from.any((w) => MatchCertainty.isFormOf(w, part.normalized)))) {
        return true;
      }
      savedNameCut = true;
      return !onlyDescribed;
    }

    // What tagging read before: the saved name, built without the registry
    // as on save. On a line with a choice it is the last alternative as the
    // normalizer cut it ("jordnött"); unknown, it gives way to the
    // alternatives' own names below.
    final parts = [
      for (final part in partsOf(
        _uncut(IngredientProcessor.parseAndNormalize(raw).normalizedName, raw),
      ))
        if ((alternatives.length < 2 || isKnown(part.normalized)) &&
            isOfLine(part) &&
            seen.add(part.normalized))
          part,
    ];
    List<({String parsed, String normalized})> namesIn(
      Iterable<({String parsed, String normalized})> found,
    ) {
      final names = <({String parsed, String normalized})>[];
      final own = <String>{};
      for (final part in found) {
        // "kokt, kall och skalad": words about a food, none of them a food.
        if (IngredientAlternatives.describesOnly(part.parsed)) continue;
        // "Drained and cut into 4 slices", "i skivor / bitar": its shape.
        if (WordsBeside.isCutInto(part.parsed) ||
            alternatives.length > 1 && WordsBeside.isShape(part.parsed)) {
          continue;
        }
        if (_names(part, isKnown)) {
          if (own.add(part.normalized)) names.add(part);
          // "vatten, mjölk" is two foods: the parser keeps one name and the
          // normalizer cuts it to the first, so the rest would count as free.
          for (final p in _foodsAfterComma(part.parsed, partsOf, isKnown)) {
            if (own.add(p.normalized)) names.add(p);
          }
          continue;
        }
        // "nymald svartpeppar": the food once the words describing it are
        // gone, if the app knows it; otherwise the words as written, never a
        // name the normalizer cut out of them ("kli" from "klippt dill").
        final text = IngredientAlternatives.withoutDescription(part.parsed);
        final bare = partsOf(text);
        final found = bare.isNotEmpty && bare.every((p) => _names(p, isKnown))
            ? bare
            : [(parsed: part.parsed, normalized: text)];
        for (final p in found) {
          if (own.add(p.normalized)) names.add(p);
        }
      }
      return names;
    }

    void add(Iterable<({String parsed, String normalized})> found) {
      for (final part in found) {
        if (seen.add(part.normalized)) parts.add(part);
      }
    }

    List<ChoiceNames>? choice;
    if (alternatives.length > 1) {
      // The parser drops an alternative's commas ("fänkål, lite smör"), so
      // the foods after them are read from the alternative as written.
      final each = [
        for (final a in alternatives)
          namesIn([
            ...partsOf(a),
            ..._foodsAfterComma(a, partsOf, isKnown),
          ]),
      ];
      each.forEach(add);
      final offered = IngredientAlternatives.choices(raw, isKnown: isKnown);
      final named = {
        for (final names in each) ...names.map((p) => p.normalized),
      };
      // One food per alternative: "vetemjöl eller majsmjöl och smör" and
      // "ris eller pasta, 1 dl grädde" read the last food as part of the
      // last alternative, so picking the first would drop it.
      bool oneFood(List<({String parsed, String normalized})> names) =>
          names.length == 1 && !names.single.parsed.contains(RegExp('[,;]'));
      if (offered != null &&
          !alternatives.any(_comma.hasMatch) &&
          each.every(oneFood) &&
          parts.every((p) => named.contains(p.normalized))) {
        choice = [
          for (final names in each)
            (
              label: names.single.parsed.trim(),
              names: [names.single.normalized],
              written: [names.single.parsed.trim()],
            ),
        ];
      }
    } else {
      // "salt och peppar": the saved name keeps only "salt". "ev.
      // jordnötter": the saved name keeps the "ev.".
      final line = raw.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      final single = alternatives.isEmpty ? line : alternatives.single;
      final whole = partsOf(single);
      final described = line
          .replaceAll(RegExp(r'\s*\([^()]*\)\s*'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (savedNameCut ||
          whole.length > 1 ||
          single != described ||
          _comma.hasMatch(single)) {
        add(namesIn(whole));
      }
    }
    final before = parts.length;
    var namesAfterLink = false;
    for (final (text, link) in [
      for (final aside in FoodsBeside.asides(raw)) (aside.text, aside),
      for (final m in _parenthesis.allMatches(raw.toLowerCase()))
        if (_parenWith.hasMatch(m[1]!)) ...[
          for (final aside in FoodsBeside.asides(
            '${raw.substring(0, m.start).replaceAll(_parenthesis, ' ')} ${m[1]!}',
          ))
            if (aside.before.length >
                raw.substring(0, m.start).replaceAll(_parenthesis, ' ').length)
              (aside.text, aside),
        ] else
          (m[1]!, null),
    ]) {
      for (final whole in text.replaceAll(_forExample, ' ').split(_either)) {
        // An alternative ("smör (eller margarin)") is read above.
        if (_or.hasMatch(whole)) continue;
        // "smör till stekning", "mjölk utan laktos": the food stands before
        // the word, so only what follows it goes.
        final without = whole.split(_leftOut);
        final piece = without.first.split(_aboutTheUse).first;
        final foods = _foodsAfterComma(',$piece', partsOf, isKnown);
        if (link != null) {
          foods.addAll(
            FoodsBeside.unreadIn(
              piece,
              link,
              isRead: isRead,
              isKnown: isKnown,
            ),
          );
          namesAfterLink = namesAfterLink || foods.isNotEmpty;
        }
        add(foods);
        // "utan ägg, soja" goes on; "olja utan smak, smör" does not.
        if (without.length > 1 && piece.trim().isEmpty) break;
      }
    }
    // The lookup finds the food before "med" when it is a Swedish name the
    // registry has ("ris med räkor"); otherwise it finds the one after it.
    final own = parts.take(before).map((p) => p.normalized).toList();
    for (final a in alternatives.where((_) => namesAfterLink)) {
      final food = FoodsBeside.beforeLink(a, isKnown);
      if (food == null) continue;
      add([
        for (final p in namesIn(partsOf(food)))
          if (!_names(p, isKnown) ||
              a.contains(' with ') ||
              !own.any((o) => o.contains(p.normalized)))
            p,
      ]);
    }
    // "fisk (gös, torsk eller kolja)": split at that "eller", the row lost the
    // food before the parenthesis. What the split did find stays.
    if (_parenthesis
        .allMatches(raw)
        .any((m) => !_or.hasMatch(m[1]!) && _eitherWord.hasMatch(m[1]!))) {
      add(partsOf(raw.replaceAll(_parenthesis, ' ').trim()));
    }
    add(
      FoodsBeside.namedApart(written, isRead: isRead, isKnown: isKnown),
    );
    if (parts.length > before) choice = null;
    // A line never drops out of the lookup: one that found no name would
    // stop counting against coverage.
    return (names: parts.isEmpty ? partsOf(raw) : parts, choice: choice);
  }

  /// The one-word food names [raw] has written as two words: "kebabkrydda" in
  /// "kebab krydda", "jordnötter" in "jord nötter". Read apart, each word is
  /// another food (BUT-2692). "Färsk ost" is no "färskost", since the first
  /// word only describes, and "räk ost" is [FoodsBeside.namedApart]'s to read.
  static Set<String> splitNames(String raw, {Set<String>? additionalKnown}) {
    final known = additionalKnown ?? KnownIngredients.all;
    return {
      for (final split in _splitsIn(raw, known.contains)) split.name,
    };
  }

  static List<({String name, int from, int to})> _splitsIn(
    String raw,
    bool Function(String) isKnown,
  ) {
    final words = _word.allMatches(raw.toLowerCase()).toList();
    final splits = <({String name, int from, int to})>[];
    for (var i = words.length - 2; i >= 0; i--) {
      final first = words[i][0]!;
      final second = words[i + 1][0]!;
      if (raw.substring(words[i].end, words[i + 1].start) != ' ' ||
          first.length < 3 ||
          second.length < 3 ||
          !isKnown('$first$second') ||
          isKnown('$first $second') ||
          MatchCertainty.describes(first) ||
          FoodsBeside.isAloneStem(first)) {
        continue;
      }
      splits.add((
        name: '$first$second',
        from: words[i].end,
        to: words[i + 1].start,
      ));
      i--;
    }
    return splits;
  }

  /// [raw] with [splits] written together, last first, those in [joins] only.
  static String _joined(
    String raw,
    List<({String name, int from, int to})> splits,
    Set<String>? joins,
  ) {
    var text = raw;
    for (final split in splits) {
      if (joins != null && !joins.contains(split.name)) continue;
      text = text.replaceRange(split.from, split.to, '');
    }
    return text;
  }

  /// "Krossat vete till servering": the food is what stands before it.
  static final _toServe = RegExp(
    r'(\p{L})\s+till\s+(?:servering|garnering|dekoration)\s*$',
    caseSensitive: false,
    unicode: true,
  );

  /// "1 egg, lightly beaten" and "1 cup butter (room temperature)" without the
  /// description, which the parser otherwise keeps in the name. A description
  /// with any other word in it stays: the word may be a food.
  static String _withoutEnglishTail(String raw) {
    final at = raw.indexOf(_tailStart);
    if (at == -1) return raw;
    List<String> words(String text) => [
      for (final m in _word.allMatches(text.toLowerCase())) m[0]!,
    ];
    final tail = words(raw.substring(at));
    final head = words(raw.substring(0, at));
    return tail.isNotEmpty &&
            tail.every(MatchCertainty.describesInEnglish) &&
            !head.every(MatchCertainty.describes)
        ? raw.substring(0, at).trim()
        : raw;
  }

  /// English food words that end like a Swedish plural and are none.
  static const _englishSingulars = {
    'batter', 'beer', 'burger', 'butter', 'cauliflower', 'caviar', //
    'chowder', 'cider', 'coriander', 'cracker', 'cucumber', 'flounder',
    'ginger', 'grouper', 'lager', 'lavender', 'liver', 'lobster', 'nectar',
    'oyster', 'paneer', 'pear', 'pepper', 'porter', 'powder', 'shoulder',
    'snapper', 'sugar', 'sunflower', 'sweetener', 'vinegar', 'water',
  };

  /// [name] with the ending the normalizer took for a Swedish plural put
  /// back, when [text] holds the English word: "beer" cut to "be" reads as
  /// beetroot, "peanut butt" as cookie butter.
  static String _uncut(String name, String text) {
    final cut = name.split(' ').last;
    for (final m in _word.allMatches(text.toLowerCase())) {
      final word = m[0]!;
      if (word.length == cut.length + 2 &&
          word.startsWith(cut) &&
          _englishSingulars.contains(word)) {
        return name + word.substring(cut.length);
      }
    }
    return name;
  }

  /// The names in a row several ingredients ran together in: each piece read
  /// as a row of its own, and any known food word a piece still hides, since
  /// an ingredient without an amount starts no piece ("ströbröd salt smör").
  static List<({String parsed, String normalized})> _namesOfMerged(
    List<String> pieces,
    Set<String>? additionalKnown,
    Set<String>? joins,
  ) {
    final known = additionalKnown ?? KnownIngredients.all;
    final seen = <String>{};
    return [
      for (final piece in pieces) ...[
        for (final part in read(
          piece,
          additionalKnown: additionalKnown,
          joins: joins,
        ).names)
          if (seen.add(part.normalized)) part,
        for (final word in _word.allMatches(piece.toLowerCase()))
          for (final part in of(word[0]!, additionalKnown: additionalKnown))
            if (_names(part, (n) => known.contains(n.toLowerCase())) &&
                seen.add(part.normalized))
              part,
      ],
    ];
  }

  /// "ren vaniljextrakt" is pure vanilla, not reindeer.
  static final _pure = RegExp(
    r'(?<![a-zåäö])ren\s+(vanilj|kakao|choklad|lönnsirap|honung|apelsin)',
    caseSensitive: false,
  );

  /// "2 cloves garlic" is garlic, not the spice.
  static final _garlicClove = RegExp(
    r'(?<![a-zåäö])cloves?\s+(?:of\s+)?(garlic)(?![a-zåäö])',
    caseSensitive: false,
  );

  /// "mörk choklad (eller ljus)", "ljus- eller mörk choklad": a row that names
  /// a light or white one too is not the dark one only.
  static final _otherChocolate = RegExp(
    r'(?<![a-zåäö])(?:ljus|vit)[at]?(?![a-zåäö])',
    caseSensitive: false,
  );
  static final _darkChocolate = RegExp(
    r'(?<![a-zåäö])mörk\s+(choklad)(?![a-zåäö])',
    caseSensitive: false,
  );
  // "white or dark chocolate" names white chocolate too (dairy), not egg white.
  // Never fire on "and" or after egg-white words ("1 egg white or dark chocolate").
  static final _whiteOrChocolate = RegExp(
    r'(?<![a-zåäö])(white)\s+(or|/)\s+((?:dark|milk)\s+chocolate)'
    r'(?![a-zåäö])',
    caseSensitive: false,
  );
  static final _eggWhiteWord = RegExp(
    r'(?<![a-zåäö])(?:eggs?|yolks?|albumen|beaten|whisked|whipped|'
    r'separated|stiff|soft|frothy|fluffy|large|medium|small|extra[- ]large)'
    r'(?![a-zåäö])',
    caseSensitive: false,
  );

  /// "margarin 40%": that little fat is lättmargarin, which often has milk.
  /// Not "matfett": "nötfärs, 10 % matfett" says how fat the mince is.
  static final _lowFat = RegExp(
    r'(?<![\d,.])[1-5]?\d(?:[,.]\d+)?[\s-]*(?:%|procent)',
    caseSensitive: false,
  );
  static final _margarine = RegExp(
    '(?<![a-zåäö])$_margarineName(?![a-zåäö])',
    caseSensitive: false,
  );
  static const _margarineName =
      r'(?:lätt[\s-]+|växt|bak|bords)?margarin(?:et|e)?';

  static const _light = '(?:lätt|light|low[ -]fat|reduced[ -]fat)';

  /// "margarin (lätt)", "margarin, lätt", "margarine (unsalted, low fat)"
  /// (BUT-2716). Not "margarin, lätt smält", which says how it is prepared.
  /// The groups keep what else stands inside "(lätt, laktosfri)" or
  /// "(unsalted, low fat)".
  static final _lightMargarine = RegExp(
    '(?<![a-zåäö])$_light[\\s-]+$_margarineName(?![a-zåäö])|'
    '(?<![a-zåäö])$_margarineName'
    '(?:\\s*\\(\\s*$_light\\s*\\)|'
    '\\s*(\\()\\s*$_light\\s*,|'
    '\\s*(\\([^(),;/]*),\\s*$_light(?=\\s*[,;/)])|'
    '(?:(?:\\s*,\\s*(?:rumsvarmt?|mjukt?|osaltat|unsalted|salted|softened|melted))*'
    '\\s*,\\s*|\\s+)$_light'
    r'(?=\s*(?:$|[.,;/()\d]|(?:eller|or|och|and|plus)\s)))',
    caseSensitive: false,
  );

  static final _parenthesis = RegExp(r'\(([^()]*)\)');
  static final _parenWith = RegExp(
    r'^\s*(?:med|with)\s+',
    caseSensitive: false,
  );

  /// "pasta (med mjölk, utan ägg, soja)": from here on the list names what the
  /// food lacks.
  static final _leftOut = RegExp(
    '(?<![a-zåäö])(?:utan|ej|inte|without|not|no)(?![a-zåäö])',
  );

  /// "smör (till formen)" and "mjölk (se recept)" say nothing about what the
  /// food is made of.
  static final _aboutTheUse = RegExp(
    '(?<![a-zåäö])(?:till|för|se|istället|for|see|instead)(?![a-zåäö])',
  );
  static final _forExample = RegExp(
    '(?<![a-zåäö])(?:till exempel|for example)(?![a-zåäö])',
  );
  static final _or = RegExp(r'^\s*(?:eller|or)\s', caseSensitive: false);
  static final _eitherWord = RegExp(r'\s(?:eller|or)\s', caseSensitive: false);
  static final _either = RegExp(
    r'[,;/]|\s(?:eller|or|och|and)\s',
    caseSensitive: false,
  );

  /// "vegansk ost. smör": a full stop after a whole word, not "msk." or "ev.".
  static final _fullStop = RegExp(
    r'(?<=[a-zåäö]{3})'
    r'(?<!(?:msk|tsk|krm|pkt|pkg|frp|förp|evt|tbsp|tsp|lbs|resp|max))'
    r'\.\s+(?=[a-zåäö])',
    caseSensitive: false,
  );

  static final _tailStart = RegExp('[,;(]');
  static final _word = RegExp('[a-zåäöéü]+');
  static final _comma = RegExp('[,;]');

  /// The known foods in the pieces of [parsed] after its first comma: a piece
  /// that is no known food ("hackad", "till servering") adds nothing, so a
  /// description never turns into a name, and "lite smör" is still smör.
  static List<({String parsed, String normalized})> _foodsAfterComma(
    String parsed,
    List<({String parsed, String normalized})> Function(String) partsOf,
    bool Function(String) isKnown,
  ) {
    final found = <({String parsed, String normalized})>[];
    for (final piece in parsed.split(_comma).skip(1)) {
      // "lök, gula, stora": "gula" is also a name for egg yolks.
      if (IngredientAlternatives.describesOnly(piece.trim())) continue;
      final whole = [
        for (final p in partsOf(piece))
          if (_names(p, isKnown) && !MatchCertainty.describes(p.normalized)) p,
      ];
      if (whole.isNotEmpty) {
        found.addAll(whole);
        continue;
      }
      // "lite smör" reads as an amount and no food; the words one by one do.
      for (final word in piece.trim().split(RegExp(r'\s+'))) {
        if (MatchCertainty.describes(word)) continue;
        for (final p in partsOf(word)) {
          if (_names(p, isKnown)) found.add(p);
        }
      }
    }
    return found;
  }

  /// A known name that is a word of the part, give or take a plural or
  /// definite ending: "smält smör" names "smör" and "tomater" names "tomat",
  /// but "mald svartpeppar" does not name "mal" (a fish), nor "klippt dill"
  /// "kli", nor "filé" "fil".
  static bool _names(
    ({String parsed, String normalized}) part,
    bool Function(String) isKnown,
  ) {
    if (!isKnown(part.normalized)) return false;
    final name = part.normalized.split(' ').last;
    final stem = RegExp(r'[ae]$').hasMatch(name)
        ? name.substring(0, name.length - 1)
        : name;
    return part.parsed
        .toLowerCase()
        .split(RegExp(r'[\s,;:()/+]+'))
        .any(
          (word) =>
              word == name ||
              // "mager" is no form of "mage".
              (!MatchCertainty.describes(word) && _isFormOf(word, name, stem)),
        );
  }

  static bool _isFormOf(String word, String name, String stem) =>
      (word.startsWith(name) &&
          (_endings.contains(word.substring(name.length)) ||
              _pieces.contains(
                word.substring(name.length).replaceFirst(RegExp('^s'), ''),
              ))) ||
      (word.startsWith(stem) && _endings.contains(word.substring(stem.length)));

  // "hasselnötskärnor" is hazelnuts, "dillkvistar" is dill.
  static const _pieces = {
    'kärnor',
    'kärna',
    'kvistar',
    'kvist',
    'huvud',
    'huvuden',
    'blad',
    'klyftor',
    'klyfta',
    'bitar',
    'skivor',
    'strimlor',
    'kuber',
    'filé',
    'filéer',
    'fileer',
    'flingor',
    'pulver',
    'frukt',
    'frukter',
  };

  static const _endings = {
    'r',
    'n',
    's',
    't',
    'a',
    'e',
    'er',
    'ar',
    'or',
    'en',
    'et',
    'na',
    'ter',
    'erna',
    'arna',
    'orna',
    'ens',
    'ets',
  };
}
