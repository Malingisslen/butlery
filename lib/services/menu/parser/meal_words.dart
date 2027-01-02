/// Puts the many words for a counted middag or lunch in plain form: "tolv
/// middagsförslag", "nine lunches", "elva middar" (BUT-2548). Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/dish_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/utils/text/one_slip.dart';

const _s = wordStart;
const _e = wordEnd;

/// A word that says the count is in English.
final englishMeals = RegExp(
  '$_s(?:dinners?|lunch(?:es)?|suppers?|meals|nights|evenings)$_e',
);

class MealWords extends CountRewriter {
  MealWords(super.lexicon);

  @override
  List<String Function(String)> get steps => [
    _mealAfter,
    _lunchBoxes,
    _parted,
    _mealWords,
    _evenings,
    _times,
    _ofEach,
    _andCounts,
  ];

  /// "Sexton måltider, alla middag" and "tio måltider (middag)".
  late final _namedAfter = RegExp(
    '$_s(?<lead>$n\\s+(?:$dishKind$dishKindJoint){0,4})(?:$_dishes)$_e\\s*[,:(.–-]?\\s*'
    '(?:(?:varav\\s+alla|alla|samtliga|allihop|allihopa|bara|endast|enbart|allt|alltså|dvs|det|är|ska|vara|till|som|för)\\s+)*'
    '(?<meal>middag|lunch)(?:en|arna|ar|erna|er)?$_e(?:\\s+(?:allihop|allihopa|alltihop|alla|bara)$_e)?(?:\\s*\\))?'
    '(?=\\s*(?:\$|[.,;!?)\\n]))(?!\\s*,\\s*(?:middag|lunch|frukost))',
  );
  String _mealAfter(String s) => s.replaceWords(_namedAfter, (m) {
    final meal = m.namedGroup('meal') == 'lunch' ? 'luncher' : 'middagar';
    return '${m.namedGroup('lead')}$meal';
  });

  static const _work = '(?:jobb|arbets|kontors)-?';
  static final _workLunches = RegExp('$_s$_work(?=lunche(?:r|rna)$_e)');
  static final _splitBox = RegExp(
    '$_s(lunch(?=[\\s-]*mat)|matt?|lunch)(?:[\\s-]*matt?)?[\\s-]*(?=l[åa]dor$_e)',
  );
  static final _namesLunch = RegExp('$_s(?:$_work)?lunch[a-zåäö]*');
  late final _boxes = RegExp(
    '$_s($n)\\s+(?:(?:st|stycken)\\s+)?(?:matt?-?)?l[åa]dor$_e(?:\\s+(?:till|för|som)\\s+lunch(?:en|er|erna)?$_e)?',
  );
  late final _boxesAfter = RegExp(
    '$_s(?:mat|lunch)lådor\\s*[:,]?\\s*($n)(?:\\s+(?:st|stycken)$_e)?',
  );

  /// "Lunch alltså", "jag äter lunch på jobbet": nothing but what the boxes are.
  static final _lunchAlone = RegExp(
    '(?<=(?:^|[.,;(\\n])\\s*)(?:(?:det|är|alltså|dvs|jag|vi|äter|behöver|vill|ha|till|som)\\s+)*'
    'lunch(?:en|er)?$_e(?:\\s+(?:alltså|på|till|jobbet|kontoret|och|behöver|jag|vi)$_e)*'
    '(?=\\s*(?:\$|[.,;!?)\\n]|\\d))',
  );
  late final _countedLunches = RegExp(
    '$_s$n\\s+(?:(?!(?:till|för|som)$_e)[a-zåäö]+\\s+){0,2}lunch',
  );

  /// "9 matlådor till jobbet, lunch alltså": boxes are lunches where the wish
  /// speaks of lunch and counts no others. Few of them can be leftovers.
  String _lunchBoxes(String typed) {
    final s = typed
        .replaceWords(_workLunches, (_) => '')
        // "Mat lådor" is meant to become one word.
        .replaceAllMapped(
          _splitBox,
          (m) => m.group(1)!.startsWith('m') ? 'mat' : 'lunch',
        );
    if (!_namesLunch.hasMatch(s) ||
        _countedLunches.hasMatch(s) ||
        s
            .split(weekPartBreak)
            .any(
              (p) =>
                  _namesLunch.hasMatch(p) && saysNo(p.split(_namesLunch).first),
            )) {
      return s;
    }
    String lunches(Match m) {
      final count = numbers.read(m.group(1)) ?? 0;
      return count > DateTime.daysPerWeek
          ? '${m.group(1)} luncher matlådor'
          : m.group(0)!;
    }

    final counted = s
        .replaceWords(_boxes, lunches)
        .replaceWords(_boxesAfter, lunches);
    return counted == s ? s : counted.replaceWords(_lunchAlone, (_) => '');
  }

  /// "Soppluncher" as "luncher soppa": a dish the lexicon knows, joined to the
  /// meal. The meal goes first so that it stands beside its number.
  String _parted(String s) => s.replaceWords(_joined, (m) {
    final part = m.group(2)!;
    for (final word in [
      part,
      '${part}a',
      if (part.endsWith('s')) part.substring(0, part.length - 1),
    ]) {
      if (isDishWord(word, lexicon)) {
        // "4 pasta" already counts dishes. "2 fisk" can be asked about as an
        // allergy, which "2 fiskrätter" is not.
        if (m.group(3) == 'rätter') {
          final isAllergen = lexicon
              .of(LexiconCategory.allergenNounStems)
              .containsKey(word);
          return isAllergen ? m.group(0)! : '${m.group(1)} $word';
        }
        return '${m.group(1)} ${m.group(3)} $word';
      }
    }
    return m.group(0)!;
  });
  late final _joined = RegExp(
    '$_s($n)\\s+([a-zåäö]{3,})-?(luncher|middagar|rätter)$_e',
  );

  static const _dishes =
      'mål|måltider|maträtter|rätter|recept|förslag|idéer|ideer|tips';
  static const _dinnerWords =
      'middags(?:förslag(?:en)?|idéer|ideer|tips|rätter|recept|mål|måltider)|'
      'kvälls(?:mål|mat|måltider|rätter|middagar)|'
      '(?:$_dishes)\\s+(?:till|för|på)\\s+middag(?:en|arna)?|'
      '(?:dinner|supper)\\s*(?:ideas|recipes|suggestions|meals|dishes)|suppers|dinners|'
      '(?:meals|dishes|recipes|ideas)\\s+for\\s+dinner';
  static const _lunchWords =
      'lunch(?:portioner|förslag(?:en)?|idéer|ideer|tips|rätter|recept|mål|måltider)|'
      '(?:$_dishes)\\s+(?:till|för|på)\\s+lunch(?:en|erna)?|'
      'lunch\\s*(?:ideas|recipes|suggestions|meals|dishes)|lunches|'
      '(?:meals|dishes|recipes|ideas)\\s+for\\s+lunch';
  static const _boxWords =
      'lunch-?l[åa]dor|matt?-?l[åa]dor\\s+(?:till|för|som)\\s+lunch(?:en|er|erna)?';

  /// About the letters of "middagar" and "luncher", for a slip of the keys.
  static const _mealLike = '(?:m[idt]{2,4}[a-zåäö]{2,6}|lu[nm][a-zåäö]{2,5})';

  /// A number, and the meal within a few words of it on either side.
  late final _countedBefore = RegExp(
    '$_s(?<lead>$n\\s*(?:(?:st\\.?|stycken)\\s+)?'
    '(?:(?!(?:$notDishes|(?:utan|med|till|för|som|på|i|är|vill|ha|vi|jag|with|for|of)$_e))[a-zåäö-]+\\s*,?\\s+){0,4}?)'
    '(?<said>$_dinnerWords|$_lunchWords|$_boxWords|$_mealLike)$_e',
  );
  late final _countedAfter = RegExp(
    '$_s(?<said>$_dinnerWords|$_lunchWords|$_boxWords|$_mealLike)'
    '(?=\\s*(?:[:=x×*,(–-]\\s*)?(?:$aboutWords\\s+)*$n)',
  );

  static final _isDinner = RegExp('^(?:$_dinnerWords)\$');
  static final _isLunch = RegExp('^(?:$_lunchWords)\$');
  static final _isBox = RegExp('^(?:$_boxWords)\$');
  static final _shortDinner = RegExp(r'^mid+a?g?[aeo]?r$');
  static final _shortLunch = RegExp(r'^lun[sch]{1,4}[ae]r$');

  /// What [said] is in plain words, null when it names no meal.
  static String? _plainMeal(String said) {
    if (_isBox.hasMatch(said)) return 'luncher matlådor';
    if (_isDinner.hasMatch(said)) return 'middagar';
    if (_isLunch.hasMatch(said)) return 'luncher';
    if (const {'middagar', 'luncher', 'lunchen'}.contains(said)) return null;
    if (_shortDinner.hasMatch(said) || isOneSlip(said, 'middagar')) {
      return 'middagar';
    }
    if (_shortLunch.hasMatch(said) || isOneSlip(said, 'luncher')) {
      return 'luncher';
    }
    return null;
  }

  String _mealWords(String s) => s
      .replaceWords(_countedBefore, (m) {
        final lead = m.namedGroup('lead')!;
        final plain = _plainMeal(m.namedGroup('said')!);
        if (plain == null || saysNo(lead)) return m.group(0)!;
        return englishMeals.hasMatch(m.group(0)!)
            ? _inSwedish(lead, plain)
            : '$lead$plain';
      })
      .replaceWords(_countedAfter, (m) {
        final said = m.namedGroup('said')!;
        return _plainMeal(said) ?? said;
      });

  static const _englishKinds = {
    'vegetarian': 'vegetariska',
    'veggie': 'vegetariska',
    'vegan': 'veganska', //
    'quick': 'snabba', 'fast': 'snabba', 'easy': 'enkla', 'simple': 'enkla',
    'cheap': 'billiga', 'different': 'olika', 'new': 'nya', 'good': 'goda',
  };
  static final _leadWords = RegExp(r'^(\S+)\s*(.*)$');

  /// "9 quick dinners" as "9 snabba middagar". A word that is not known stands
  /// after the meal, where it is asked about and does not part the two.
  static String _inSwedish(String lead, String meal) {
    final m = _leadWords.firstMatch(lead.trim())!;
    final words = m.group(2)!.split(RegExp(r'[\s,]+'))..remove('');
    return [
      m.group(1),
      for (final w in words) ?_englishKinds[w],
      meal,
      for (final w in words)
        if (!_englishKinds.containsKey(w)) w,
    ].join(' ');
  }

  /// "Middag i tio kvällar", "dinner for ten nights".
  late final _mealOnEvenings = RegExp(
    '$_s(?:middag(?:ar)?|mat|dinners?)\\s+(?:(?:i|för|på|till|for)\\s+)?($n)\\s+'
    '(?:kvällar|nights|evenings)$_e|'
    '$_s($n)\\s+(?:kvällar|nights|evenings)\\s+(?:med|of|med\\s+bra|att)\\s+'
    '(?:mat|middag(?:ar)?|food|dinners?|planera|fylla)$_e',
  );
  String _evenings(String s) => s.replaceWords(
    _mealOnEvenings,
    (m) => '${m.group(1) ?? m.group(2)} middagar',
  );

  late final _timesMeal = RegExp(
    '$_s(?:(\\d+(?=x)|$n)\\s*(?:x|×|\\*)\\s*)?(\\d+(?=x)|$n)\\s*(?:x|×|\\*|ggr|gånger)?\\s*(middag(?:ar)?|lunch(?:er)?)$_e',
  );

  static final _timesSign = RegExp(r'\d\s*x|×|\*|\sx\s|ggr|gånger');

  late final _mealTimes = RegExp(
    '$_s(middag(?:ar)?|lunch(?:er)?)'
    '(\\s+(?:åt|till|för)\\s+(?:oss|mig|familjen|$n(?:\\s+(?:personer|pers|vuxna|st))?))?\\s*[,:]?\\s*($n)\\s*(?:ggr|gånger|x)$_e(?!\\s+(?:i|per|om|varje|på)$_e)',
  );

  /// A count written with "x", "ggr" or "gånger". A low number after the meal
  /// may be how often a dish comes.
  String _times(String typed) {
    final s = typed.replaceWords(_mealTimes, (m) {
      if ((numbers.read(m.group(3)) ?? 0) <= DateTime.daysPerWeek) {
        return m.group(0)!;
      }
      final meal = m.group(1)!.startsWith('lunch') ? 'luncher' : 'middagar';
      return '${m.group(3)} $meal${m.group(2).orEmpty()}';
    });
    return _timesBefore(s);
  }

  String _timesBefore(String s) => s.replaceWords(_timesMeal, (m) {
    final (each, count) = (
      numbers.read(m.group(1)),
      numbers.read(m.group(2)),
    );
    final isPlain = !_timesSign.hasMatch(m.group(0)!);
    if (count == null || isPlain) return m.group(0)!;
    final meal = m.group(3)!.startsWith('lunch') ? 'luncher' : 'middagar';
    return '${(each ?? 1) * count} $meal';
  });

  /// "Både middagar och luncher, 9 av varje".
  late final _each = RegExp(
    '$_s(?:både\\s+)?middagar\\s+och\\s+luncher\\s*[,:–-]?\\s*($n)\\s+(?:st\\s+|stycken\\s+)?av\\s+(?:varje|vardera)$_e',
  );
  String _ofEach(String s) => s.replaceWords(
    _each,
    (m) => '${m.group(1)} middagar och ${m.group(1)} luncher',
  );

  late final _andCounted = RegExp(
    '(?<=$mealNoun$_e[^.;!?\\n]*)\\s+and\\s+(?=$n\\s+(?:$dishKind$dishKindJoint){0,4}$mealNoun$_e)',
  );
  String _andCounts(String s) => s.replaceWords(_andCounted, (_) => ' och ');
}
