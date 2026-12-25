/// How much of a recipe to make when it names no portions.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';
import 'package:butlery/utils/text/text_formatting.dart';

enum BatchSize {
  half(0.5),
  one(1),
  two(2),
  three(3),
  four(4);

  const BatchSize(this.factor);

  final double factor;

  BatchSize? get smaller => index == 0 ? null : values[index - 1];
  BatchSize? get larger =>
      index == values.length - 1 ? null : values[index + 1];
}

const _amount = QuantityParser.amountPattern;

// Grouped thousands ("1 000") are refused, since scaling the first group
// alone would give a wrong number.
final _leadingAmount = RegExp(
  r'^((?:ca\.?|cirka|c:a|ungefär)\s+)?'
  '($_amount)'
  r'(?:(\s*['
  '${QuantityParser.rangeDashes}'
  r']\s*|\s+(?:till|eller)\s+)'
  '($_amount))?'
  r'(?![\d/]|[.,]\d|\s\d)',
  caseSensitive: false,
);

// The size of a tin ("24 cm form", "20-24 cm", "20x30 cm"): two batches need
// a second tin, not a wider one.
final _tinSize = RegExp(
  r'^(?:[a-zåäö:.]+\s+)?[^a-zåäö]*(?:(?:till|eller)[^a-zåäö]*)?'
  r'(?:[cm]m\b|(?:centi|milli)meter|[x×]\s*\d)',
  caseSensitive: false,
);

final _singleWord = RegExp(r'^\s+([a-zåäöé]+)$', caseSensitive: false);

/// [yieldText] with its leading number or range multiplied by [factor], or
/// null when it does not begin with one.
String? scaledYield(String? yieldText, double factor) {
  final text = yieldText.orEmptyTrimmed();
  if (_tinSize.hasMatch(text)) return null;
  final match = _leadingAmount.firstMatch(text);
  if (match == null) return null;
  final from = QuantityParser.amountValue(match.group(2)!);
  final top = match.group(4);
  final to = top == null ? null : QuantityParser.amountValue(top);
  if (from == null || from <= 0 || (top != null && to == null)) return null;
  if (factor == 1) return text;

  String number(double value) => TextFormatting.toSwedishHalfFraction(value);
  var rest = text.substring(match.end);
  if (to == null && from == 1 && factor > 1) rest = _plural(rest);
  final range = to == null ? '' : '${match.group(3)}${number(to * factor)}';
  return '${match.group(1).orEmpty()}${number(from * factor)}$range$rest';
}

// Only a word whose plural is safe to form; the suffix rules guess wrong for
// others ("sats" would become "satsar").
String _plural(String rest) {
  final word = _singleWord.firstMatch(rest)?.group(1);
  if (word == null) return rest;
  final lower = word.toLowerCase();
  if (!lower.endsWith('a') &&
      !SwedishPluralization.irregularPlurals.containsKey(lower)) {
    return rest;
  }
  return rest.replaceFirst(word, SwedishPluralization.pluralize(word, 2));
}
