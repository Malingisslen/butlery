import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/match_certainty.dart';
import 'package:butlery/services/tagging/own_parts.dart';
import 'package:butlery/services/tagging/rival_name.dart';
import 'package:butlery/services/tagging/words_beside.dart';

/// What the registry answers about a name.
typedef FoodsFor = Future<List<IngredientData>> Function(String name);

/// A food a recipe row names that nothing read from the row holds: misspelled
/// ("jordnltssmör" read as butter), or written where the parser did not look
/// ("ris, rakor"). The row then proves nothing free (BUT-2678).
///
/// A guess only ever takes a FREE away. A word that is itself a registry name
/// is that food, however near another it is: "mjöl" is no misspelled "mjölk".
abstract final class UnshownFood {
  /// The first word or words of [line] that name a food holding more than
  /// [hits], what was read from it, or null. [named] answers with the foods a
  /// name belongs to, [near] with the ones a slip of the keys away.
  static Future<String?> on({
    required String line,
    required List<IngredientData> hits,
    required FoodsFor named,
    required FoodsFor near,
  }) async {
    final held = {for (final hit in hits) ...hit.properties};
    final own = {
      for (final hit in hits)
        for (final name in [
          hit.swedish,
          hit.english,
          ...hit.aliasesSv,
          ...hit.aliasesEn,
        ])
          ..._words(name),
    };
    final ownNames = {
      for (final hit in hits)
        for (final name in [hit.swedish, ...hit.aliasesSv])
          _words(name).join(' '),
    };
    for (final (:phrase, :isAdded) in _phrases(line)) {
      final words = _words(phrase);
      if (words.isEmpty) continue;
      final settled = List.filled(words.length, false);
      for (var length = 4; length > 0; length--) {
        for (var at = 0; at + length <= words.length; at++) {
          if (settled.sublist(at, at + length).contains(true)) continue;
          final run = words.sublist(at, at + length).join(' ');
          if (length == 1 && _saysNothing(run, own)) {
            settled[at] = true;
            continue;
          }
          if (ownNames.contains(run)) {
            settled.fillRange(at, at + length, true);
            continue;
          }
          final foods = await named(run);
          if (foods.isEmpty) continue;
          settled.fillRange(at, at + length, true);
          if (foods.every((f) => RivalName.holdsMore(f.properties, held))) {
            return run;
          }
        }
      }
      for (var length = 1; length <= 4; length++) {
        for (var at = 0; at + length <= words.length; at++) {
          if (!settled.sublist(at, at + length).contains(false)) continue;
          final run = words.sublist(at, at + length).join();
          for (final name in {run, if (length == 1) ..._firstParts(run, own)}) {
            // A short piece of a row or a word is near too many names.
            if (name.length < (name == words[at] ? 2 : 4)) continue;
            final foods = await near(name);
            if (foods.any(
              (f) => RivalName.holdsMore(f.properties, held, sulfites: true),
            )) {
              return words.sublist(at, at + length).join(' ');
            }
          }
        }
      }
      // "Ris, zhoug och persilja": a word nobody knows, alone where the row
      // names one more food.
      if (isAdded && !words.any(_wish.contains)) {
        for (var at = 0; at < words.length; at++) {
          if (!settled[at] &&
              (at == 0 || settled[at - 1]) &&
              (at + 1 == words.length || _and.contains(words[at + 1])) &&
              words[at].length > 2 &&
              !_saysHow.hasMatch(words[at])) {
            return words[at];
          }
        }
      }
    }
    return null;
  }

  /// "Jordnlts" in "jordnltskaka" read as cake.
  static Iterable<String> _firstParts(String word, Set<String> own) sync* {
    for (final food in own) {
      if (food.length < 3 || !word.endsWith(food)) continue;
      final first = word.substring(0, word.length - food.length);
      if (_kinds.contains(first) || MatchCertainty.describes(first)) continue;
      yield first;
      if (first.endsWith('s')) yield first.substring(0, first.length - 1);
    }
  }

  static bool _saysNothing(String word, Set<String> own) =>
      own.contains(word) ||
      word.length < 2 ||
      _plain.contains(word) ||
      _ownPart.hasMatch(word) ||
      _free.hasMatch(word) ||
      GroceryBrands.isBrand(word) ||
      MatchCertainty.describes(word) ||
      WordsBeside.sayNothing(word, afterMed: false);

  /// "Skinn" and "blad" are parts of the food before them.
  static final _ownPart = RegExp(OwnParts.words);

  // dart format off
  /// Ordinary words on a row that a slip would make a food of ("blad" is near
  /// "blod", "kilo" near "filo"), or that the registry has as a name of one
  /// ("halvmogen", a cheese). A word that is itself a likely slip of an
  /// allergen stays out: "mör" can be "smör" and "eg" can be "egg".
  static const _plain = {
    'all', 'an', 'bag', 'big', 'bl', 'bob', 'box', 'bred', 'din', 'där',
    'då', 'el', 'fet', 'fex', 'finkornig', 'former', 'frön', 'fylld', 'färger', 'gå', 'ha', 'half', 'halv',
    'halvmogen', 'han', 'har', 'hen', 'holländsk', 'hos', 'häll',
    'hängmörad', 'här', 'if', 'in', 'it', 'ju', 'jämn', 'kilo', 'ko', 'kok',
    'kort', 'köket', 'leaf', 'len', 'less', 'long', 'lång', 'låt', 'lös',
    'man', 'minus', 'naturell', 'naturella', 'no', 'nog', 'ok', 'on', 'one', 'osv', 'port', 'ren',
    'rör', 'schweizisk', 'sek', 'semitorkade', 'sen', 'sic', 'sig', 'ska',
    'skär', 'slätt', 'smal', 'sort', 'sorter', 'spansk', 'stick', 'stk',
    'standard', 'sött', 'tag', 'tex', 'tin', 'typ', 'tärnat', 'ung', 'unsweetened',
    'vi', 'vid', 'vill', 'vita', 'väl', 'än',
  };
  // dart format on

  /// First parts that name a kind of the food after them.
  static const _kinds = {
    'lätt', 'mat', 'snack', 'stick', 'rårör', 'höns', 'grön', 'mini', //
  };

  /// "Skalade", "brynt", "sköljd", "delen": what was done with the food, or
  /// which of it.
  static final _saysHow = RegExp(r'(?:ad|ade|[jlr]d|da|[rsv]na|iga?|t|ed|en)$');

  static const _and = {'och', 'and', 'samt', 'eller', 'or'};

  /// "Gärna fullkorn", "efter tycke", "några blad", "ca 2 förp".
  static const _wish = {
    'gärna',
    'helst',
    'efter',
    'några',
    'per',
    'som',
    'eventuellt',
    'preferably',
    'förp',
  };

  static final _free = RegExp(r'(?:fri|fritt|fria|free)$');

  /// Not the comma in "1,5 l" or abbreviation periods like "ev.".
  static final _break = RegExp(
    r'[;:()/+&–•]|(?<!\d),|,(?!\d)|'
    r'(?<=[a-zåäö]{3})(?<!(?:msk|tsk|krm|pkt|pkg|frp|förp|evt|alt|opt|'
    r'approx|tbsp|tsp|lbs|resp|max))\.(?=\s)',
    caseSensitive: false,
  );

  /// From here on the words say what the food is for or without.
  static final _aside = RegExp(
    '(?<![a-zåäöéèü])(?:till|för|att|se|utan|ej|inte|without|for|to|from)'
    '(?![a-zåäöéèü]).*',
  );

  static Iterable<({String phrase, bool isAdded})> _phrases(String line) {
    final text = line.toLowerCase();
    final starts = [0, for (final m in _break.allMatches(text)) m.end];
    return [
      for (final (i, start) in starts.indexed)
        (
          phrase: text
              .substring(
                start,
                i + 1 < starts.length ? starts[i + 1] - 1 : text.length,
              )
              .replaceFirst(_aside, ''),
          isAdded: start > 0 && ',;('.contains(text[start - 1]),
        ),
    ];
  }

  static final _word = RegExp('[a-zåäöéèêüñ]+');
  static List<String> _words(String text) => [
    for (final m in _word.allMatches(text.toLowerCase())) m[0]!,
  ];
}
