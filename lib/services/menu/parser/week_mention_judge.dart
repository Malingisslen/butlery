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
  WeekMention(this.match, this.weeks, {this.number, this.isBare = false});

  final RegExpMatch match;
  final int weeks;

  /// The number as it stands in the text, where there is one.
  final ({int start, int end})? number;

  /// A number whose weeks are named elsewhere: "nej förresten, en räcker".
  final bool isBare;

  WeekMentionKind kind = WeekMentionKind.asked;
  bool changesMind = false;

  /// Whether the words themselves hold a no: "inte två".
  bool get saysNot => _saysNot.hasMatch(match.group(0)!);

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
  if (m.match.namedGroup('short') != null ||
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
  } else if (_tellsBefore.hasMatch(left) ||
      _during.hasMatch(whole) && !_planned.hasMatch('$left $right')) {
    m.kind = WeekMentionKind.told;
  }
}

final _stop = RegExp(r'[.!?\n]');

String _sentenceOf(String text, WeekMention m) {
  final from = m.start == 0 ? -1 : text.lastIndexOf(_stop, m.start - 1);
  final to = text.indexOf(_stop, m.end);
  return text.substring(from + 1, to < 0 ? text.length : to);
}
