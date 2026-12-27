/// How many dishes a piece of a wish asks for. Pure: no I/O.
library;

import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';

final _digitRangeRe = RegExp(r'^(\d+)\s*[-–]\s*(\d+)');
final _digitTillRe = RegExp(r'^(\d+)\s+till\s+(\d+)');
final _wordRangeRe = RegExp(r'^([a-zåäö]+)\s+till\s+([a-zåäö]+)');
final _digitRe = RegExp(r'^(\d+)');
final _wordRe = RegExp(r'^([a-zåäö]+)');
final _minutesRe = RegExp(r'^(?:minuter|minut|min)(?![a-zåäö])');

// The lexicon can be edited outside the app, so a value that is no number
// counts nothing rather than throwing.
int? _countIn(Map<String, String> map, String key) {
  final value = map[key];
  return value == null ? null : int.tryParse(value);
}

CountResult detectCount(String input, Lexicon lexicon) {
  final s = input.trim();

  final rangeMatch = _digitRangeRe.firstMatch(s) ?? _digitTillRe.firstMatch(s);
  if (rangeMatch != null) {
    final upper = readWishNumber(rangeMatch.group(2)!);
    if (upper == null || readWishNumber(rangeMatch.group(1)!) == null) {
      return CountResult.unreadable(s);
    }
    return CountResult(
      count: upper,
      remaining: s.substring(rangeMatch.end),
      label: '${rangeMatch.group(1)}–${rangeMatch.group(2)}',
    );
  }

  final wordRange = _wordRangeRe.firstMatch(s);
  if (wordRange != null) {
    final w2 = wordRange.group(2)!;
    final n2 = _countIn(lexicon.of(LexiconCategory.numbers), w2);
    if (n2 != null) {
      return CountResult(
        count: n2,
        remaining: s.substring(wordRange.end),
        label: '${wordRange.group(1)}–$w2',
      );
    }
  }

  final digitMatch = _digitRe.firstMatch(s);
  if (digitMatch != null) {
    // Don't consume numbers followed by nutritional units (kcal, kalorier)
    // or minutes: "20 min" is no twenty dishes.
    final afterDigit = s.substring(digitMatch.end).trimLeft();
    if (!afterDigit.startsWith('kcal') &&
        !afterDigit.startsWith('kalorier') &&
        !afterDigit.startsWith('cal ') &&
        !_minutesRe.hasMatch(afterDigit)) {
      final digits = readWishNumber(digitMatch.group(1)!);
      if (digits == null) return CountResult.unreadable(s);
      return CountResult(
        count: digits,
        remaining: s.substring(digitMatch.end),
        label: digitMatch.group(1),
      );
    }
  }

  final vague = lexicon.of(LexiconCategory.vagueQuantity);
  final vagueKeys = vague.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in vagueKeys) {
    final n = _countIn(vague, key);
    if (n != null && (s.startsWith('$key ') || s == key)) {
      return CountResult(
        count: n,
        remaining: s.substring(key.length),
        label: key,
      );
    }
  }

  final everyday = lexicon.of(LexiconCategory.everydayPhrases);
  final everydayKeys = everyday.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in everydayKeys) {
    final idx = s.indexOf(key);
    final n = _countIn(everyday, key);
    if (idx >= 0 && n != null) {
      final left = s.substring(0, idx);
      final right = s.substring(idx + key.length);
      return CountResult(
        count: n,
        remaining: '$left $right'.trim(),
        label: key,
      );
    }
  }

  final wordMatch = _wordRe.firstMatch(s);
  if (wordMatch != null) {
    final word = wordMatch.group(1)!;
    final n = _countIn(lexicon.of(LexiconCategory.numbers), word);
    if (n != null) {
      return CountResult(
        count: n,
        remaining: s.substring(wordMatch.end),
        label: word,
      );
    }
  }

  return CountResult(count: 1, remaining: s, label: null);
}

class CountResult {
  final int count;
  final String remaining;
  final String? label;

  /// The text starts with a number no menu can be about ("99999999999
  /// middagar"). The caller reports the text as not understood; reading it
  /// as one dish, or as the other end of a range, would be a guess.
  final bool isUnreadable;

  const CountResult({required this.count, required this.remaining, this.label})
    : isUnreadable = false;

  const CountResult.unreadable(this.remaining)
    : count = 0,
      label = null,
      isUnreadable = true;
}
