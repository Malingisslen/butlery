/// Whether a wish counts more middagar or luncher than one week holds ("10
/// middagar", "5 vegetariska middagar och 5 med fisk"), and so fills two weeks
/// though it names none (BUT-2548). Pure: no I/O.
library;

import 'dart:math' as math;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/dish_words.dart';
import 'package:butlery/services/menu/parser/week_mention_judge.dart';

const _s = wordStart;
const _e = wordEnd;

/// [wish], read from [prompt], with two weeks to fill when its middagar or its
/// luncher are more than one week has. Its counts are then for both weeks
/// together. Only for a wish that does not say itself how many weeks it means.
ParsedMenuRequest withCountedWeeks(
  ParsedMenuRequest wish,
  String prompt,
  Lexicon lexicon,
) {
  final text = prompt.toLowerCase();
  if (_namesOneWeek.hasMatch(text)) return wish;
  final counts = _CountReader(text, wish, lexicon).read();
  var dishes = 0;
  var slots = wish.slotRequests;
  for (final meal in const ['middag', 'lunch']) {
    var read = wish.countOf(meal);
    final said = counts.said(meal);
    if (said > DateTime.daysPerWeek && said > read) {
      slots = _withCount(
        wish,
        slots,
        meal,
        said,
        isAll: !_ofSome.hasMatch(text),
      );
      read = said;
    }
    // What the parser read and what the text says can each be too high: a
    // number of something else, or the other end of a range.
    final (:low, :high) = counts.of(meal);
    if (math.min(read, low) <= DateTime.daysPerWeek) continue;
    dishes = math.max(dishes, math.min(read, high));
  }
  if (dishes == 0) return wish;
  final weeks = (dishes / DateTime.daysPerWeek).ceil();
  return wish.copyWith(
    slotRequests: slots,
    fillsWeek: identical(slots, wish.slotRequests) ? null : false,
    weeks: 2,
    weeksAsked: weeks > 2 ? weeks : null,
    countsAreTotals: true,
  );
}

final _ofSome = RegExp('$_s(?:varav|där|dar|vilka|minst|gärna|helst)$_e');

/// [slots] with [count] dishes at [meal], where the parser read fewer. A dish
/// it did not read must meet every allergy demand the others do, since the wish
/// may have meant it too, and what is said of the week. What is said of a single dish is said of them all
/// when [isAll], so "vegetariska" is not lost on the rest.
List<SlotRequest> _withCount(
  ParsedMenuRequest wish,
  List<SlotRequest> slots,
  String meal,
  int count, {
  required bool isAll,
}) {
  final read = [
    for (final s in slots)
      if (s.mealType == meal) ...s.subRequests,
  ];
  final missing = count - read.fold<int>(0, (a, r) => a + r.count);
  return [
    for (final s in slots)
      if (s.mealType != meal) s,
    SlotRequest(
      mealType: meal,
      subRequests: read.length == 1 && isAll
          ? [read.single.withCount(count)]
          : [
              ...read,
              RecipeConstraint(
                count: missing,
                allergenFree: {for (final r in read) ...r.allergenFree},
              ).withWeek(wish.globalDietaryRequire, wish.weekMaxTimeMinutes),
            ],
    ),
  ];
}

/// [text] with "5 middagar + 5 luncher" as "5 middagar och 5 luncher", which
/// the parser splits. Left alone where a no stands before the plus, since the
/// "och" could carry it over.
String withPlusAsAnd(String text, Lexicon lexicon) {
  if (!text.contains('+')) return text;
  final isNo = refusalWordsOf(lexicon);
  return text.replaceWords(
    RegExp(
      '(?:^|[,;.!?\\n])[^,;.!?\\n+]*(?:middagar|luncher)[^,;.!?\\n+]*(?:\\+[^,;.!?\\n]*)+',
      caseSensitive: false,
    ),
    (m) {
      final part = m.group(0)!;
      final hasNo = _words
          .allMatches(part.toLowerCase())
          .any((w) => isNo(w.group(0)!) || w.group(0)!.startsWith('allerg'));
      return hasNo ? part : part.replaceWords(_plusBeforeCount, (_) => ' och ');
    },
  );
}

final _words = RegExp('[a-zåäö]+');
final _plusBeforeCount = RegExp(r'\s*\+\s*(?=\d)');

/// Words that say which week the wish is about.
final _namesOneWeek = RegExp(
  '(?<!$_s(?:i|per|varje|om|förra|senaste|gångna|föregående|varannan|hela\\s+förra)\\s)'
  '$_s(?:(?:nästa|den\\s+här|denna|innevarande|hel|en\\s+enda)\\s+veckan?|[a-zåäö]*veckans?|'
  'vecka\\s+(?:ett|en|\\d+)|v\\.?\\s?\\d+|(?:this|next|one|a|1|the|coming)\\s+week)$_e|'
  '$_s(?:på|i|under|för)\\s+(?:[1-7]|en|ett|två|tre|fyra|fem|sex|sju)\\s+(?:dag|dagar|dar)$_e',
);

typedef _Count = ({int low, int high});

enum _What { dinners, lunches, dishes }

class _CountReader {
  _CountReader(this._text, this._wish, this._lexicon)
    : _numbers = WishNumbers.of(_lexicon);

  final String _text;
  final ParsedMenuRequest _wish;
  final Lexicon _lexicon;
  final WishNumbers _numbers;

  /// "Olika", "nya": says nothing of which dishes, so "5 olika middagar, 3
  /// vegetariska" is five.
  static const _plain = '(?:st\\.?|stycken|olika|nya|goda|fina|bra|hela|enkla)';
  static const _partEnds = '(?:\$|[,.;!?\\n+]|(?:och|samt|plus)$_e)';
  static const _ideas =
      '(?:(?:förslag|idéer|tips|recept)\\s+(?:på|till|för)\\s+)?';
  static const _dinner =
      '(?:$_ideas[a-zåäö]*middagar|middags(?:rätter|mål|recept|tips)|kvällar|dinners|'
      'middag(?=\\s*$_partEnds))$_e';
  static const _lunch =
      '(?:$_ideas[a-zåäö]*lunch(?:er|ar)|lunch(?:rätter|recept|es|tips)|'
      'lunch(?=\\s*$_partEnds))$_e';
  static const _dish = '(?:(?!för|efter|små)[a-zåäö]*rätter|recept)$_e';
  static final _plainDish = RegExp(
    '^(?:(?:mat|huvud|varm|vardags)?rätter|recept)\$',
  );

  /// Not a week's number, the end of a range or a part of another number.
  static const _before =
      '(?<!$_s(?:vecka|veckorna|v)\\.?\\s*)(?<!\\d\\s*[-–/]\\s*)(?<!\\d[,.:])'
      '(?<!$_s(?:kl\\.?|klockan)\\s*)$_s';

  late final _counted = RegExp(
    '$_before(?:(?<low>${_numbers.pattern})\\s*(?:-|–|till|eller)\\s*)?'
    '(?<n>${_numbers.pattern})\\s*'
    '(?<kinds>(?:(?:$_plain|$dishKind)$dishKindJoint){0,4})'
    '(?:(?<dinner>$_dinner)|(?<lunch>$_lunch)|(?<dish>$_dish))',
  );

  /// "5 med fisk", "2 vegetariska", "4 kyckling": dishes counted without a word
  /// for a meal.
  late final _short = RegExp(
    '(?<!$_s(?:för|åt|är|blir|kl|max|under|från|över|till|typ\\s+för)\\.?\\s)'
    '$_before(?<n>${_numbers.pattern})\\s+(?:(?:st|stycken)\\s+)?'
    '(?<word>[a-zåäö]+)',
  );

  static final _shortWord = RegExp('^(?:med|utan|som|till)\$');
  static final _shortNot = RegExp(
    '^\\s*(?:barn|vux|pers|portion|gäst|år|min|tim|kr|veck|dag|dygn|helg|gång|kalori|[a-zåäö]*lådor)',
  );

  /// "3 av dem", "varav 4", "minst 2": some of the dishes already counted.
  static final _someOf = RegExp(
    '$_s(?:varav|där|minst|åtminstone|gärna|helst|högst|max|plus\\s+att)'
    '(?:\\s+[a-zåäö]+){0,2}\\s*\$',
  );
  static final _adds = RegExp('(?:$_s(?:och|o|samt|plus)|[+&])\\s*\$');
  static final _listMark = RegExp('[,;:(]');
  static final _thenAlso = RegExp('^\\s*(?:med|utan|som)$_e');

  /// "14 middagar och luncher": one number for two meals, which one week has
  /// room for up to fourteen of.
  static final _sharedWithNext = RegExp(
    '^\\s*(?:och|eller|/|&|\\+|,)\\s*(?:$_dinner|$_lunch|frukostar$_e)',
  );

  ({int low, int high}) of(String meal) => meal == 'lunch'
      ? _sum(const [_What.lunches, _What.dishes])
      : _sum(const [_What.dinners, _What.dishes]);

  /// The dishes counted for [meal] by name, 0 where a range leaves it open.
  int said(String meal) => _said[meal] ?? 0;
  final _said = <String, int>{};

  final _found = <(_What, _Count)>[];

  _Count _sum(List<_What> kinds) => (
    low: _found.fold(0, (a, c) => kinds.contains(c.$1) ? a + c.$2.low : a),
    high: _found.fold(0, (a, c) => kinds.contains(c.$1) ? a + c.$2.high : a),
  );

  _CountReader read() {
    final items = <(RegExpMatch, _What, _Count, bool)>[];
    for (final m in _counted.allMatches(_text)) {
      final n = _numbers.read(m.namedGroup('n'));
      if (n == null) continue;
      final what = m.namedGroup('dinner') != null
          ? _What.dinners
          : m.namedGroup('lunch') != null
          ? _What.lunches
          : _What.dishes;
      final after = _text.substring(m.end);
      final dish = m.namedGroup('dish');
      final says = m
          .namedGroup('kinds')!
          .replaceAll(RegExp('$_s$_plain$_e|[\\s,]'), '');
      items.add((
        m,
        what,
        (low: _numbers.read(m.namedGroup('low')) ?? n, high: n),
        says.isNotEmpty ||
            _thenAlso.hasMatch(after) ||
            dish != null && !_plainDish.hasMatch(dish),
      ));
    }
    for (final m in _short.allMatches(_text)) {
      final n = _numbers.read(m.namedGroup('n'));
      if (n == null || items.any((i) => _overlaps(i.$1, m))) continue;
      final word = m.namedGroup('word')!;
      final counts =
          _shortWord.hasMatch(word) ||
          !_shortNot.hasMatch(word) &&
              !_shortNot.hasMatch(_text.substring(m.end)) &&
              isDishWord(word, _lexicon);
      if (counts) items.add((m, _What.dishes, (low: n, high: n), true));
    }
    items.sort((a, b) => a.$1.start.compareTo(b.$1.start));

    // The latest count that names no kind of dish: a smaller one after it may
    // be some of the same ("5 middagar, 3 vegetariska").
    int? whole;
    var wholeEnds = 0;
    final isForGuests =
        _wish.eaterCounts.any((e) => e.isParty) || _event.hasMatch(_text);
    for (final (m, what, count, isKind) in items) {
      final before = _text.substring(0, m.start);
      final isPart =
          _someOf.hasMatch(before) && _found.isNotEmpty ||
          what == _What.dishes &&
              whole != null &&
              count.high <= whole &&
              !(_adds.hasMatch(before) &&
                  !_listMark.hasMatch(before.substring(wholeEnds)));
      if (isPart || what == _What.dishes && isForGuests) continue;
      if (_sharedWithNext.hasMatch(_text.substring(m.end)) &&
          count.high <= 2 * DateTime.daysPerWeek) {
        continue;
      }
      if (!_isToPlan(m)) continue;
      _found.add((what, count));
      final meal = switch (m.group(0)!) {
        final s when s.endsWith('middagar') => 'middag',
        final s when s.endsWith('luncher') => 'lunch',
        _ => null,
      };
      if (meal != null && count.low == count.high) {
        _said[meal] = said(meal) + count.high;
      }
      if (!isKind) {
        whole = count.high;
        wholeEnds = m.end;
      }
    }
    return this;
  }

  static bool _overlaps(RegExpMatch a, RegExpMatch b) =>
      a.start < b.end && b.start < a.end;

  /// Dishes for a party are all eaten at once.
  static final _event = RegExp(
    '$_s(?:[a-zåäö]*(?:buffé|buffe|buffén|bord|bordet|fest|festen|kalas|kalaset|'
    'bjudning|bjudningen|tapas|mingel|nyår|nyårsafton|julafton|midsommar|påsk|bröllop|brunch|brunchen|studenten|gäster|gästerna))$_e',
  );

  // --- Dishes that are not to be planned ---

  /// What follows is the time the dishes are for, and it is no longer than a
  /// week: "i veckan", "per månad", "till helgen", "på lördag".
  static final _shortTime = RegExp(
    '^\\s*(?:nu\\s+)?(?:/|(?:per|i|varje|om|på|under|(?:fram\\s+)?till|för|innan|före|inför|mellan)$_e)\\s*'
    '(?:(?:en|1|samma|hela?|den|denna|nu|a)\\s+)*'
    '(?:vecka|veckan|månad|månaden|år|året|dag|dagen|helg|helgen|gång|långhelgen|'
    '[a-zåäö]+dag|week|month|day)$_e|'
    '^\\s*(?:idag|i\\s+dag|ikväll|i\\s+kväll|imorgon|i\\s+morgon)$_e',
  );
  static final _perTime = RegExp(
    '(?<!$_s(?:gång|gånger|ggr|dag|dagar)\\s+)$_s(?:per\\s+(?:vecka|månad)|i\\s+(?:veckan|månaden))$_e',
  );

  /// "Som vi gillar", "vi inte har ätit förut" tell which dishes.
  static final _whichDishes = RegExp(
    '$_s(?:som$_e|(?:vi|jag|barnen)\\s+(?:inte|aldrig|sällan)$_e)',
  );
  static final _toPlan = RegExp(
    '^[^.,;!?\\n]*${_s}att\\s+(?:planera|fylla|laga|fixa|lösa|bestämma)$_e|'
    // What is cooked for the freezer is still to be cooked.
    '^\\s*(?:matlådor\\s+)?(?:till\\s+frys[a-zåäö]*\\s+)?att\\s+(?:kunna\\s+)?(?:frysa|lägga|ställa|stoppa|ha)$_e|'
    '^\\s*och\\s+frys(?:a|er)?\\s+(?:in|ner|ned|dem|dom)$_e',
  );

  /// "Var" as in "var tredje dag" is how often, not what has been.
  static const _was =
      'var(?!\\s+(?:sin|sitt|för\\s+sig|och\\s+en|annan|fjärde|femte|sjätte|tredje|dag|vecka))';

  /// Dinners already there, for the freezer, to choose among, or from the past
  /// ("14 middagar förra månaden var pasta"). The bar stands where they do.
  static final _notToPlan = RegExp(
    '\\|\\s*(?:borta|bortresta?|iväg|lediga?|utomlands|jobbar)$_e|'
    '$_s(?:jobbar|lediga?)\\s*\\||$_s(?:frys(?:en|a|er|as|in|boxen)?)$_e|'
    '$_s(?:har|hade|finns|fått|sparat|bland|av|had|have)\\s+(?:redan\\s+)?\\||'
    '$_s(?:att\\s+välja|välja\\s+(?:på|mellan|bland)|kvar|redan|planerade)$_e|'
    '$_s(?:förra|gångna|föregående|igår|i\\s+går|i\\s+fjol|sedan|last|ago)$_e|'
    '$_s(?:$_was|were|was|cooked|ate|blev|åts|lagades|gjordes|serverades|kostade|innehöll|'
    'gjorde|lagade|räckte|gick\\s+åt|åt\\s+(?:vi|jag|han|hon|de|dom|man|barnen)|'
    '(?:har|hade)\\s+(?:vi|jag|han|hon|de|dom|man|barnen|varit|ätit|lagat|gjort|blivit))$_e|'
    '(?<!$_s(?:inte|aldrig|ej)\\s(?:[a-zåäö]+\\s){0,3})$_s(?:tidigare|förut|hittills|senaste)$_e',
  );

  /// What stands before is why, and not about the dishes: "jag har varit sjuk
  /// och behöver 10 middagar".
  static final _asks = RegExp(
    '$_s(?:behöver|behövs|önskar|räcker\\s+(?:det\\s+)?med|fixa|ordna|planera|att\\s+laga|vill\\s+(?:jag\\s+|vi\\s+)?ha|ge\\s+(?:mig|oss)|need|want)$_e',
  );
  static final _habit = RegExp('${_s}brukar$_e');
  static final _question = RegExp('$_s(?:hur|när|vilka|vad|varför)$_e');
  static final _because = RegExp(
    '$_s(?:eftersom|därför|because|since|då|för(?=\\s+(?:jag|vi|att|han|hon|de|min|mina|vår|våra|det)$_e))$_e',
  );

  bool _isToPlan(RegExpMatch m) {
    final mention = WeekMention(m, 2, isDinners: true);
    judgeWeekMention(_text, mention);
    final around = clauseAround(_text, mention);
    if (_habit.hasMatch(around.left)) return false;
    if (mention.kind == WeekMentionKind.elsewhere) {
      final isAsked =
          _asks.hasMatch(around.left) && !_question.hasMatch(around.left);
      if (mention.isRefused || !isAsked) return false;
    }
    final (left, right) = (
      around.left.split(_asks).last,
      around.right.split(_because).first,
    );
    if (_shortTime.hasMatch(right) || _perTime.hasMatch(right)) return false;
    final which = _whichDishes.firstMatch(right);
    final beside = which == null ? right : right.substring(0, which.start);
    final judged = _toPlan.hasMatch(right)
        ? left
        : '$left | ${_endsInPast.hasMatch(right) ? right : beside}';
    return !_notToPlan.hasMatch(judged);
  }

  /// "10 middagar som vi åt var goda" tells of them all the same.
  static final _endsInPast = RegExp(
    '(?<!${_s}som\\s+)$_s(?:$_was|blev|kostade|räckte)$_e',
  );
}
