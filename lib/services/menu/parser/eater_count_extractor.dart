/// Reads "vi blir 8 på lördag" style phrases out of a wish: how many eat on
/// a weekday meal. Fixed rules, no AI. Runs before clause splitting so the
/// number never reads as a dish count ("8 personer" is not "8 middagar").
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';
const _meal = r'(?:\s+(?:till|på|vid)\s+(lunch|middag)(?:en)?)?';
const _people = r'(?:\s+(?:personer|pers|st|stycken))?';
const _only = r'(?:(?:bara|endast|ca|cirka)\s+)?';

/// Removes every eater-count phrase from [working], adding one pin per phrase
/// to [pins] and a chip to [understood]. Counts outside
/// [kMinEaterCount]..[kMaxEaterCount] and phrases without a full day name
/// are left in the text untouched.
String extractEaterCounts(
  String working,
  Lexicon lexicon,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
) {
  // Full names only: the short forms ("man", "tor") are ordinary words.
  final days = {
    for (final e in lexicon.of(LexiconCategory.dayNames).entries)
      if (e.key.endsWith('dag')) e.key: int.tryParse(e.value),
  };
  final numbers = lexicon.of(LexiconCategory.numbers);
  final dayAlt = days.keys.map(RegExp.escape).join('|');
  final numAlt = [
    r'\d{1,2}',
    ...numbers.keys
        .where((k) => int.tryParse(numbers[k]!) != null)
        .map(RegExp.escape),
  ].join('|');
  final patterns = [
    // vi blir 8 (personer) (till lunch) (på) lördag(en) (till lunch)
    RegExp(
      '${_l}vi\\s+(?:blir|är)\\s+$_only($numAlt)$_people$_meal'
      '\\s+(?:på\\s+|i\\s+)?($dayAlt)(?:en)?$_meal$_r',
    ),
    // 8 personer på lördag (till lunch)
    RegExp(
      '$_l($numAlt)\\s+(?:personer|pers)\\s+(?:på|i)\\s+($dayAlt)(?:en)?'
      '$_meal$_r',
    ),
    // (på) lördag(en) (till lunch) blir vi 8 (personer)
    RegExp(
      '$_l(?:på\\s+)?($dayAlt)(?:en)?$_meal\\s+(?:blir|är)\\s+vi\\s+'
      '$_only($numAlt)$_people$_r',
    ),
  ];

  var result = working;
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
        meal = m.group(2);
        numWord = m.group(3)!;
      }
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
  return result;
}
