/// Reads "vi blir 8 på lördag" style phrases out of a wish: how many eat on
/// a weekday meal. Fixed rules, no AI. Runs before clause splitting so the
/// number never reads as a dish count ("8 personer" is not "8 middagar").
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/services/menu/parser/eater_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _l = wordStart;
const _r = wordEnd;
const _meal = r'(?:\s+(?:till|på|vid)\s+(lunch|middag)(?:en)?)?';
const _people = r'(?:\s+(?:personer|pers|portioner|st|stycken))?';
const _only = r'(?:(?:bara|endast|ca|cirka)\s+)?';

/// Removes every eater-count phrase from [text], adding one pin per phrase
/// to [pins] and a chip to [understood]. Counts outside
/// [kMinEaterCount]..[kMaxEaterCount] and phrases without a full day name
/// are left in the text untouched.
String extractEaterCounts(
  String text,
  Lexicon lexicon,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
) {
  final words = eaterWordsOf(lexicon);
  final (:days, :numbers, day: dayAlt, number: numAlt) = words;
  final pinsBefore = pins.length;
  final working = withDaysApart(withFamiliesSummed(text, words), words);
  const bareMeal = r'(?:\s+(?:(?:till|på|vid)\s+)?(lunch|middag)(?:en)?)?';
  const people = r'\s+(?:personer|pers|portioner)';
  final patterns = [
    // vi blir 8 (personer) (till lunch) (på) lördag(en) (till lunch)
    RegExp(
      '${_l}vi\\s+(?:blir|är)\\s+$_only($numAlt)$_people$_meal'
      '\\s+(?:på\\s+|i\\s+)?($dayAlt)(?:en)?$bareMeal$_r',
    ),
    // 8 personer (på) lördag (till lunch)
    RegExp(
      '$_l($numAlt)$people\\s+(?:(?:på|i)\\s+)?($dayAlt)(?:en)?$bareMeal$_r',
    ),
    // (på) lördag(en) (till lunch) blir vi 8 (personer)
    RegExp(
      '$_l(?:på\\s+)?($dayAlt)(?:en)?$bareMeal\\s+'
      '(?:(?:blir|är)\\s+vi|vi\\s+(?:blir|är))\\s+$_only($numAlt)$_people$_meal$_r',
    ),
    // (på) lördag(en) (lunch) 8 personer
    RegExp(
      '$_l(?:på\\s+)?($dayAlt)(?:en)?$bareMeal\\s*[:,.]?\\s+$_only($numAlt)'
      '$people$_meal$_r',
    ),
  ];

  var result = _extractMealFor(working, lexicon, words, pins, understood);
  for (var i = 0; i < patterns.length; i++) {
    for (final m in patterns[i].allMatches(result).toList().reversed) {
      final String numWord;
      final String dayWord;
      String? meal;
      if (i == 0) {
        numWord = m.group(1)!;
        meal = m.group(2) ?? m.group(4);
        dayWord = m.group(3)!;
      } else if (i == 1) {
        numWord = m.group(1)!;
        dayWord = m.group(2)!;
        meal = m.group(3);
      } else {
        dayWord = m.group(1)!;
        meal = m.group(2) ?? m.group(4);
        numWord = m.group(3)!;
      }
      // "Lunch söndag, 2 personer" says the meal ahead of the day.
      if (_lunchBefore.hasMatch(result.substring(0, m.start))) meal ??= 'lunch';
      final count = int.tryParse(numWord) ?? int.tryParse(numbers[numWord]!);
      final weekday = days[dayWord];
      if (count == null || weekday == null || !isValidEaterCount(count)) {
        continue;
      }
      pins.add(
        EaterCountPin(
          weekdayIndex: weekday,
          mealType: meal == 'lunch' ? 'lunch' : 'middag',
          count: count,
        ),
      );
      understood.add(
        TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.day),
      );
      result = result.replaceRange(m.start, m.end, ' ');
    }
  }
  return pins.length == pinsBefore ? text : result;
}

/// "middag för 10 på lördag" and "på lördag middag för 10".
String _extractMealFor(
  String working,
  Lexicon lexicon,
  EaterWords words,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
) {
  final count = '(?:för|till)\\s+$_only(${words.number})$_people';
  final day = '(?:på\\s+|i\\s+)?(${words.day})(?:en)?';
  final patterns = [
    (RegExp('$_l(lunch|middag)(?:en)?\\s+$count\\s+$day$_r'), 1, 2, 3),
    (RegExp('$_l(lunch|middag)(?:en)?\\s+$day\\s+$count$_r'), 1, 3, 2),
    (
      RegExp('$_l$day:?\\s+(?:en\\s+)?(lunch|middag)(?:en)?\\s+$count$_r'),
      2,
      3,
      1,
    ),
  ];
  var result = working;
  for (final (pattern, mealGroup, countGroup, dayGroup) in patterns) {
    for (final m in pattern.allMatches(result).toList().reversed) {
      final number = countOf(m.group(countGroup), words);
      final weekday = words.days[m.group(dayGroup)!];
      if (number == null || weekday == null || !isValidEaterCount(number)) {
        continue;
      }
      final meal = m.group(mealGroup)!;
      pins.add(
        EaterCountPin(weekdayIndex: weekday, mealType: meal, count: number),
      );
      understood.add(
        TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.day),
      );
      // The dish asked for stays when something is said of it; otherwise the
      // wish still asks for the whole week and not for that one meal.
      final before = _wordBefore.firstMatch(result.substring(0, m.start));
      final isSaid =
          (before != null && saysOfDish(before.group(1)!, lexicon)) ||
          saidWith.hasMatch(result.substring(m.end));
      result = result.replaceRange(
        m.start,
        m.end,
        isSaid ? '$meal på ${m.group(dayGroup)}' : ' ',
      );
    }
  }
  return result;
}

final _wordBefore = RegExp(r'([a-zåäö]+)\s+$');
final _lunchBefore = RegExp('${wordStart}lunch(?:en)?\\s*\$');
