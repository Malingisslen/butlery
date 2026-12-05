/// Reads how one week's wish changes the usual week (meny-inkop 3d): "ingen
/// middag på fredag", "matlåda bara måndag", "ingen matlåda på torsdag".
/// Fixed rules, no AI. Runs before clause splitting and before the allergen
/// negations, so "utan middag" is never read as something to avoid and the
/// phrase never becomes a dish of its own.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const _l = r'(?<![a-zåäö0-9])';
const _r = r'(?![a-zåäö0-9])';
const _no = r'(?:ingen|inga|inte|utan)';
const _box = r'(?:matl[åa]d(?:a|or|an)|lunchl[åa]d(?:a|or|an))';
const _toLunch = r'(?:\s+till\s+lunch(?:en)?)?';
const _on = r'(?:\s+(?:på|pa|i))?';
const _sep = r'(?:\s*,\s*|\s+och\s+|\s+eller\s+|\s+)';

const _weekdays = {1, 2, 3, 4, 5};
const _weekend = {6, 7};

/// Removes every usual-week phrase from [working]. Middag days the wish
/// names off are added to [dinnerDaysOff]; the last lunchbox phrase decides
/// the returned change. A lunchbox word with neither a day nor a negation
/// ("varav två matlådor") is left in the text, where it is the meal-prep tag
/// it always was.
({String text, LunchboxDayChange? lunchbox}) extractUsualWeek(
  String working,
  Lexicon lexicon,
  Set<int> dinnerDaysOff,
  List<TraceEntry> understood,
) {
  // Full names only: the short forms ("man", "tor") are ordinary words.
  final days = <String, int>{
    for (final e in lexicon.of(LexiconCategory.dayNames).entries)
      if (e.key.endsWith('dag') && int.tryParse(e.value) != null)
        e.key: int.parse(e.value),
  };
  if (days.isEmpty) return (text: working, lunchbox: null);
  final dayAlt = [
    r'vardag(?:ar|arna)?',
    r'helg(?:en|er|erna)?',
    for (final d in days.keys) '${RegExp.escape(d)}(?:en|ar|arna)?',
  ].join('|');
  // A list of up to seven days; bounded so no input can make it backtrack.
  final dayList = '((?:$dayAlt)(?:$_sep(?:$dayAlt)){0,6})';

  Set<int> daysIn(String list) {
    final out = <int>{};
    for (final m in RegExp('$_l($dayAlt)$_r').allMatches(list)) {
      final w = m.group(1)!;
      if (w.startsWith('vardag')) {
        out.addAll(_weekdays);
      } else if (w.startsWith('helg')) {
        out.addAll(_weekend);
      } else {
        for (final e in days.entries) {
          if (w.startsWith(e.key)) out.add(e.value);
        }
      }
    }
    return out;
  }

  var text = working;
  LunchboxDayChange? lunchbox;

  final dinnerOff = RegExp(
    '$_l$_no\\s+middag(?:ar)?$_on\\s+$dayList$_r',
  );
  for (final m in dinnerOff.allMatches(text).toList().reversed) {
    final named = daysIn(m.group(1)!);
    if (named.isEmpty) continue;
    dinnerDaysOff.addAll(named);
    understood.add(
      TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.day),
    );
    text = text.replaceRange(m.start, m.end, ' ');
  }

  // "vi äter ute på fredag", "vi är borta på lördag": no dinner at home.
  final awayOff = RegExp(
    '$_l(?:vi|jag)\\s+(?:äter\\s+(?:ute|borta)|är\\s+(?:borta|bortbjudna|ute))'
    '$_on\\s+$dayList$_r',
  );
  for (final m in awayOff.allMatches(text).toList().reversed) {
    final named = daysIn(m.group(1)!);
    if (named.isEmpty) continue;
    dinnerDaysOff.addAll(named);
    understood.add(
      TraceEntry(label: m.group(0)!.trim(), category: TraceCategory.day),
    );
    text = text.replaceRange(m.start, m.end, ' ');
  }

  // The negation first: its day list is optional, the positive form's not.
  final boxOff = RegExp('$_l$_no\\s+$_box$_toLunch(?:$_on\\s+$dayList)?$_r');
  final boxOnly = RegExp(
    '$_l$_box$_toLunch(?:\\s+(?:bara|endast|enbart))?$_on\\s+$dayList$_r',
  );
  final found = <(int, int, LunchboxDayChange, String)>[];
  for (final m in boxOff.allMatches(text)) {
    final list = m.group(1);
    found.add((
      m.start,
      m.end,
      LunchboxDayChange.remove(list == null ? const {} : daysIn(list)),
      m.group(0)!,
    ));
  }
  for (final m in boxOnly.allMatches(text)) {
    if (found.any((f) => m.start < f.$2 && f.$1 < m.end)) continue;
    // "3 middagar varav två matlådor på fredag" counts dishes, not days.
    if (text.substring(0, m.start).contains('varav')) continue;
    final named = daysIn(m.group(1)!);
    if (named.isEmpty) continue;
    found.add((m.start, m.end, LunchboxDayChange.only(named), m.group(0)!));
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  if (found.isNotEmpty) lunchbox = found.last.$3;
  for (final f in found.reversed) {
    understood.add(TraceEntry(label: f.$4.trim(), category: TraceCategory.day));
    text = text.replaceRange(f.$1, f.$2, ' ');
  }
  return (text: text, lunchbox: lunchbox);
}
