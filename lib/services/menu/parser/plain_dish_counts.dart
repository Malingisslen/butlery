/// Rewrites the ways a wish counts its middagar and luncher into the one form
/// the parser and `counted_weeks.dart` read, number before meal (BUT-2548):
/// "middagar: 15", "en radda middagar, säg 12" and "nine lunches" become "15
/// middagar", "12 middagar" and "9 luncher". Only numbers, words for a meal and
/// the words that lead to them are moved or taken out. Where a part says no to
/// something, or names an allergy, what it lists is left as it stands. Pure:
/// no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/dish_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/listed_dishes.dart';
import 'package:butlery/services/menu/parser/meal_words.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/clause_parser.dart';
import 'package:butlery/services/menu/parser/week_spellings.dart';

const _s = wordStart;
const _e = wordEnd;

/// [prompt] with every count of middagar and luncher it holds in plain form,
/// and as it was typed when there is nothing to change.
String withPlainDishCounts(String prompt, Lexicon lexicon) {
  final typed = prompt.toLowerCase();
  final plain = [
    ListLines(lexicon),
    _NumberWords(lexicon),
    MealWords(lexicon),
    _CountPlaces(lexicon),
    ListedDishes(lexicon),
  ].fold(typed, (s, reader) => reader.rewrite(s));
  return plain == typed ? prompt : plain;
}

class _NumberWords extends CountRewriter {
  _NumberWords(super.lexicon);

  @override
  List<String Function(String)> get steps => [_money, _numberWords, _twiceSaid];

  late final _inBrackets = RegExp('$_s($n)\\s*\\(\\s*(\\d+)\\s*(?:st)?\\)');

  /// "Tio (10) middagar".
  String _twiceSaid(String s) => s.replaceWords(
    _inBrackets,
    (m) => numbers.read(m.group(1)) == numbers.read(m.group(2))
        ? m.group(1)!
        : m.group(0)!,
  );

  static final _amount = RegExp(
    '(?<=(?:^|[.,;!?\\n])\\s*)(?:(?:max|högst|under|ca|cirka|ungefär)\\s+)?\\d(?:\\d|[^\\S\\n])*(?:kr|kronor|spänn)$_e',
  );

  /// "800 kr på två veckor" is no eight hundred dishes.
  String _money(String s) => s.replaceWords(_amount, (_) => 'budget');

  static final _dozens = RegExp(
    '$_s(?<half>ett\\s+halvt\\s+|half\\s+a\\s+)?(?:ett\\s+|an?\\s+)?'
    '(?<of>dussin|tiotal|dozen)$_e(?:\\s+(?:av|of)$_e)?',
  );
  static const _english = {
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
    'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
    'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
    'seventeen': 17, 'eighteen': 18, 'nineteen': 19, 'twenty': 20,
  };
  static final _englishNumber = RegExp(
    '$_s(${_english.keys.join('|')})$_e(?!\\s+(?:weeks?|people|persons?|adults?|'
    'kids?|children|servings?|of\\s+(?:us|the|my|our)|min[a-z]*|hours?)$_e)',
  );

  late final _englishAsk = RegExp(
    '(?<=(?:^|[.,;!?\\n])\\s*)(?:hi|hello|please|(?:i|we)\\s+(?:want|need|would\\s+like)|give\\s+(?:me|us)|'
    '(?:can|could)\\s+you\\s+(?:please\\s+)?(?:plan|make|give\\s+(?:me|us))|plan|make)\\s+(?=$n)',
  );

  String _numberWords(String s) {
    final out = withDigitsOverTwenty(
      s.replaceWords(
        _dozens,
        (m) =>
            '${(m.namedGroup('of') == 'tiotal' ? 10 : 12) ~/ (m.namedGroup('half') == null ? 1 : 2)}',
      ),
    );
    if (!englishMeals.hasMatch(out)) return out;
    return out
        .replaceWords(
          _englishNumber,
          // "One of each" and "no one" count nothing.
          (m) => m.group(1) == 'one' ? m.group(0)! : '${_english[m.group(1)]}',
        )
        .replaceWords(_englishAsk, (_) => '');
  }
}

class _CountPlaces extends CountRewriter {
  _CountPlaces(super.lexicon);

  @override
  List<String Function(String)> get steps => [
    _withoutAsk,
    _moreThan,
    _withoutLead,
    _changedMind,
    _countAfter,
  ];

  // --- Words before the number ---

  /// "Vi vill ha elva middagar varav fyra vegetariska": the parser finds the
  /// number of such a wish only where the part begins with it.
  late final _ask = RegExp(
    '(?<=(?:^|[.,;!?\\n])\\s*)(?:(?:jag|vi)\\s+)?(?:vill\\s+(?:gärna\\s+)?ha|behöver|önskar|'
    'skulle\\s+(?:vilja\\s+ha|behöva)|planera|fixa|ge\\s+(?:oss|mig))\\s+'
    '(?=$n\\s+(?:st\\.?\\s+|stycken\\s+)?(?:$dishKind$dishKindJoint){0,4}$mealNoun$_e)',
  );
  String _withoutAsk(String s) => s.replaceWords(_ask, (_) => '');

  /// "Fler än 7 middagar, säg 9".
  late final _more = RegExp(
    '(?<!$_s(?:inte|ej|aldrig|not|no)\\s+)$_s(?:fler|mer|more)\\s+(?:än|than)\\s+(?<n>$n)'
    '(?<said>\\s+(?:$dishKind$dishKindJoint){0,4}$mealNoun)$_e'
    '(?:\\s*,\\s*(?:$aboutWords\\s+)+(?<exact>$n)(?=\\s*(?:\$|[.,;!?)\\n])))?',
  );
  String _moreThan(String s) => s.replaceWords(_more, (m) {
    final least = numbers.read(m.namedGroup('n'));
    if (least == null) return m.group(0)!;
    return '${m.namedGroup('exact') ?? least + 1}${m.namedGroup('said')}';
  });

  static const _sheet =
      '(?:förslag|idéer|idé|tips|inspiration|recept|samling|uppsättning|omgång|'
      '(?:mat|vecko|middags|lunch|familje|inköps)?(?:lista|meny|matsedel|plan|schema|planering)|'
      'menu|list|plan|set)';

  /// "Ett förslag på 10 middagar": the one is the list, not the dishes.
  late final _leads = RegExp(
    '$_s(?:en|ett|1|a|an)\\s+(?<kinds>(?:(?!$mealNoun)[a-zåäö]+\\s+){0,2})$_sheet\\s+'
    '(?:på|med|för|till|över|om|av|innehållande|som\\s+har|with|of|for)\\s+'
    '(?:(?:typ|cirka|ca|ungefär|totalt|minst|about)\\s+)?'
    '(?=$n\\s+(?:st\\.?\\s+|stycken\\s+)?(?:$dishKind$dishKindJoint){0,4}$mealNoun$_e)',
  );
  static final _plainSheet = RegExp(
    '^(?:ny|hel|bra|fin|enkel|liten|lång|komplett|nytt|helt|enkelt|litet|kort)\$',
  );
  String _withoutLead(String s) => s.replaceWords(_leads, (m) {
    final kinds = m.namedGroup('kinds')!.trim();
    return kinds.isEmpty || _plainSheet.hasMatch(kinds) ? '' : '$kinds, ';
  });

  // --- A number that takes another back ---

  static const _takesBack =
      '(?:nej|nä|nja|näe|oj|ops|oops|förresten|menar|menade|rättelse|snarare|ändra|ändrar|'
      'vänta|förlåt|sorry|actually|wait|mean|no)';
  static const _between =
      '(?:$_takesBack|eller|men|fast|jag|vi|till|gör|det|ta|tar|blir|ska|vara|kör|säger|säg|'
      'make|it|that|i|hellre|nu|faktiskt|ju|visst)';
  static const _after =
      '(?:\\s*(?:st|stycken|räcker|istället|i\\s+stället|blir\\s+bra|instead|förresten|är\\s+bättre)$_e)*';
  late final _back =
      '\\s*[,.;!?–-]*\\s*(?:$_between$_e[\\s,.!]+)*?$_takesBack$_e[\\s,.!]+(?:$_between$_e[\\s,.!]+)*';
  late final _mindAfter = RegExp(
    '$_s(?<n1>$n)(?<kinds>\\s+(?:$dishKind$dishKindJoint){0,4})(?<meal>$mealNoun)$_e'
    '$_back(?<n2>$n)$_after(?:\\s+(?<again>$mealNoun)$_e)?'
    '(?=\\s*(?:\$|[.,;!?)\\n]|(?:tack|please|utan|för|till|och|samt|plus|med)$_e))',
  );
  late final _onlyNow = RegExp(
    '$_s$n(?<kinds>\\s+(?:$dishKind$dishKindJoint){0,4})(?<meal>$mealNoun)\\s*,?\\s+(?:men|fast)\\s+'
    '(?:(?:nu|idag|i\\s+dag|den\\s+här\\s+gången|det)\\s+)*(?:bara|räcker\\s+(?:det\\s+)?med|endast)\\s+(?<n2>$n)'
    '(?=\\s*(?:st|stycken)?\\s*(?:\$|[.,;!?)\\n]))',
  );
  late final _mindBefore = RegExp(
    '$_s$n(?:\\s+(?:st|stycken))?$_back(?=$n\\s+(?:$dishKind$dishKindJoint){0,4}$mealNoun$_e)',
  );
  late final _notThis = RegExp(
    '${_s}inte\\s+(?:bara\\s+)?$n\\s+(?<kinds>(?:$dishKind$dishKindJoint){0,4})(?<meal>$mealNoun)\\s*,?\\s+'
    'utan\\s+(?<n>$n)(?:\\s+(?:st|stycken))?(?:\\s+(?<again>$mealNoun)$_e)?'
    '(?=\\s*(?:\$|[.,;!?)\\n]))',
  );

  String _changedMind(String s) => s
      .replaceWords(_mindAfter, (m) {
        final meal = m.namedGroup('meal')!;
        if ((m.namedGroup('again') ?? meal) != meal) return m.group(0)!;
        return '${m.namedGroup('n2')}${m.namedGroup('kinds')}$meal';
      })
      .replaceWords(_mindBefore, (_) => '')
      .replaceWords(
        _onlyNow,
        (m) =>
            '${m.namedGroup('n2')}${m.namedGroup('kinds')}${m.namedGroup('meal')}',
      )
      .replaceWords(_notThis, (m) {
        final meal = m.namedGroup('meal')!;
        if ((m.namedGroup('again') ?? meal) != meal) return m.group(0)!;
        return '${m.namedGroup('n')} ${m.namedGroup('kinds')}$meal';
      });

  // --- A number after the meal ---

  static const _pieces =
      '(?:st|stycken|of\\s+them|in\\s+total|i\\s+antal|totalt|sammanlagt|olika)';
  static const _vague =
      '(?:(?:en|ett|1|a)\\s+(?:hel\\s+)?(?:radda|gäng|hög|bunt|massa|drös|antal|lista|samling|'
      'uppsättning|bunch|list|serie|rad)(?:\\s+(?:med|på|av|of))?|många|flera|några|lite|'
      'massor(?:\\s+(?:med|av))?|ett\\s+par|some|a\\s+few|olika)';
  late final _numberAfter = RegExp(
    '(?:$_s$_vague\\s+)?(?<kinds>$_s(?:$dishKind$dishKindJoint){0,3})?'
    '$_s(?<meal>middag(?:ar)?|lunch(?:er)?)$_e(?<box>\\s+matlådor$_e)?'
    '(?<more>\\s+(?:utan|med|för|till)\\s+[^,.;:!?\\n\\d]{2,40}?(?=\\s*:))?'
    '(?:\\s+(?:behöver|vill|önskar)\\s+(?:jag|vi)(?:\\s+ha)?)?'
    '(?<sep>\\s*[:=x×*,.!(–-]?\\s*)(?<about>(?:$aboutWords\\s+)*)'
    '(?<n>$n)(?<st>\\s*$_pieces$_e)*(?:\\s*\\))?'
    '(?=\\s*(?:\$|[.,;!?)\\n](?!\\d)|(?:tack|please|pls|utan|med|för|till|och|samt|plus|som|på)$_e(?!\\s+\\d)))',
  );
  String _countAfter(String s) => s.replaceWords(_numberAfter, (m) {
    final meal = m.namedGroup('meal')!;
    final sep = m.namedGroup('sep')!.trim();
    final isCount =
        RegExp('[:=x×*]').hasMatch(sep) ||
        m.namedGroup('st') != null ||
        meal.endsWith('er') ||
        meal.endsWith('ar');
    final before = s.substring(0, m.start + _mealAt(m));
    if (!isCount || endsInCount(before)) return m.group(0)!;
    final plural = meal.startsWith('lunch') ? 'luncher' : 'middagar';
    final kinds = m.namedGroup('kinds').orEmpty();
    final ours = hasAnyModifier(kinds.trim(), lexicon) ? kinds : '';
    final said =
        '${m.namedGroup('n')} $ours$plural${m.namedGroup('box').orEmpty()}'
        '${m.namedGroup('more').orEmpty()}';
    return ours.isEmpty ? '$kinds$said' : said;
  });

  static int _mealAt(RegExpMatch m) =>
      m.group(0)!.indexOf(RegExp('$_s${m.namedGroup('meal')!}$_e'));
}
