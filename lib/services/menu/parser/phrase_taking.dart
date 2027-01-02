/// Takes a phrase out of a wish without moving a no onto, or off, a food.
/// Shared by the readers that lift a whole phrase from the text before the
/// parser reads the rest. Pure: no I/O.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';

// Dart's \b is ASCII-only, so Swedish words are bounded by lookarounds.
const wordStart = r'(?<![a-zåäö0-9])';
const wordEnd = r'(?![a-zåäö0-9])';

final _segmentBreak = RegExp('[,;]|${wordStart}men$wordEnd');
final _joiner = RegExp('$wordStart(?:och|o|å|samt|plus|men|med)\\s+\$');
final _lead = RegExp(
  '$wordStart(?:(?:och|o|å|samt|plus|med|gärna|helst|mest|bara|endast|varav|några|lite)'
  '\\s+)+\$',
);
final _andNext = RegExp('^\\s*(?:och|o|å|samt|men)\\s+');
final _wordRe = RegExp(r'[a-zåäö0-9]+');

/// "Inget nytt och nötfritt", "inget nytt utan nötter": what follows is a
/// refusal of its own, which the no before it does not turn around.
final _ownRefusal = RegExp(
  '^\\s*(?:(?:och|samt|plus|med|gärna|helst|eller)\\s+)*'
  '(?:utan$wordEnd|[a-zåäö]+-?(?:fri|fritt|fria)$wordEnd)',
);

final _wordEndsHere = RegExp(r'[\p{L}\p{N}]$', unicode: true);
final _wordStartsHere = RegExp(r'^[\p{L}\p{N}]', unicode: true);

extension WordRewriting on String {
  /// As [replaceAllMapped], and two words the match stood between never become
  /// one: "10 middagar utan", not "10 middagarutan", whatever spaces or signs
  /// [pattern] takes.
  String replaceWords(RegExp pattern, String Function(RegExpMatch) by) {
    final out = StringBuffer();
    var last = '';
    void write(String piece, {required bool wasApart}) {
      if (piece.isEmpty) return;
      if (wasApart &&
          _wordEndsHere.hasMatch(last) &&
          _wordStartsHere.hasMatch(piece)) {
        out.write(' ');
      }
      out.write(piece);
      last = piece;
    }

    var from = 0;
    var isApart = false;
    for (final m in pattern.allMatches(this)) {
      final said = m.group(0)!;
      write(substring(from, m.start), wasApart: isApart);
      if (m.start > from) isApart = false;
      isApart = isApart || !_wordStartsHere.hasMatch(said);
      final put = by(m);
      write(put, wasApart: isApart);
      isApart = !_wordEndsHere.hasMatch(said) || put.isEmpty && isApart;
      from = m.end;
    }
    write(substring(from), wasApart: isApart);
    return out.toString();
  }
}

const _nos = {
  'inte', 'ej', 'icke', 'aldrig', 'ingen', 'inget', 'inga', 'utan', 'nej', //
  'varken', 'slipp', 'slippa', 'slipper', 'skippa', 'undvik', 'undviker',
  'undvika', 'hoppa', 'utom', 'förutom', 'exklusive', 'minus', 'eller', 'än',
  'hatar', 'ogillar', 'trött', 'trötta', 'less', 'tål', 'bort',
};

/// The numbers a wish may hold, in digits or in the lexicon's words.
class WishNumbers {
  WishNumbers.of(Lexicon lexicon)
    : _values = lexicon.of(LexiconCategory.numbers);

  final Map<String, String> _values;

  /// Longest word first, so a number word is not cut short by one it holds.
  late final String pattern = [
    '\\d+',
    ...(_values.keys.map(RegExp.escape).toList()
      ..sort((a, b) => b.length.compareTo(a.length))),
  ].join('|');

  int? read(String? said) => said == null
      ? null
      : readWishNumber(said) ?? int.tryParse(_values[said].orEmpty());
}

/// Whether a word says no, by itself or in [lexicon].
bool Function(String) refusalWordsOf(Lexicon lexicon) =>
    (word) =>
        _nos.contains(word) ||
        lexicon.of(LexiconCategory.negationWords).containsKey(word);

/// Whether [m] may be taken out of [text]: never next to a no, and after one
/// in the same part of the wish only when nothing follows it. [saysNo] when
/// the phrase holds a no itself ("inget nytt").
bool mayTakePhrase(
  String text,
  RegExpMatch m,
  bool saysNo,
  bool Function(String) isNo,
) {
  final before = text.substring(0, m.start);
  final after = text.substring(m.end);
  final next = _segmentBreak.firstMatch(after);
  final rest = after.substring(0, next?.start ?? after.length);
  final endsHere = rest.trim().isEmpty;
  if (saysNo && !endsHere && !_ownRefusal.hasMatch(rest)) return false;
  final nextWord = _wordRe.firstMatch(rest)?.group(0);
  if (nextWord != null && isNo(nextWord) && !_ownRefusal.hasMatch(rest)) {
    return false;
  }

  final breaks = _segmentBreak.allMatches(before);
  final segment = breaks.isEmpty ? before : before.substring(breaks.last.end);
  final saysNoBefore = _wordRe
      .allMatches(segment)
      .any((w) => isNo(w.group(0)!));
  if (!saysNoBefore) return true;
  final joiner = _joiner.firstMatch(segment);
  if (joiner == null || !endsHere) return false;
  final last = _wordRe
      .allMatches(segment.substring(0, joiner.start))
      .lastOrNull;
  return last != null && !isNo(last.group(0)!);
}

/// [text] with [stands] in place of the phrase and of the words that led to
/// it ("med", "gärna", "och"). A lead that another wish shares stays with
/// that one: "gärna säkra kort och kyckling" is still "gärna kyckling".
String withoutPhrase(String text, RegExpMatch m, String stands) {
  final before = text.substring(0, m.start);
  final after = text.substring(m.end);
  if (stands.isNotEmpty) return '$before$stands$after';
  final lead = _lead.firstMatch(before)?.group(0);
  final and = _andNext.firstMatch(after);
  if (and != null && (lead != null || before.trim().isEmpty)) {
    return '$before${after.substring(and.end)}';
  }
  final kept = lead == null
      ? before
      : before.substring(0, before.length - lead.length);
  return '$kept $after';
}

final _spaces = RegExp(r'\s+');

String tidyWish(String text) =>
    text.replaceAll(_spaces, ' ').replaceAll(' ,', ',').trim();
