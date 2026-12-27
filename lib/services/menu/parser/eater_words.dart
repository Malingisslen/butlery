/// The words that say how many eat and on which day, for the readers of a
/// wish. Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/sentence_ends.dart';

typedef EaterWords = ({
  Map<String, int?> days,
  Map<String, String> numbers,
  String day,
  String number,
});

EaterWords eaterWordsOf(Lexicon lexicon) {
  // Of the short forms, "man" and "tor" are ordinary words and left out.
  const short = {'mån', 'tis', 'ons', 'fre', 'lör', 'sön'};
  final days = {
    for (final e in lexicon.of(LexiconCategory.dayNames).entries)
      if (e.key.endsWith('dag') || short.contains(e.key))
        e.key: int.tryParse(e.value),
    'tors': DateTime.thursday,
  };
  final numbers = lexicon.of(LexiconCategory.numbers);
  final dayAlt = days.keys.map(RegExp.escape).join('|');
  final numAlt = [
    // Not half of a decimal: "3.5", "3,5".
    '(?<!\\d[$decimalPoint,])\\d{1,2}(?![$decimalPoint,]\\d)',
    ...numbers.keys
        .where((k) => int.tryParse(numbers[k]!) != null)
        .map(RegExp.escape),
  ].join('|');
  return (days: days, numbers: numbers, day: dayAlt, number: numAlt);
}

int? countOf(String? word, EaterWords words) => word == null
    ? null
    : int.tryParse(word) ?? int.tryParse(words.numbers[word].orEmpty());

/// "söndagslunchen" and "söndagens lunch" as "lunch söndag".
String withDaysApart(String text, EaterWords words) => text.replaceAllMapped(
  RegExp(
    '$wordStart(${words.day})(?:s|ens\\s+)(middag|lunch|bjudning|fest|kalas)(?:en|et)?$wordEnd',
  ),
  (m) => '${m.group(2)} ${m.group(1)}',
);

/// "3 vuxna och 2 barn" as "5 personer".
String withFamiliesSummed(
  String text,
  EaterWords words,
) => text.replaceAllMapped(
  RegExp(
    '$wordStart(${words.number})\\s+vuxna?\\s+(?:och|\\+)\\s+(${words.number})\\s+barn$wordEnd',
  ),
  (m) {
    final adults = countOf(m.group(1), words);
    final children = countOf(m.group(2), words);
    return adults == null || children == null
        ? m.group(0)!
        : '${adults + children} personer';
  },
);

/// Whether [word] says what a dish is ("vegetarisk", "italiensk", "snabb").
bool saysOfDish(String word, Lexicon lexicon) => _dishWords.any(
  (category) => lexicon.of(category).keys.any(word.startsWith),
);

const _dishWords = [
  LexiconCategory.dietaryStems,
  LexiconCategory.allergenFreeStems,
  LexiconCategory.cuisineStems,
  LexiconCategory.formatStems,
  LexiconCategory.themeStems,
  LexiconCategory.timeKeywords,
];

/// What a dish is said to be with: "med fisk", not "med vänner" or "med 8".
final saidWith = RegExp(
  r'^\s*med\s+(?!\d|vänner|kompis|släkt|familj|gran|jobb|svär|mormor|farmor|barn|hela|alla)[a-zåäö]',
);
