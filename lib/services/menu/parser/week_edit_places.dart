/// Which day and meal a change to the week names. Pure: no I/O.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';

// Short day forms that are also ordinary words, as the day-pin reader.
const _notAsAbbreviation = {'man', 'son', 'tor', 'lor'};

/// Where a change lands, and the text without the words that said so.
class WeekEditPlace {
  const WeekEditPlace(
    this.day,
    this.meal,
    this.rest, {
    this.owns = false,
    this.isInside = false,
  });

  final DayOfWeek day;

  /// Null when no meal is said.
  final MealSlot? meal;
  final String rest;

  /// "Fredagens", so what follows is what the day has now.
  final bool owns;

  /// Whether [rest] stood on both sides of it.
  final bool isInside;

  MealSlot get slot => meal ?? MealSlot.middag;
}

/// The day and meal words of the shared lexicon, as patterns for the frame.
class WeekEditPlaces {
  WeekEditPlaces(Lexicon lexicon)
    : days = {
        for (final e in lexicon.of(LexiconCategory.dayNames).entries)
          if (!_notAsAbbreviation.contains(e.key) &&
              _isoDay(e.value) != null &&
              RegExp(r'^[a-zåäö]+$').hasMatch(e.key))
            e.key: _isoDay(e.value)!,
      },
      _meals = {
        for (final e in lexicon.of(LexiconCategory.mealStems).entries)
          if ((e.value == 'lunch' || e.value == 'middag') &&
              RegExp(r'^[a-zåäö]+$').hasMatch(e.key))
            e.key: e.value == 'lunch' ? MealSlot.lunch : MealSlot.middag,
      } {
    final day = _alternation(days.keys);
    final meal = _alternation(_meals.keys);
    const dayEnd = r'(ens|en|s)?';
    const mealEnd = r'(?:ens|en)?';
    final mealFirst =
        '($meal)$mealEnd\\s+(?:på|pa|i)\\s+($day)(?:ens|en|s)?$_r';
    final compound = '($day)s($meal)$mealEnd$_r';
    final dayFirst = '($day)$dayEnd(?:\\s+($meal)$mealEnd)?$_r';
    const on = r'^(?:(?:på|pa)\s+)?';
    _first = [
      for (final p in [mealFirst, compound, dayFirst]) RegExp('$on$p'),
    ];
    const within = '$_l(?:(?:på|pa|från|fran|till|i)\\s+)?';
    _anywhere = [
      for (final p in [mealFirst, compound, dayFirst]) RegExp('$within$p'),
    ];
    _dayWord = RegExp('$_l(?:$day)$dayEnd$_r');
    _mealWord = RegExp('^(?:$meal)$mealEnd$_r');
    final markers = kCorrectionMarkers.map(RegExp.escape).join('|');
    trailingCorrection = RegExp(
      '^(.*?)[\\s,–—-]*(?:$markers)[\\s,–—-]+($day)$dayEnd\$',
    );
  }

  final Map<String, DayOfWeek> days;
  final Map<String, MealSlot> _meals;

  // Meal first, day and meal in one word, day first.
  late final List<RegExp> _first;
  late final List<RegExp> _anywhere;
  late final RegExp _dayWord;
  late final RegExp _mealWord;
  late final RegExp trailingCorrection;

  static DayOfWeek? _isoDay(String value) {
    final iso = int.tryParse(value);
    if (iso == null || iso < 1 || iso > 7) return null;
    return DayOfWeek.values[iso - 1];
  }

  static String _alternation(Iterable<String> words) {
    final sorted = words.toList()..sort((a, b) => b.length.compareTo(a.length));
    return sorted.map(RegExp.escape).join('|');
  }

  bool namesADay(String text) => _dayWord.hasMatch(text);

  bool startsWithMeal(String text) =>
      _meals.isNotEmpty && _mealWord.hasMatch(text);

  /// "tisdag", "tisdagens middag", "lunch på onsdag", "lunchen på torsdag",
  /// "tisdagsmiddag" at the start of [text].
  WeekEditPlace? placeAt(String text) => _find(text.trimLeft(), _first);

  /// The same anywhere in [text]: "räkorna på fredag".
  WeekEditPlace? placeIn(String text) => _find(text, _anywhere);

  WeekEditPlace? _find(String text, List<RegExp> patterns) {
    if (days.isEmpty || _meals.isEmpty) return null;
    final [mealFirst, compound, dayFirst] = patterns;
    String without(RegExpMatch m) =>
        '${text.substring(0, m.start)} ${text.substring(m.end)}'.trim();
    bool inside(RegExpMatch m) =>
        m.start > 0 && text.substring(m.end).trim().isNotEmpty;
    if (mealFirst.firstMatch(text) case final m?) {
      return WeekEditPlace(
        days[m.group(2)]!,
        _meals[m.group(1)],
        without(m),
        isInside: inside(m),
      );
    }
    if (compound.firstMatch(text) case final m?) {
      return WeekEditPlace(
        days[m.group(1)]!,
        _meals[m.group(2)],
        without(m),
        isInside: inside(m),
      );
    }
    if (dayFirst.firstMatch(text) case final m?) {
      final meal = m.group(3);
      return WeekEditPlace(
        days[m.group(1)]!,
        meal == null ? null : _meals[meal],
        without(m),
        isInside: inside(m),
        owns: meal == null && const {'ens', 's'}.contains(m.group(2)),
      );
    }
    return null;
  }
}
