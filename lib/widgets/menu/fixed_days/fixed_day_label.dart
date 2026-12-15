/// How a saved fixed day is named on screen, in the list, the table, the group
/// cell and the notice.
library;

import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

/// The label the lexicon writes for [rule]'s text, so a rule follows the
/// lexicon as it improves. The raw text shows until [lexicon] has loaded and
/// whenever the text no longer reads. A rule with `need` is a group rule: its
/// label carries "anpassad kost" and never an allergen word.
String fixedDayLabel(RecurringDayRule rule, Lexicon? lexicon) {
  if (lexicon == null) return rule.text;
  final reading = FixedDayReader.read(
    rule.text,
    rule.meal,
    lexicon,
    need: rule.need.toSet(),
  );
  if (!reading.isOk) return rule.text;
  final label = rule.need.isEmpty
      ? FixedDayReader.label(reading, lexicon)
      : FixedDayReader.groupLabel(reading, lexicon);
  return label.isEmpty ? rule.text : label;
}
