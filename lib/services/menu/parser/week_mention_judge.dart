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

  /// A count of dishes ("14 middagar"), which names no weeks: only whether it
  /// is asked for is judged.
  final bool isDinners;

  /// Whether the weeks are turned down: "inte två veckor".
  bool isRefused = false;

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

const _storage = '(?:kyl|frys)(?:en|s|skåp(?:et)?|box(?:en)?)?';

/// "Klarar sig", "färskt", "i kylen": how long the food keeps.
final _keeps = RegExp(
  '$_s(?:(?:klara[r]?|stå[r]?|hålle[r]?)\\s+sig|färsk[at]?|fräsch[at]?|hållbar[at]?|ätbar[at]?|'
  '(?:i|på)\\s+$_storage)(?:\\s+(?:i|minst|upp|till|länge|gott)$_e)*\\s*\$',
);
final _inStorage = RegExp('^\\s*(?:i|på)\\s+$_storage$_e');

/// "Bröd som är gott två veckor": what is said of a food or a thing is not the
/// plan, where "middagar som barnen gillar, två veckor" is.
final _ofSomething = RegExp(
  '(?<![a-zåäö]*(?:meny|menyn|plan|planen|matsedel|matsedeln|schema|schemat|lista|listan|mat|middagar|luncher|'
  'rätter|recept|måltider|vecka|veckor)\\s+)$_s(?:som|vilka|vilket)(?:\\s+[a-zåäö]+){1,5}\\s*\$',
);
final _forThem = RegExp('^(?:för|till|över|på)$_e');

/// What has been, not what is wanted.
final _been = RegExp(
  '$_s(?:vi|jag|han|hon|de|dom|man|barnen|familjen)\\s+åt$_e|'
  // "Middag åt fyra" says for whom.
  '$_s(?:åt)(?!\\s+(?:\\d|en|två|tre|fyra|fem|sex|sju|åtta|oss|mig|hela|alla|min|mina|mitt|vår|våra|vårt|familj|barn))|'
  '$_s(?:åkte|gjorde|fick|körde|planerade|testade|provade|lagade|gick|sist|senast|'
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
final _otherErrandOfDishes = RegExp(
  '$_s(?:radera|rensa|ta\\s+bort|exportera|skriv\\s+ut|dela|flytta|kopiera|ångra|hur)$_e',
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

final _isEnglish = RegExp('$_s(?:weeks?|fortnight|days?)');
final _englishNo = RegExp(
  '$_s(?:not|no|never|without|skip|avoid|instead\\s+of|rather\\s+than)'
  '(?:\\s+(?:for|the|a|another|making|doing|planning))*\\s*\$|'
  '$_s(?:don[\'’]?t|doesn[\'’]?t|didn[\'’]?t|won[\'’]?t|can[\'’]?t|cannot|'
  'couldn[\'’]?t|shouldn[\'’]?t|wouldn[\'’]?t|do\\s+not|does\\s+not|did\\s+not|'
  'will\\s+not|can\\s+not|never|not|stop|skip|avoid)'
  '(?:\\s+(?:want|need|like|plan|make|do|give|create|generate|fill|build|'
  'me|us|to|a|the|for|any|another|such|that|this|really|just|'
  'meals?|menus?|food|dinners?))*\\s*\$',
);
final _englishBefore = RegExp(
  '$_s(?:in|every|each|after|within|last|past|previous|lasts?|keeps?|cancel|'
  'delete|remove)(?:\\s+(?:for|the|a|another|making|doing|planning))*\\s*\$|'
  '$_s(?:away|gone|been|was|were|had|ate|made|leaving|travel(?:ling|ing)?|trip|'
  'vacation|holiday|visiting|stay(?:s|ing)?|sick|ill|fasting|wait(?:ed|ing)?|'
  'stored?|frozen|freeze|fridge|freezer|going(?!\\s+to\\s+(?:need|want|have|make|cook|eat)))$_e',
);
final _englishAfter = RegExp(
  '^\\s*(?:ago|old|later|from\\s+now|of\\s+(?:vacation|holiday|travel[a-z]*))$_e',
);
final _mindChange = RegExp(
  '$_s(?:bara|räcker|nej|endast|hellre|istället|i\\s+stället|förresten|ändå)$_e',
);

/// "Maten räcker fram till löning om två veckor".
final _lastsUntil = RegExp('$_s(?:räck|håll)[a-zåäö]*$_e');

/// "Maten ska räcka två veckor" is how much to plan.
final _mustLast = RegExp(
  '$_s(?:mat|maten|meny|menyn|planen|matsedeln|middagarna|luncherna|det|den)\\s+(?:ska|skall|måste|behöver|bör)\\s+räcka$_e',
);

const _planIt =
    '(?:(?:och|jag|vi|planera|gör|fixa|ta|kör|vill|ska|ha|behöver|ge|mig|oss|en|meny|mat|för|det|'
    'gäller|blir|räcker|med|nu|just)\\s+)*';
const _oneWeekHere = '(?:den\\s+här|denna|nästa)';
final _onlyThisWeek = RegExp(
  '(?:^|[.,;!?:\\n(]|$_s(?:men|så|och)$_e)\\s*$_planIt'
  '(?:(?:bara|endast|enbart)\\s+$_planIt$_oneWeekHere(?:\\s+veckan?)?|'
  '$_oneWeekHere\\s+veckan?\\s+(?:bara|endast))'
  '(?=\\s*(?:\$|[.,;!?)\\n]|(?:tack|nu|räcker|behöver|behövs|ska|gäller|först|utan|med)$_e))',
);

/// Whether the wish says outright that it is for a single week, whatever weeks
/// it names besides: "800 kr på två veckor men planera bara denna".
bool saysOnlyThisWeek(String text) => _onlyThisWeek.hasMatch(text);

/// What stands before and after [m] in its own part of [text].
({String left, String right}) clauseAround(String text, WeekMention m) {
  final before = text.substring(0, m.start);
  final breaks = weekClauseBreak.allMatches(before);
  final after = text.substring(m.end);
  return (
    left: breaks.isEmpty ? before : before.substring(breaks.last.end),
    right: after.substring(
      0,
      weekClauseBreak.firstMatch(after)?.start ?? after.length,
    ),
  );
}

/// Sets what [m] in [text] is about.
void judgeWeekMention(String text, WeekMention m) {
  final (:left, :right) = clauseAround(text, m);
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
  m.isRefused =
      !contrasts && _notThese.hasMatch(left) && !_tooMuch.hasMatch(left) ||
      _isEnglish.hasMatch(whole) && _englishNo.hasMatch(left);
  final errand = m.isDinners ? _otherErrandOfDishes : _otherErrand;
  if (m.isTooFew ||
      _passed.hasMatch(adj.orEmpty()) ||
      _whenBefore.hasMatch(left) ||
      _whenAfter.hasMatch(right) ||
      _lasts.hasMatch(left) && !_mustLast.hasMatch(left) ||
      _been.hasMatch(left) && !_asksFor.hasMatch(left) ||
      _beenAfter.hasMatch(right) ||
      _asksAbout.hasMatch(_sentenceOf(text, m)) ||
      m.weeks > 1 && errand.hasMatch(left) ||
      _notTheSame.hasMatch(left) ||
      m.isRefused) {
    m.kind = WeekMentionKind.elsewhere;
  } else if (_awayAfter.hasMatch(right) ||
      !m.isDinners &&
          (_keeps.hasMatch(left) ||
              _inStorage.hasMatch(right) ||
              _ofSomething.hasMatch(left) && !_forThem.hasMatch(whole)) ||
      lead.startsWith('om') &&
          _lastsUntil.hasMatch(left) &&
          !_mustLast.hasMatch(left) ||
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

final _numberedItem = RegExp(r'(vecka|weeks?|wks?|v)?\.?\s*(\d+)');
final _rangeSign = RegExp('-|–|till');
final _commaLast = RegExp(r',\s*\d+$');

/// "Vecka 3 och 4 med fisk" is two weeks in a row, "vecka 3 och 4 stekt fisk"
/// may be four dishes.
final _goesOnAfterWeeks = RegExp(
  '^\\s*(?:(?:med|utan|för|där|som|i|på|till|ska|behöver|vill|with|without|for)$_e|'
  '[a-zåäö]+(?:iskt|anskt|fritt|snabbt|billigt)$_e)',
);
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
  // "Vecka 7, 8 och 9 utan fisk" is a list of weeks, "vecka 3, 4 med fisk" is
  // one week and four dishes.
  final isOpen = _commaLast.hasMatch(rest);
  var span = 1;
  for (final item in items) {
    final week = int.parse(item.group(2)!);
    if (last < 1 || last > 53 || week < 1 || week > 53) return null;
    final step = week > last ? week - last : week + 52 - last;
    if (step > _nearWeeks && item.group(1) == null) return null;
    if (!atRunEnd && !isRange && item.group(1) == null) {
      final overYear = last >= 51 && week == 1;
      final isWeek =
          week >= _minUnambiguousWeek ||
          overYear ||
          step == 1 && _goesOnAfterWeeks.hasMatch(trailing);
      if (isOpen || !isWeek) return null;
    }
    span += step;
    last = week;
  }
  return isRange ? span : items.length + 1;
}
