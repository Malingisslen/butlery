// No food of a list that a "-fri", "-free", "allergi" or no belongs to is lost
// in silence, whatever the food, the language, the joiner and the form
// (BUT-2750). One sentence at a time let the next form through. Nor does any
// answer to the questions change how the rest of the wish is read.
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

/// Each food as typed, and the allergen that keeps it out.
const _swedish = {
  'gluten': 'gluten',
  'laktos': 'laktos',
  'mjölk': 'mjölk',
  'ägg': 'ägg',
  'fisk': 'fisk',
  'soja': 'soja',
  'sesam': 'sesam',
  'nöt': 'nötter',
  'jordnöt': 'jordnötter',
  'mandel': 'trädnötter',
  'skaldjur': 'skaldjur',
  'räkor': 'kräftdjur',
  'musslor': 'blötdjur',
  'senap': 'senap',
  'selleri': 'selleri',
  'lupin': 'lupin',
  'sulfit': 'sulfiter',
  'lax': 'fisk',
};

const _english = {
  'gluten': 'gluten',
  'wheat': 'gluten',
  'lactose': 'laktos',
  'dairy': 'mjölk',
  'milk': 'mjölk',
  'egg': 'ägg',
  'eggs': 'ägg',
  'fish': 'fisk',
  'soy': 'soja',
  'sesame': 'sesam',
  'nut': 'nötter',
  'nuts': 'nötter',
  'peanut': 'jordnötter',
  'almond': 'trädnötter',
  'shellfish': 'skaldjur',
  'shrimp': 'kräftdjur',
  'mussels': 'blötdjur',
  'mustard': 'senap',
  'celery': 'selleri',
  'lupin': 'lupin',
  'salmon': 'fisk',
};

final _read = <String, ParsedMenuRequest>{};
final _readInApp = <String, ParsedMenuRequest>{};
ParsedMenuRequest _parse(String wish) => _read[wish] ??=
    MenuConstraintParser.parse(wish, CodeLexiconProvider.lexicon);

/// As the week screen reads it: with parties, leftovers and weeks.
ParsedMenuRequest _parseInApp(String wish) =>
    _readInApp[wish] ??= MenuConstraintParser.parse(
      wish,
      CodeLexiconProvider.lexicon,
      readsLeftovers: true,
      readsParties: true,
      readsWeeks: true,
    );

Set<String> _keptOut(ParsedMenuRequest read) => {
  ...read.globalAllergenAvoid,
  for (final slot in read.slotRequests)
    for (final dish in slot.subRequests) ...dish.allergenFree,
  for (final pin in read.dayPins) ...pin.constraint.allergenFree,
};

List<String> _sorted(Iterable<String> words) => words.toList()..sort();

String _dish(RecipeConstraint c) =>
    '${c.count} ${_sorted(c.requiredTags)} ${_sorted(c.requiredCuisines)} '
    '${_sorted(c.excludedTags)} ${_sorted(c.allergenFree)} '
    '${_sorted(c.dietaryFree)} ${c.maxTimeMinutes} ${c.cheap} '
    '${c.proteinCategory} ${c.isSoft} ${c.firm == null ? '' : _dish(c.firm!)}';

String _novelty(NoveltyWish n) =>
    '${n.minFresh} ${n.maxFresh} ${n.safeOnly} ${n.safeCount} '
    '${n.preferFresh} ${n.favourites} ${n.recentCooked}';

/// Everything a wish was read as but the allergens of the whole week, the
/// words of [answered] left out of the foods to leave out.
String _rest(ParsedMenuRequest read, [Set<String> answered = const {}]) => [
  _sorted(read.globalDietaryRequire),
  _sorted(read.globalExcludedTags.difference(answered)),
  for (final slot in read.slotRequests)
    '${slot.mealType}: ${slot.subRequests.map(_dish)}',
  for (final pin in read.dayPins)
    'day ${pin.weekdayIndex} ${pin.mealType}: ${_dish(pin.constraint)}',
  for (final e in read.eaterCounts)
    (e.count, e.weekdayIndex, e.mealType, e.isParty, e.besideHousehold),
  read.dinnerDaysOff,
  '${read.lunchboxDayChange?.only} ${read.lunchboxDayChange?.days}',
  read.weekMaxTimeMinutes,
  read.fillsWeek,
  _novelty(read.novelty),
  read.cheapWeek,
  (read.leftovers.off, read.leftovers.days),
  (read.leftovers.count, read.leftovers.cookTimes),
  read.weeks,
  read.weeksAsked,
  for (final slip in read.trace.slips) '${slip.typed} as ${slip.read}',
].join('\n');

/// Every way to answer yes and no to the questions [wish] gives, one by one as
/// the week screen asks them, and what each way changes besides keeping out
/// the allergens a yes was given to.
List<String> changedByAnswers(
  String wish, {
  ParsedMenuRequest Function(String) parse = _parse,
}) {
  final first = parse(wish);
  final changed = <String>[];
  void answer(
    String text,
    Set<String> answered,
    Set<String> agreed,
    Set<String> misspelled,
    String how,
  ) {
    final read = parse(text);
    final avoid = {...first.globalAllergenAvoid, ...agreed};
    final isKept =
        read.globalAllergenAvoid.length == avoid.length &&
        read.globalAllergenAvoid.containsAll(avoid);
    if (!isKept) {
      changed.add('${read.globalAllergenAvoid} for $avoid in "$text"$how');
    }
    final before = _rest(first, misspelled);
    if (_rest(read, misspelled) != before) {
      changed.add(
        '$before\nbecame\n${_rest(read, misspelled)}\nin "$text"$how',
      );
    }
    final questions = {for (final d in read.trace.allergyDoubts) d.phrase};
    for (final d in first.trace.allergyDoubts) {
      if (!questions.contains(d.phrase) &&
          !agreed.contains(d.suggestedAllergen)) {
        changed.add('the question of ${d.phrase} is gone in "$text"$how');
      }
    }
    final open = read.trace.allergyDoubts.where(
      (d) => !answered.contains(d.phrase),
    );
    if (open.isEmpty) return;
    final doubt = open.first;
    final now = {...answered, doubt.phrase};
    answer(text, now, agreed, misspelled, '$how, no to ${doubt.phrase}');
    if (doubt.suggestedAllergen case final allergen?) {
      answer(
        rewriteWishForAllergen(text, doubt),
        now,
        {...agreed, allergen},
        {...misspelled, doubt.phrase.split(' ').last},
        '$how, yes to ${doubt.phrase}',
      );
    }
  }

  answer(wish, const {}, const {}, const {}, '');
  return changed;
}

void _expectNoneSilent(
  Map<String, String> foods,
  List<String> joiners,
  List<String> forms,
) {
  final names = foods.keys.toList();
  final silent = <String>[], changed = <String>[];
  for (final (i, a) in names.indexed) {
    // Every food stands first once and last once.
    final b = names[(i + 5) % names.length];
    for (final joiner in joiners) {
      for (final form in forms) {
        final wish = form
            .replaceFirst('A', a)
            .replaceFirst('~', joiner)
            .replaceFirst('B', b);
        final read = _parse(wish);
        final kept = _keptOut(read);
        for (final food in [a, b]) {
          final isCovered =
              kept.contains(foods[food]) ||
              read.globalExcludedTags.contains(food) ||
              read.trace.allergyDoubts.any((d) => d.phrase.contains(food));
          if (!isCovered) silent.add('$food in "$wish"');
        }
        changed.addAll(changedByAnswers(wish));
        // One joiner for each pair of foods, to keep the test short.
        if (joiner != joiners[i % joiners.length]) continue;
        final longer =
            '$wish och tacos på tisdag, vi blir 6 på lördag, max 30 min';
        changed.addAll(changedByAnswers(longer, parse: _parseInApp));
      }
    }
  }
  expect(silent, isEmpty);
  expect(changed, isEmpty);
}

void main() {
  const swedishJoiners = [
    ' och ', ' o ', ' eller ', ' samt ', ', ', ' & ', ' + ', '/', //
    '- och ', '-, ', '- eller ', ' och/eller ',
  ];
  const englishJoiners = [
    ' and ', ' or ', ', ', ' & ', ' + ', '/', '- and ', '- or ', //
    ' and/or ', ', and ',
  ];
  test('Swedish lists around a "-fri", "-fritt" or "-allergi" word', () {
    _expectNoneSilent(
      _swedish,
      swedishJoiners,
      const [
        'A~Bfri',
        'A~B-fri',
        'A~Bfritt',
        'A~B-fritt',
        'A~B fritt',
        'A~Bfritt i 2 veckor',
        '5 A~Bfria middagar',
        'A~Ballergi',
        'Bfritt~A',
      ],
    );
  });

  test('Swedish lists around a "-free" word', () {
    _expectNoneSilent(
      _swedish,
      swedishJoiners,
      const ['A~Bfree', 'A~B-free', 'B-free~A'],
    );
  });

  test('English lists around a "-free" word', () {
    _expectNoneSilent(
      _english,
      englishJoiners,
      const [
        'A~B-free',
        'A~Bfree',
        'A~B free',
        '5 A~B-free middagar',
        'A~B-free for 2 weeks',
        'B-free~A',
        'B free~A',
        'A-free~B-free',
      ],
    );
  });

  test('English lists after a no or beside an allergy', () {
    _expectNoneSilent(_english, englishJoiners, const [
      'A~B allergy',
      'allergic to A~B',
      'no A~B',
      'without A~B',
      'free from A~B',
    ]);
  });

  const own = [
    'fiskgryta på måndag, fisk och nötfritt',
    'jordnötsfritt och nöt: allergi',
    'ägg och nötfritt',
    'nöt och äggfritt',
    'räkor och glutenfritt',
    'nöttfri och mjölkfritt',
    'utan mjökl och nötfritt',
    '5 middagar, nöttfri, ägg och glutenfritt',
    'ägg och nötter är förbjudet, glutenfritt',
    'ägg, fisk, soja, sesam, senap, selleri och lupinfritt',
    '5 nötfria middagar, ägg och fisk är bannlysta',
    'pasta på fredag, ägg- och nötallergi, räkor är förbjudet',
    'nötter allergi och tacos på tisdag',
    'sesam (allergi) och tacos på tisdag',
    'bjudning på lördag för 8. soy free',
    'bjudning på lördag för 8, soy free',
    'fisk allergi, 3 vegetariska middagar och kyckling på fredag',
    'räkor o musslor o kräftor är bannlysta (allergi), rester på torsdag',
    'soy free, fyll 2 veckor, max 20 min',
    'ägg är förbjudet. bjudning på fredag för 10, lax',
    'fisk tål vi inte så bra allergi, utan svamp, billigt, säkra kort',
    'nötter allergi, snabt, ingen middag på fredag',
    '5 middagar nötter allergi. \n',
  ];
  for (final wish in own) {
    test('no answer changes the rest of "${wish.trim()}"', () {
      expect(changedByAnswers(wish), isEmpty);
      expect(_parseInApp(wish).trace.allergyDoubts, isNotEmpty);
      expect(changedByAnswers(wish, parse: _parseInApp), isEmpty);
    });
  }

  test('a yes keeps the day, the guests and what the user typed', () {
    ParsedMenuRequest yes(String wish) {
      final doubt = _parseInApp(wish).trace.allergyDoubts.single;
      final answered = rewriteWishForAllergen(wish, doubt);
      expect(answered, startsWith('$wish\n'));
      return _parseInApp(answered);
    }

    for (final (wish, food) in const [
      ('nötter allergi och tacos på tisdag', 'nötter'),
      ('sesam (allergi) och tacos på tisdag', 'sesam'),
    ]) {
      final read = yes(wish);
      expect(read.globalAllergenAvoid, {food});
      expect(read.globalExcludedTags, isEmpty);
      expect(read.dayPins.single.weekdayIndex, DateTime.tuesday);
      expect(read.dayPins.single.constraint.requiredTags, {'taco'});
      expect(read.trace.allergyDoubts, isEmpty);
    }
    final party = yes('bjudning på lördag för 8, soy free');
    expect(party.globalAllergenAvoid, {'soja'});
    expect(party.eaterCounts.single.count, 8);
    expect(party.eaterCounts.single.isParty, isTrue);
    expect(party.eaterCounts.single.weekdayIndex, DateTime.saturday);
  });

  ParsedMenuRequest answeredYes(String wish) {
    var text = wish;
    for (var i = 0; i < 5; i++) {
      final doubts = _parseInApp(text).trace.allergyDoubts;
      if (doubts.isEmpty) break;
      text = rewriteWishForAllergen(text, doubts.first);
    }
    expect(_parseInApp(text).trace.allergyDoubts, isEmpty, reason: wish);
    return _parseInApp(text);
  }

  group('a yes reads as the wish typed right', () {
    for (final MapEntry(key: wish, value: right) in const {
      '5 middagar utan vegna': '5 middagar, veganskt',
      '3 middagar och 2 luncher, inte vegna':
          '3 middagar och 2 luncher, veganskt',
      '3 middagar inte vegna, max 20 min': '3 middagar, veganskt, max 20 min',
      'pasta, inte vegetarsikt': 'pasta, vegetariskt',
      '3 middagar, gärna soppa, utan vegna':
          '3 middagar, gärna soppa, veganskt',
      '5 middagar utan mjökl': '5 middagar utan mjölk',
      '5 middagar, nöttfri, max 20 min': '5 middagar, utan nötter, max 20 min',
      'nötter allergi, tacos på tisdag': 'tacos på tisdag, utan nötter',
      'sesam (allergi) och tacos på tisdag': 'tacos på tisdag, utan sesam',
      'bjudning på lördag för 8, soy free':
          'bjudning på lördag för 8, utan soja',
      '3 vegetariska middagar, nötter allergi, vi blir 6 på lördag':
          '3 vegetariska middagar, utan nötter, vi blir 6 på lördag',
      'nöttfri, 5 middagar utan vegna': '5 middagar, veganskt, utan nötter',
    }.entries) {
      test('"$wish"', () {
        final answered = answeredYes(wish), typed = _parseInApp(right);
        expect(_rest(answered), _rest(typed));
        expect(
          answered.globalAllergenAvoid,
          unorderedEquals(typed.globalAllergenAvoid),
        );
      });
    }
  });

  test('an agreed diet is demanded of each dish and each day', () {
    final read = answeredYes('4 middagar utan vegna, tacos på tisdag');
    expect(read.globalDietaryRequire, {'vegansk'});
    expect(read.slotRequests.single.subRequests.single.count, 4);
    expect(read.slotRequests.single.subRequests.single.dietaryFree, {
      'vegansk',
    });
    expect(read.dayPins.single.weekdayIndex, DateTime.tuesday);
    expect(read.dayPins.single.constraint.dietaryFree, {'vegansk'});
    expect(read.dayPins.single.constraint.requiredTags, {'taco'});
  });
}
