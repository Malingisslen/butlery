/// Reads a list of dishes, each with its number, as counts of one meal: "3
/// soppor, 3 grytor och 3 sallader till lunch" (BUT-2548). A list that says no
/// to something or names an allergy is left as it stands. Pure: no I/O.
library;

import 'package:butlery/services/menu/parser/dish_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _s = wordStart;
const _e = wordEnd;

/// A list with a line for each dish, or with nothing between them, as one with
/// commas.
class ListLines extends CountRewriter {
  ListLines(super.lexicon);

  @override
  List<String Function(String)> get steps => [_apart, _oneOfMany, _onOneLine];

  static final _joinedNumber = RegExp(
    '(?<=\\d)(?=(?:st|stycken|ggr|gånger|x)$_e)',
  );
  late final _each = RegExp('($_s$n)\\s*(?:x|×|\\*)\\s*(?=([a-zåäö]{3,})$_e)');
  late final _veg = RegExp('($_s$n\\s+(?:st\\s+)?)veg$_e');

  /// "4st soppa" and "4 x soppa" as "4 st soppa" and "4 soppa". The sign
  /// goes only from a bare list: "5 x fisk, strunta i fisk" refuses fish, and
  /// "5 fisk, strunta i fisk" counts it.
  String _apart(String s) => s
      .replaceWords(_joinedNumber, (_) => ' ')
      .replaceWords(
        _each,
        (m) => _isDish(m.group(2)!) && _isBareList(s)
            ? '${m.group(1)} '
            : m.group(0)!,
      )
      .replaceWords(_veg, (m) => '${m.group(1)}vego');

  static final _listWord = RegExp(
    '^(?:x|st|stycken|och|samt|till|som|för|tack|middag[a-zåäö]*|lunch[a-zåäö]*)\$',
  );
  static final _anyWord = RegExp('[a-zåäö]+');
  bool _isBareList(String s) => _anyWord
      .allMatches(s)
      .map((w) => w.group(0)!)
      .every(
        (w) => _listWord.hasMatch(w) || _isDish(w) || numbers.read(w) != null,
      );

  /// "Fisk", and "fiskrätter" too.
  bool _isDish(String word) =>
      isDishWord(word, lexicon) ||
      word.endsWith('rätter') &&
          isDishWord(word.substring(0, word.length - 'rätter'.length), lexicon);

  late final _countedWord = RegExp('($_s$n\\s+)([a-zåäö]{4,})$_e');

  /// "3 gratänger" as "3 gratäng", where the lexicon knows the dish by that.
  String _oneOfMany(String s) => s.replaceWords(_countedWord, (m) {
    final word = m.group(2)!;
    final formats = lexicon.of(LexiconCategory.formatStems);
    if (isDishWord(word, lexicon) || word.length < 5) return m.group(0)!;
    for (final one in [
      word.substring(0, word.length - 2),
      '${word.substring(0, word.length - 2)}a',
      word.substring(0, word.length - 1),
    ]) {
      if (formats.containsKey(one)) return '${m.group(1)}$one';
    }
    return m.group(0)!;
  });

  static final _underHeading = RegExp(r':\s*\n\s*(?:[-*•]\s*)?');
  static final _nextLine = RegExp(r'\s*\n\s*(?:[-*•]\s*)?(?=\d)');
  static const _piece = '(?:(?:st\\.?|stycken)\\s+)?(?:med\\s+)?';
  late final _sideBySide = RegExp(
    '$_s($n\\s+$_piece([a-zåäö]+))(?:\\s*/\\s*|\\s+)(?=$n\\s+$_piece([a-zåäö]+))',
  );

  /// "3 fisk 3 kyckling 3 vego", and a list with one dish to a line, as a list
  /// with commas.
  String _onOneLine(String s) => s
      .replaceWords(_underHeading, (_) => ': ')
      .replaceWords(_nextLine, (_) => ', ')
      .replaceWords(
        _sideBySide,
        (m) => _isDish(m.group(2)!) && _isDish(m.group(3)!)
            ? '${m.group(1)}, '
            : m.group(0)!,
      );
}

class ListedDishes extends CountRewriter {
  ListedDishes(super.lexicon);

  @override
  List<String Function(String)> get steps => [_listed, _divided];

  /// "3 soppor", "5 med fisk", "2 st vegetariska".
  late final _item =
      '$n\\s+(?:(?:st\\.?|stycken)\\s+)?(?!$notDishes|$mealNoun)[a-zåäö-]+(?:\\s+(?!$_ends)[a-zåäö-]+){0,2}?';
  static const _ends = '(?:till|för|som|och|samt|plus|i|på|tack|please)$_e';
  static const _and =
      '(?:\\s*[,+&]\\s*(?:(?:och|samt)\\s+)?|\\s+(?:och|samt|plus)\\s+)';
  late final _list = '$_item(?:$_and$_item)+';
  late final _listFor = RegExp(
    '$_s(?<list>$_list)\\s+(?:till|för|som)\\s+(?:våra\\s+)?(?<meal>middag|lunch)(?:en|arna|ar|erna|er)?$_e',
  );
  late final _listUnder = RegExp(
    '$_s(?:till\\s+)?(?<meal>middag|lunch)(?:en|arna|ar|erna|er)?'
    '(?<led>\\s*:|\\s+(?:vill\\s+(?:jag|vi)\\s+ha|behöver\\s+(?:jag|vi)|blir\\s+det|tar\\s+vi))?\\s*'
    '(?<list>$_list)(?=\\s*(?:\$|[.,;!?)\\n]|(?:tack|please|till|för)$_e))',
  );
  late final _firstWords = RegExp(
    '$_s$n\\s+(?:(?:st\\.?|stycken|med)\\s+)*([a-zåäö]+)',
  );
  late final _itemStart = RegExp(
    '(?<=^|$_and)($n)(?:\\s+(?:st\\.?|stycken)$_e)?',
  );

  String _listed(String s) {
    String shared(RegExpMatch m) {
      final list = m.namedGroup('list')!;
      // "Minst 2 nötfria, 3 grytor" keeps nuts from them all only while the
      // first names no meal.
      if (saysNo(list) || demandsFree(list)) return m.group(0)!;
      final meal = m.namedGroup('meal') == 'lunch' ? 'luncher' : 'middagar';
      return list.replaceWords(_itemStart, (i) => '${i.group(1)} $meal');
    }

    return s.replaceWords(_listFor, shared).replaceWords(_listUnder, (
      m,
    ) {
      // "Middag 18 juni, 3 fisk" has nothing that says a list follows.
      final isList =
          m.namedGroup('led') != null ||
          _firstWords
              .allMatches(m.namedGroup('list')!)
              .every((w) => isDishWord(w.group(1)!, lexicon));
      return !isList || endsInCount(s.substring(0, m.start))
          ? m.group(0)!
          : shared(m);
    });
  }

  /// "7 middagar: 3 fisk och 4 kyckling" counts the same dishes twice.
  late final _parts = RegExp(
    '$_s(?<n>$n)(?<said>\\s+(?:$dishKind$dishKindJoint){0,4}$mealNoun)\\s*(?:[:(,]|,?\\s*(?:alltså|dvs))\\s*'
    '(?<list>$_list)\\)?(?=\\s*(?:\$|[.;!?)\\n]))',
  );
  String _divided(String s) => s.replaceWords(_parts, (m) {
    final list = m.namedGroup('list')!;
    final total = numbers.read(m.namedGroup('n'));
    final parts = [
      for (final i in _itemStart.allMatches(list))
        numbers.read(i.group(1)) ?? 0,
    ];
    if (saysNo(list) || parts.fold(0, (a, b) => a + b) != total) {
      return m.group(0)!;
    }
    final joined = list.replaceWords(RegExp(_and), (_) => ' och ');
    return '${m.namedGroup('n')}${m.namedGroup('said')} varav $joined';
  });
}
