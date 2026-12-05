/// The parts of a wish's clause that are about every dish of the week.
/// Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

final _timeRe = RegExp(
  r'(?:max|under|tar|på)?\s*(\d+)\s*(?:minuter|minut|min)(?![a-zåäö])',
);
final _tokenSplitRe = RegExp(r'[\s\-_]+');

/// What clauses with neither a count nor a meal say about the whole week:
/// in "5 middagar, nötfritt, max 20 min" the last two parts are about every
/// dish, not a sixth one.
class WeekWide {
  final Set<String> allergenAvoid = {};
  int? maxTimeMinutes;
}

/// [fragment] without its week-wide parts, which go to [weekWide]: a time
/// limit ("max 20 min") and allergy-free words ("nötfritt").
String takeWeekWide(
  String fragment,
  Lexicon lexicon,
  WeekWide weekWide,
  List<TraceEntry> understood,
) {
  var rest = fragment;
  final timeMatch = _timeRe.firstMatch(rest);
  final minutes = timeMatch == null ? null : int.tryParse(timeMatch.group(1)!);
  if (minutes != null) {
    final current = weekWide.maxTimeMinutes;
    weekWide.maxTimeMinutes = current == null || minutes < current
        ? minutes
        : current;
    understood.add(
      TraceEntry(label: 'max $minutes min', category: TraceCategory.time),
    );
    rest = rest.replaceFirst(timeMatch!.group(0)!, ' ');
  }
  final kept = <String>[];
  for (final tok in rest.split(_tokenSplitRe).where((t) => t.isNotEmpty)) {
    final allergen = allergenFreeKey(tok, lexicon);
    if (allergen == null) {
      kept.add(tok);
      continue;
    }
    weekWide.allergenAvoid.add(allergen);
    understood.add(TraceEntry(label: tok, category: TraceCategory.allergen));
  }
  return kept.join(' ').trim();
}
