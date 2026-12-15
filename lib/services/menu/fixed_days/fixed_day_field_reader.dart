/// Splits the free text of the fixed-days field into days, meal and a text per
/// cell. The text of a cell is read afterwards by `FixedDayReader`. Pure.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_text.dart';

class FixedDayFieldResult {
  const FixedDayFieldResult({required this.cells, required this.noDay});

  /// Cell id (`<isoWeekday>-<meal>`) to the text for that cell.
  final Map<String, String> cells;

  /// Sentences that named no day and had no later sentence with a day to join.
  final List<String> noDay;
}

abstract final class FixedDayFieldReader {
  // The seven day names and their short forms; plural, definite and
  // genitive endings are cut before the lookup.
  static const Map<String, int> _days = {
    'måndag': 1,
    'mandag': 1,
    'mån': 1,
    'tisdag': 2,
    'tis': 2,
    'onsdag': 3,
    'ons': 3,
    'torsdag': 4,
    'tors': 4,
    'fredag': 5,
    'fre': 5,
    'lördag': 6,
    'lordag': 6,
    'lör': 6,
    'söndag': 7,
    'sondag': 7,
    'sön': 7,
  };

  static const Map<String, List<int>> _groups = {
    'vardag': [1, 2, 3, 4, 5],
    'helg': [6, 7],
    'helgdag': [6, 7],
  };

  static const Map<String, MealSlot> _slotWords = {
    'lunch': MealSlot.lunch,
    'luncher': MealSlot.lunch,
    'lunchen': MealSlot.lunch,
    'middag': MealSlot.middag,
    'middagar': MealSlot.middag,
    'middagen': MealSlot.middag,
    'övrigt': MealSlot.ovrigt,
    'ovrigt': MealSlot.ovrigt,
  };

  // These stay in the text: the reader turns them into the pin's meal key.
  static const Set<String> _otherMealWords = {
    'frukost',
    'mellanmål',
    'fika',
    'efterrätt',
    'dessert',
  };

  static const Set<String> _dayGlue = {'på', 'till', 'i', 'varje', 'alla'};

  static const Set<String> _glue = {'på', 'till', 'i', 'varje', 'alla', 'och'};

  static final RegExp _sentenceSplit = RegExp(r'\s*[,;\n]\s*');
  static final RegExp _words = RegExp(r'\S+');
  static final RegExp _ending = RegExp(r'(arna|ar|en|er|s)$');

  static FixedDayFieldResult read(String input) {
    final cells = <String, String>{};
    final noDay = <String>[];
    var carried = '';
    for (final sentence in _sentences(FixedDayText.normalize(input))) {
      final parsed = _sentence(sentence);
      if (parsed.days.isEmpty) {
        carried = '$carried ${parsed.text}'.trim();
        continue;
      }
      final text = '$carried ${parsed.text}'.trim();
      carried = '';
      for (final day in parsed.days) {
        cells['$day-${parsed.meal.name}'] = text;
      }
    }
    if (carried.isNotEmpty) noDay.add(carried);
    cells.removeWhere((_, t) => t.isEmpty);
    return FixedDayFieldResult(cells: cells, noDay: noDay);
  }

  /// Splits on commas, and on "och" only where the part before ends on a day
  /// and the part after starts with something other than a day.
  static List<String> _sentences(String text) {
    final out = <String>[];
    for (final chunk in text.split(_sentenceSplit)) {
      if (chunk.trim().isEmpty) continue;
      final words = _words.allMatches(chunk).map((m) => m.group(0)!).toList();
      var start = 0;
      for (var i = 1; i < words.length - 1; i++) {
        if (words[i].toLowerCase() == 'och' &&
            _dayOf(words[i - 1]) != null &&
            _dayOf(words[i + 1]) == null &&
            !_glue.contains(words[i + 1].toLowerCase())) {
          out.add(words.sublist(start, i).join(' '));
          start = i + 1;
        }
      }
      out.add(words.sublist(start).join(' '));
    }
    return out;
  }

  static ({List<int> days, MealSlot meal, String text}) _sentence(String s) {
    final days = <int>{};
    var meal = MealSlot.middag;
    final kept = <String>[];
    for (final raw in _words.allMatches(s).map((m) => m.group(0)!)) {
      final w = raw.toLowerCase();
      final day = _dayOf(w);
      if (day != null) {
        days.addAll(day);
        if (kept.isNotEmpty && _dayGlue.contains(kept.last)) kept.removeLast();
      } else if (_slotWords.containsKey(w)) {
        meal = _slotWords[w]!;
      } else {
        if (_otherMealWords.contains(w)) meal = MealSlot.ovrigt;
        kept.add(w);
      }
    }
    while (kept.isNotEmpty && _glue.contains(kept.first)) {
      kept.removeAt(0);
    }
    while (kept.isNotEmpty && _glue.contains(kept.last)) {
      kept.removeLast();
    }
    // A day sentence with no days gives the meal nothing to attach to.
    return (days: days.toList()..sort(), meal: meal, text: kept.join(' '));
  }

  static List<int>? _dayOf(String word) {
    final w = word.toLowerCase();
    final direct = _days[w];
    if (direct != null) return [direct];
    final stem = w.replaceFirst(_ending, '');
    final group = _groups[stem];
    if (group != null) return group;
    final day = _days[stem];
    return day == null ? null : [day];
  }
}
