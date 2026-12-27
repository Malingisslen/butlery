/// Reads what a wish says of a party ("bjudning på lördag, vi blir 10") and of
/// how many eat on a day, however the words are ordered. Pure: no I/O.
///
/// Only a part of the wish made of nothing but such words is taken out of the
/// text. Anything else said beside them, a no above all, is left as written.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/services/menu/parser/eater_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';
import 'package:butlery/services/menu/parser/sentence_ends.dart';

// Any kalas is a party, but an "inbjudning" is a letter.
final _party = RegExp(
  '$wordStart(?:(?:middags|mat|släkt|vän|jul|påsk)?bjudning(?:en)?'
  '|[a-zåäö]*kalas(?:et)?'
  '|[a-zåäö]*fest(?:en)?(?!\\s+i\\s+magen)'
  '|(?:bjud|par|fest|vän|släkt|tjej|kill)middag(?:en)?'
  '|(?:kräft|surströmmings)skiva(?:n)?|(?:middags)?gäster|främmande|(?:folk|vänner|kompisar)\\s+(?:över|hit)|får\\s+(?:(?:vi|jag)\\s+)?besök'
  '|bjud(?:a|er|it)\\s+(?:(?:vi|jag)\\s+)?(?:hem|in|(?:[a-zåäö]+\\s+(?:och\\s+)?){0,3}på\\s+(?:middag|mat)))$wordEnd',
);

/// A no, or a party somebody else gives or that is over.
final _denied = RegExp(
  '$wordStart(?:ingen|inget|inga|inte|ej|utan|slipper|inställd|inställt)'
  r'(?:\s+(?!och|men|samt)[a-zåäö]+){0,2}\s*$|'
  '$wordStart(?:hade|skulle|bortbjud[a-zåäö]*|bjuden|bjudna|(?:ska|går|gå|åker|åka)'
  '\\s+(?:på|till))$wordEnd',
);

/// "Sonen är på kalas", "grannen har fest".
final _theirs = RegExp(
  '$wordStart(?:sonen|dottern|barnen|granne[a-zåäö]*|grannarna|kolleg[a-zåäö]*'
  '|kompis[a-zåäö]*|vän|vännen|syster[a-zåäö]*|bror[a-zåäö]*|någon)'
  '\\s+(?:har|är|ska)$wordEnd|$wordStart(?:är\\s+på)$wordEnd',
);

/// A party the wish says somebody goes to, or that is called off.
final _elsewhere = RegExp(
  '$wordStart(?:(?:ska|går|åker|kör)\\s+dit|inställd|inställt)$wordEnd',
);

final _stretch = RegExp('[^;]+');
final _countsGuests = RegExp('gäster|besök');

/// A sentence that ends parts the words as a comma does: "Bjudning på lördag.
/// Vi blir 8" is one party. The comma of "3,5" parts nothing.
final _partEnd = RegExp(
  r'\s*(?:(?<!\d),|,(?!\d)|\.)\s*|\s+(?:och|men|samt)\s+',
);
final _wordBefore = RegExp(r'([a-zåäö]+)\s+$');

/// Words that say nothing of the food, so a part of only these goes whole.
final _filler =
    ('en ett har ha får få vi jag oss mig hos hemma ska blir är det då vill '
            'planera planerar planerad gärna sen sedan så stor liten lite för '
            'till med på i också dessutom fixa räkna kommer äter totalt alltså '
            'gäster folk middag middagen kväll kvällen här bara ihop '
            'tillsammans vid bordet mormor morfar farmor farfar mamma pappa '
            'släkten vänner kompisar grannarna svärföräldrarna över av besök runt vännerna släktingar')
        .split(' ')
        .toSet();

/// Reads the parties of [text] into [pins], each with a chip in [understood],
/// and gives back what is left of the wish. "8 gäster" are eight beside the
/// household. A lunch, a no or a party without one clear day is left as written.
/// With a count out of bounds the party is read and the count left in the text.
String extractParties(
  String text,
  Lexicon lexicon,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
) => _bySentence(text, lexicon, (sentence) {
  for (final part in sentence.parts) {
    final said = _party.firstMatch(part.text);
    if (said == null) continue;
    final ahead = part.text.substring(0, said.start);
    if (_denied.hasMatch(ahead) || _theirs.hasMatch(ahead)) continue;
    final day = sentence.dayFor(part);
    if (day == null) continue;
    final dayPart = sentence.parts[day.part];
    final saidCount = sentence.peopleFor(part, day);
    if (part.saysLunch ||
        dayPart.saysLunch ||
        (saidCount != null && sentence.parts[saidCount.part].saysLunch) ||
        sentence.parts.any((p) => _elsewhere.hasMatch(p.text))) {
      continue;
    }
    // More than the app can count stays in the text, so the app says it was
    // not understood.
    final people = saidCount != null && isValidEaterCount(saidCount.count)
        ? saidCount
        : null;
    // "Vi har folk över på lördag, 5 gäster" says one party twice.
    if (!pins.any((p) => p.isParty && p.weekdayIndex == day.weekday)) {
      pins.add(
        EaterCountPin(
          weekdayIndex: day.weekday,
          mealType: 'middag',
          count: people?.count,
          isParty: true,
          besideHousehold:
              people != null &&
              (people.areGuests ||
                  // "Vi får gäster på fredag, 3 st" counts the guests.
                  (_countsGuests.hasMatch(said.group(0)!) && !people.isAll)),
        ),
      );
      understood.add(
        TraceEntry(
          label: [said.group(0)!, day.text, ?people?.text].join(' '),
          category: TraceCategory.day,
        ),
      );
    }
    final before = _wordBefore
        .firstMatch(part.text.substring(0, said.start))
        ?.group(1);
    final isSaid =
        (before != null && saysOfDish(before, lexicon)) ||
        saidWith.hasMatch(part.text.substring(said.end)) ||
        saidWith.hasMatch(dayPart.text.substring(day.end));
    final isElsewhere = day.part != part.index;
    part.take(
      said.start,
      said.end,
      leave: !isSaid
          ? ''
          : isElsewhere
          ? 'middag på ${day.name}'
          : 'middag',
    );
    dayPart.take(day.start, day.end, leave: 'på ${day.name}');
    if (people != null) {
      sentence.parts[people.part].take(people.start, people.end);
    }
  }
});

/// Reads "lördag kommer släkten, vi blir 9" and "äter vi två på onsdag": what
/// the fixed phrases of `extractEaterCounts` do not cover.
String extractSpokenCounts(
  String text,
  Lexicon lexicon,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
) => _bySentence(text, lexicon, (sentence) {
  // "Bjudning på lördag för 8. Fisk på fredag": in a sentence that names one
  // day, a number said beside it is of that day. "Gäster på lördag, 4 st fisk på
  // fredag" says two days in one, and when other days are said a dish may not
  // stand between the number and the day.
  final saysOneDay = sentence.parts.expand((p) => p.days).length == 1;
  final saysOneNumber = sentence.parts.expand((p) => p.people).length == 1;
  if (!sentence.hasEnds && !(saysOneDay && saysOneNumber)) return;
  final beside = [
    for (final p in sentence.parts)
      if (p.days.length == 1 &&
          p.people.length == 1 &&
          (saysOneDay ||
              sentence.daysAround(p).length == 1 &&
                  p.saysNothingBetween(p.days.single, p.people.single)))
        p,
  ];
  if (beside.isNotEmpty) {
    for (final part in beside) {
      _pinSpoken(
        sentence,
        part.days.single,
        part.people.single,
        pins,
        understood,
      );
    }
    return;
  }
  final day = [for (final p in sentence.parts) ...p.days].singleOrNull;
  if (day == null || sentence.parts[day.part].people.isNotEmpty) return;
  final counts = [for (final p in sentence.parts) ...p.people];
  // "Vi är fyra, fisk på fredag" says who lives there. "Kalas på söndag! 12 st
  // kommer" is of the day just said.
  final people =
      counts.where((people) => people.isBecoming).singleOrNull ??
      counts
          .where(
            (people) =>
                people.part == day.part + 1 &&
                sentence.parts[people.part].joint.contains(sentenceEnd),
          )
          .singleOrNull;
  if (people == null) return;
  _pinSpoken(sentence, day, people, pins, understood);
});

void _pinSpoken(
  _Sentence sentence,
  _Day day,
  _People people,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
) {
  final dayPart = sentence.parts[day.part];
  final peoplePart = sentence.parts[people.part];
  if (people.areGuests ||
      !isValidEaterCount(people.count) ||
      _denied.hasMatch(dayPart.text) ||
      pins.any((p) => p.weekdayIndex == day.weekday)) {
    return;
  }
  pins.add(
    EaterCountPin(
      weekdayIndex: day.weekday,
      mealType: dayPart.saysLunch || peoplePart.saysLunch ? 'lunch' : 'middag',
      count: people.count,
    ),
  );
  understood.add(
    TraceEntry(
      label: '${day.text} ${people.text}',
      category: TraceCategory.day,
    ),
  );
  dayPart.take(day.start, day.end, leave: 'på ${day.name}');
  peoplePart.take(people.start, people.end);
}

String _bySentence(
  String text,
  Lexicon lexicon,
  void Function(_Sentence sentence) read,
) {
  final words = eaterWordsOf(lexicon);
  return text.replaceAllMapped(_stretch, (m) {
    final said = m.group(0)!;
    final sentence = _Sentence(
      withDaysApart(withFamiliesSummed(said, words), words),
      words,
    );
    read(sentence);
    return sentence.parts.any((p) => p._taken.isNotEmpty)
        ? sentence.parts.map((p) => p.left).join()
        : said;
  });
}

typedef _Day = ({
  int part,
  int start,
  int end,
  String text,
  String name,
  int weekday,
});

typedef _People = ({
  int part,
  int start,
  int end,
  String text,
  int count,
  bool areGuests,
  bool isBecoming,
  bool isAll,
});

class _Sentence {
  final List<_Part> parts = [];

  _Sentence(String text, EaterWords words) {
    var start = 0;
    var joint = '';
    for (final m in _partEnd.allMatches(text)) {
      parts.add(
        _Part(parts.length, joint, text.substring(start, m.start), words),
      );
      joint = m.group(0)!;
      start = m.end;
    }
    parts.add(_Part(parts.length, joint, text.substring(start), words));
  }

  /// Whether the wish is read with its sentences apart.
  bool get hasEnds => parts.any((p) => p.joint.contains(sentenceEnd));

  /// The days said between the sentence ends around [part].
  List<_Day> daysAround(_Part part) {
    bool starts(_Part p) => p.joint.contains(sentenceEnd);
    var from = part.index;
    while (from > 0 && !starts(parts[from])) {
      from--;
    }
    return [
      for (final p in [
        ...parts.sublist(from, part.index + 1),
        ...parts.skip(part.index + 1).takeWhile((p) => !starts(p)),
      ])
        ...p.days,
    ];
  }

  /// The day of [part], or the sentence's single day when that is said on
  /// its own: "fisk på fredag och en bjudning" gives the party no day.
  _Day? dayFor(_Part part) {
    if (part.days.isNotEmpty) return part.days.singleOrNull;
    final day = [for (final p in parts) ...p.days].singleOrNull;
    if (day == null) return null;
    return parts[day.part].saysOnly(day.start, day.end) ? day : null;
  }

  /// The number said in [part], or as an afterthought to it: "kalas på
  /// fredag, vi blir 12". "Vi är fyra, kalas på fredag" is who lives there.
  _People? peopleFor(_Part part, _Day day) {
    if (part.people.isNotEmpty) return part.people.singleOrNull;
    if (!hasEnds && parts.expand((p) => p.people).length != 1) return null;
    final said = [
      for (final p in parts)
        if (!p.days.any((d) => d != day))
          for (final people in p.people)
            if (p.index > part.index || people.isBecoming) people,
    ];
    return said.singleOrNull ??
        said.where((people) => people.isBecoming).singleOrNull;
  }
}

/// One stretch of a sentence between its commas and "och".
class _Part {
  final int index;
  final String joint;
  final String text;
  final List<_Day> days;
  final List<_People> people;
  final List<({int start, int end, String leave})> _taken = [];

  _Part(this.index, this.joint, this.text, EaterWords words)
    : days = _daysIn(index, text, words),
      people = _peopleIn(index, text, words);

  bool get saysLunch => text.contains('lunch');

  void take(int start, int end, {String leave = ''}) {
    final same = _taken.where((t) => start < t.end && t.start < end).toList();
    for (final t in same) {
      _taken.remove(t);
      if (t.start < start) start = t.start;
      if (t.end > end) end = t.end;
      leave = [t.leave, leave].where((w) => w.isNotEmpty).join(' ');
    }
    _taken.add((start: start, end: end, leave: leave));
  }

  bool saysOnly(int start, int end) =>
      _isFiller('${text.substring(0, start)} ${text.substring(end)}');

  bool saysNothingBetween(_Day day, _People people) {
    final (from, to) = day.end <= people.start
        ? (day.end, people.start)
        : (people.end, day.start);
    return from >= to || _isFiller(text.substring(from, to));
  }

  static bool _isFiller(String text) => RegExp(
    '[a-zåäöé0-9]+',
  ).allMatches(text).every((m) => _filler.contains(m.group(0)));

  String get left {
    if (_taken.isEmpty) return '$joint$text';
    _taken.sort((a, b) => a.start.compareTo(b.start));
    final others = StringBuffer();
    final kept = StringBuffer();
    var at = 0;
    for (final t in _taken) {
      final between = text.substring(at, t.start);
      others.write('$between ');
      kept.write('$between${t.leave}');
      at = t.end;
    }
    others.write(text.substring(at));
    kept.write(text.substring(at));
    final leavesDish = _taken.any((t) => t.leave.startsWith('middag'));
    return !leavesDish && _isFiller('$others') ? ' ' : '$joint$kept';
  }

  static List<_Day> _daysIn(int part, String text, EaterWords words) => [
    for (final m in RegExp(
      '$wordStart(?:(?:på|i)\\s+)?(${words.day})(?:en)?$wordEnd:?',
    ).allMatches(text))
      if (words.days[m.group(1)] case final weekday?)
        (
          part: part,
          start: m.start,
          end: m.end,
          text: m.group(0)!,
          name: m.group(1)!,
          weekday: weekday,
        ),
  ];

  static final _becoming = RegExp(
    '$wordStart(?:vi\\s+blir|blir\\s+vi)$wordEnd',
  );

  /// The number is everybody at the table.
  static final _all = RegExp('${wordStart}vi$wordEnd|totalt|alltså');

  /// "vi är fyra då", "alltså 5 totalt": the number is of the day just said.
  static final _thatDay = RegExp(
    '^(?:alltså|totalt)$wordEnd|^[^,]*$wordStart(?:då|totalt)$wordEnd',
  );

  static final _alone = RegExp(
    '$wordStart(?:bara\\s+jag|(?:jag\\s+är\\s+)?ensam)(?:\\s+hemma)?$wordEnd',
  );

  static List<_People> _peopleIn(int part, String text, EaterWords words) {
    final named = RegExp(
      '$wordStart(${words.number})\\s+(?:personer|pers|portioner|st|stycken'
      '|barn|vuxna|totalt|(?:vid|runt)\\s+bordet|till\\s+bords|(gäster|vänner|kompisar))$wordEnd',
    );
    // A number that a food, a time or a price follows is of that.
    final counted = RegExp(
      '$wordStart(?:för|till|(vi\\s+blir|blir\\s+vi)|vi\\s+(?:är|äter)'
      '|(?:är|äter)\\s+vi|ska(?=\\s+\\S+\\s+äta)|räkna\\s+med|totalt|alltså)\\s+'
      '(?:(?:bara|endast|ca|cirka|totalt|nog|alla|ungefär|hela)\\s+)?'
      '(${words.number})$wordEnd'
      '(?=\\s*(?:\$|:|(?:på|i|hemma|då|totalt|vid|runt|här|till|äta|denna|den)$wordEnd))',
    );
    final found = <_People>[
      for (final m in _alone.allMatches(text))
        (
          part: part,
          start: m.start,
          end: m.end,
          text: m.group(0)!,
          count: 1,
          areGuests: false,
          isBecoming: false,
          isAll: true,
        ),
      for (final m in counted.allMatches(text))
        if (countOf(m.group(2), words) case final n?)
          (
            part: part,
            start: m.start,
            end: m.end,
            text: m.group(0)!,
            count: n,
            areGuests: false,
            isAll: _all.hasMatch(m.group(0)!),
            isBecoming:
                m.group(1) != null ||
                _thatDay.hasMatch(m.input.substring(m.start)),
          ),
      for (final m in named.allMatches(text))
        if (countOf(m.group(1), words) case final n?)
          (
            part: part,
            start: m.start,
            end: m.end,
            text: m.group(0)!,
            count: n,
            areGuests: m.group(2) != null,
            isAll: _all.hasMatch(text.substring(0, m.start)),
            isBecoming: _becoming.hasMatch(text.substring(0, m.start)),
          ),
    ];
    // "Vi är åtta runt bordet" is one number said in two ways.
    return [
      for (final (i, one) in found.indexed)
        if (!found.take(i).any((p) => one.start < p.end && p.start < one.end))
          one,
    ];
  }
}
