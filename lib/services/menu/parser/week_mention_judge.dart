/// Whether weeks named in a wish are asked for, only told, or about something
/// else (BUT-2548): "meny för två veckor", "semestern är två veckor", "räcker i
/// två veckor". Read for `two_week_reader.dart`. Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _s = wordStart;
const _e = wordEnd;

enum WeekMentionKind {
  /// The weeks are what is asked for.
  asked,

  /// They are told rather than asked ("semestern är två veckor").
  told,

  /// They say when, how long something keeps, or what is not wanted.
  elsewhere,
}

class WeekMention {
  WeekMention(
    this.match,
    this.weeks, {
    this.number,
    this.isBare = false,
    this.isDinners = false,
  });

  final RegExpMatch match;
  final int weeks;

  /// The number as it stands in the text, where there is one.
  final ({int start, int end})? number;

  /// A number whose weeks are named elsewhere: "nej förresten, en räcker".
  final bool isBare;

  /// Dinners enough for the weeks ("14 middagar"), which name no weeks. A
  /// number of weeks said elsewhere goes before them.
  final bool isDinners;

  WeekMentionKind kind = WeekMentionKind.asked;
  bool changesMind = false;

  /// Whether the words themselves hold a no: "inte två".
  bool get saysNot => _saysNot.hasMatch(match.group(0)!);

  /// Whether the weeks are called too few: "två veckor räcker inte".
  bool get isTooFew =>
      match.groupNames.contains('short') && match.namedGroup('short') != null;

  int get start => match.start;
  int get end => match.end;
}

/// Where one part of a wish ends and the next begins.
final weekClauseBreak = RegExp('[.,;!?:\\n]|$_s(?:men|så)$_e');

final _saysNot = RegExp('$_s(?:inte|ej)$_e');
final _ratherThan = RegExp('${_s}utan$_e');

const _gap = '(?:\\s+(?:ca|cirka|typ|ungefär|drygt|nästan|bara|knappt))*';

/// "Om två veckor", "de senaste två veckorna", "var tredje vecka".
final _whenBefore = RegExp(
  '$_s(?:om|inom|efter|sen|sedan|var|vart|senaste|förra|gångna|föregående|tidigare)'
  '$_gap(?:\\s+(?:de|dom))?\\s*\$',
);
final _whenAfter = RegExp(
  '^\\s*(?:sedan|sen|tillbaka|kvar|gamm[a-zåäö]+|tidigare|i\\s+taget|åt\\s+gången|'
  'någon\\s+gång|nån\\s+gång|är\\s+för|till\\s+(?:lön|löning|jul|påsk|midsommar|'
  'semester|kalas|fest|bröllop|dess|vi))$_e',
);
final _passed = RegExp(
  '(?:sedan|sen|förra|gångna|senaste|tidigare)\\s*\$',
);

/// What lasts, keeps or is away for the weeks.
final _lasts = RegExp(
  '$_s(?:räck[a-zåäö]*|håll[a-zåäö]*|höll|frys[a-zåäö]*|förvar[a-zåäö]*|spar[a-zåäö]*|'
  'lagra[a-zåäö]*|bort|borta|bortrest[a]?|utomlands|iväg|banta[r]?|fasta[r]?|dieta[r]?|'
  'träna[r]?|sjuk[a]?|väntat|väntar|gäller)(?:\\s+[a-zåäö]+){0,2}\\s*\$',
);

/// What has been, not what is wanted.
final _been = RegExp(
  '$_s(?:åkte|åt|gjorde|fick|körde|planerade|testade|provade|lagade|gick|sist|senast|'
  'förra|igår|har\\s+(?:[a-zåäö]+\\s+){0,2}[a-zåäö]{2,}(?:it|at|ått|ett|rt|tt)|'
  'hade(?!\\s+(?:velat|önskat|tänkt|behövt|gärna)))$_e',
);

/// "I två veckor har jag varit trött", "två veckor åt vi pasta", but not "två
/// veckor åt oss".
final _beenAfter = RegExp(
  '^\\s*(?:har|hade|var|åt(?=\\s+(?:vi|jag|han|hon|de|dom|man|barnen))|åkte|fick|gick|'
  'bodde|levde)$_e',
);

/// "Jag har fått i uppgift att planera två veckor" is asked all the same.
final _asksFor = RegExp(
  '$_s(?:planera|göra|gör|fixa|ha|få|ta|skapa|fyll|fylla|ordna|kör|ändra|byt|ge\\s+(?:mig|oss)|'
  'till|behöver|önskar)(?:\\s+(?:mig|oss|gärna))?\\s*\$',
);

/// A question about the app or about food rather than a wish for a menu.
final _asksAbout = RegExp(
  '^\\s*hur$_e|${_s}i\\s+appen$_e|${_s}kan\\s+appen$_e',
);
final _otherErrand = RegExp(
  '$_s(?:radera|rensa|ta\\s+bort|hittar?|visa|sök|exportera|skriv\\s+ut|dela|flytta|byt|'
  'ändra|kopiera|ångra|funderar|kanske|hur)$_e',
);
final _notThese = RegExp(
  '$_s(?:inte|ej|aldrig|ingen|inga|inget|slippa|skippa)'
  '(?:\\s+(?:ha|en|ens|bara|hela|planera|göra|för|i|de))*\\s*\$',
);
final _tooMuch = RegExp('$_s(?:orkar|hinner)$_e');
final _notTheSame = RegExp(
  '${_s}samma$_e|$_s(?:inte|aldrig|inga|ingen|slippa)\\s+(?:[a-zåäö]+\\s+){0,2}'
  '(?:upprepa[a-zåäö]*|likadan[a-zåäö]*)$_e',
);
final _planned = RegExp(
  '$_s(?:meny[a-zåäö]*|mat[a-zåäö]*|middag[a-zåäö]*|lunch[a-zåäö]*|rätt(?:er)?|recept|'
  'planer[a-zåäö]*|hjälp[a-zåäö]*|laga|fyll[a-zåäö]*|gör|fixa|ordna)$_e',
);
final _tellsBefore = RegExp('$_s(?:är|blir|varar)\\s*\$');
final _during = RegExp('^(?:det\\s+(?:är|blir)|i|under)$_e');

/// "Två veckor är vi borta".
final _awayAfter = RegExp(
  '^\\s*(?:är|ska|åker|reser)\\s+(?:vi|jag|han|hon|de|dom|familjen|barnen)\\s+'
  '(?:[a-zåäö]+\\s+)?(?:bort|borta|bortresta?|iväg|utomlands|på\\s+(?:resa|semester))$_e',
);

/// A diet or a trial that lasts the weeks: "jag ska vara laktosfri i två
/// veckor som test".
final _livesSo = RegExp(
  '$_s(?:vara|är|äta|äter|leva|lever|testa[r]?|prova[r]?|som\\s+(?:ett\\s+)?test|'
  'på\\s+prov)$_e',
);

/// Dinners already there, for the freezer, to choose among, or recounted from
/// the past ("14 middagar förra månaden var pasta"). The bar stands where the
/// dinners do.
final _notDinnersToPlan = RegExp(
  '$_s(?:frys|jobba)[a-zåäö]*|$_s(?:har|hade|finns|fått|sparat|bland|av)\\s+(?:redan\\s+)?\\||'
  '$_s(?:att\\s+välja|välja\\s+(?:på|mellan|bland)|kvar|redan|sparade|planerade)$_e|'
  '$_s(?:förra|senaste|gångna|föregående|tidigare|hittills|igår|i\\s+går|i\\s+fjol|förut|sedan)$_e|'
  '$_s(?:var|blev|åts|lagades|gjordes|serverades|kostade|innehöll|gjorde|lagade|gick\\s+åt|'
  'åt\\s+(?:vi|jag|han|hon|de|dom|man|barnen)|'
  'har\\s+(?:vi|jag|han|hon|de|dom|man|barnen|varit|ätit|lagat|gjort|blivit)|'
  'hade\\s+(?:vi|jag|han|hon|de|dom|man|barnen|varit|ätit|lagat|gjort|blivit))$_e',
);

final _isEnglish = RegExp('$_s(?:weeks?|fortnight)');
final _englishBefore = RegExp(
  '$_s(?:in|every|each|after|within|last|past|previous|lasts?|keeps?|not|no|'
  'never|without|skip|avoid|cancel|delete|remove|instead\\s+of|rather\\s+than)'
  '(?:\\s+(?:for|the|a|another|making|doing|planning))*\\s*\$|'
  '$_s(?:don[\'’]?t|doesn[\'’]?t|didn[\'’]?t|won[\'’]?t|can[\'’]?t|cannot|'
  'couldn[\'’]?t|shouldn[\'’]?t|wouldn[\'’]?t|do\\s+not|does\\s+not|did\\s+not|'
  'will\\s+not|can\\s+not|never|not|stop|skip|avoid)'
  '(?:\\s+(?:want|need|like|plan|make|do|give|create|generate|fill|build|'
  'me|us|to|a|the|for|any|another|such|that|this|really|just))*\\s*\$|'
  '$_s(?:away|gone|been|was|were|had|ate|made)$_e',
);
final _englishAfter = RegExp('^\\s*(?:ago|old|later|from\\s+now)$_e');
final _mindChange = RegExp(
  '$_s(?:bara|räcker|nej|endast|hellre|istället|i\\s+stället|förresten|ändå)$_e',
);

/// Sets what [m] in [text] is about.
void judgeWeekMention(String text, WeekMention m) {
  final before = text.substring(0, m.start);
  final breaks = weekClauseBreak.allMatches(before);
  final left = breaks.isEmpty ? before : before.substring(breaks.last.end);
  final after = text.substring(m.end);
  final right = after.substring(
    0,
    weekClauseBreak.firstMatch(after)?.start ?? after.length,
  );
  final whole = m.match.group(0)!;
  m.changesMind = m.isBare || _mindChange.hasMatch('$left $right');
  if (m.isBare) {
    if (m.saysNot && !_ratherThan.hasMatch(whole)) {
      m.kind = WeekMentionKind.elsewhere;
    }
    return;
  }
  m.changesMind |=
      m.weeks == 1 &&
      (_asksFor.hasMatch(left) || left.trim().isEmpty && right.trim().isEmpty);
  final names = m.match.groupNames;
  final lead = names.contains('lead') ? m.match.namedGroup('lead')! : '';
  final adj = names.contains('adj') ? m.match.namedGroup('adj') : null;
  final contrasts = lead.startsWith('inte');
  if (m.isTooFew ||
      _passed.hasMatch(adj.orEmpty()) ||
      _whenBefore.hasMatch(left) ||
      _whenAfter.hasMatch(right) ||
      _lasts.hasMatch(left) ||
      _been.hasMatch(left) && !_asksFor.hasMatch(left) ||
      _beenAfter.hasMatch(right) ||
      _asksAbout.hasMatch(_sentenceOf(text, m)) ||
      m.weeks > 1 && _otherErrand.hasMatch(left) ||
      _notTheSame.hasMatch(left) ||
      (!contrasts && _notThese.hasMatch(left) && !_tooMuch.hasMatch(left))) {
    m.kind = WeekMentionKind.elsewhere;
  } else if (m.isDinners && _notDinnersToPlan.hasMatch('$left | $right') ||
      _awayAfter.hasMatch(right) ||
      _isEnglish.hasMatch(whole) &&
          (_englishBefore.hasMatch(left) || _englishAfter.hasMatch(right))) {
    m.kind = WeekMentionKind.elsewhere;
  } else if (m.isDinners ||
      _tellsBefore.hasMatch(left) ||
      _during.hasMatch(whole) &&
          (_livesSo.hasMatch('$left | $right') ||
              !_planned.hasMatch('$left $right'))) {
    m.kind = WeekMentionKind.told;
  }
}

final _namesOneWeek = RegExp(
  '(?<!$_s(?:i|per|varje|om)\\s)$_s(?:(?:nästa|den\\s+här|denna)\\s+veckan?|veckans?|'
  'veckomeny[a-zåäö]*|vecka\\s+(?:ett|en|\\d+))$_e',
);

/// The mention that says how many weeks [text] asks for. The last weeks asked
/// for stand, and a single week named after two only when it takes them back:
/// "en räcker", not "en vecka med fisk och en vecka med kött".
WeekMention? chosenWeeks(String text, List<WeekMention> mentions) {
  WeekMention? chosen;
  final asked = mentions.where((m) => m.kind == WeekMentionKind.asked);
  final sharesOut = asked.where((m) => m.weeks == 1 && !m.isBare).length > 1;
  for (final m in asked) {
    if (chosen == null || m.weeks > 1 || m.changesMind && !sharesOut) {
      chosen = m;
    }
  }
  if (chosen != null) return chosen;
  final told = mentions.where((m) => m.kind == WeekMentionKind.told).lastOrNull;
  if (told == null) return null;
  final others = text.replaceRange(told.start, told.end, ' ');
  return _namesOneWeek.hasMatch(others) ? null : told;
}

final _stop = RegExp(r'[.!?\n]');

String _sentenceOf(String text, WeekMention m) {
  final from = m.start == 0 ? -1 : text.lastIndexOf(_stop, m.start - 1);
  final to = text.indexOf(_stop, m.end);
  return text.substring(from + 1, to < 0 ? text.length : to);
}

const _endToken = '(?![a-zåäö0-9]|[-–]+[a-zåäö])';

/// Lookahead for where a numbered week run ends with no extra food/count words.
const numberedRunEnds =
    '(?=\\s*(?:\$|[.,;!?:)\\n]|(?:tack|pls|snälla|please|framåt|framöver)$_endToken|'
    'för\\s+\\d+\\s*(?:pers|vux|barn)))';

final _englishNumbers = 'one 1 two 2 three 3 four 4'.split(' ');

/// Number of weeks named by an English match ("two week menu", "fortnight").
int weeksInEnglish(RegExpMatch m) {
  final at = _englishNumbers.indexWhere(m.group(0)!.contains);
  return at < 0 ? 2 : at ~/ 2 + 1;
}

final _numberedItem = RegExp(r'(vecka|weeks?|v)?\.?\s*(\d+)');
final _rangeSign = RegExp('-|–|till');
final _commaSign = RegExp(',');
const _nearWeeks = 8;
const _minUnambiguousWeek = 15;

/// The number of weeks "vecka 52 till 1" or "Vecka 40 och 41 med fisk" names,
/// null when the numbers cannot all be weeks that follow each other.
int? weeksNumbered(String text, RegExpMatch m) {
  var last = int.parse(m.namedGroup('from')!);
  final rest = m.namedGroup('rest')!;
  final items = _numberedItem.allMatches(rest).toList();
  final trailing = text.substring(m.end);
  final atRunEnd = RegExp('^$numberedRunEnds').hasMatch(trailing);
  final isRange = _rangeSign.hasMatch(rest);
  final hasComma = _commaSign.hasMatch(rest);
  var span = 1;
  for (final item in items) {
    final week = int.parse(item.group(2)!);
    if (last < 1 || last > 53 || week < 1 || week > 53) return null;
    final step = week > last ? week - last : week + 52 - last;
    if (step > _nearWeeks && item.group(1) == null) return null;
    if (!atRunEnd && !isRange && item.group(1) == null) {
      final overYear = last >= 51 && week == 1;
      if (hasComma || (week < _minUnambiguousWeek && !overYear)) return null;
    }
    span += step;
    last = week;
  }
  return isRange ? span : items.length + 1;
}
