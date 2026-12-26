import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

const Map<String, double> _numberWords = {
  'en halv': 0.5,
  'ett halvt': 0.5,
  'halv': 0.5,
  'halvt': 0.5,
  'ett par': 2,
  'en': 1,
  'ett': 1,
  'två': 2,
  'tre': 3,
  'fyra': 4,
  'fem': 5,
  'sex': 6,
  'sju': 7,
  'åtta': 8,
  'nio': 9,
  'tio': 10,
};

const String _digits =
    r'(?:\d+\s+\d+/\d+|\d+\s*[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗]|\d+/\d+|\d{1,3}(?: \d{3})+|'
    r'\d+(?:[,.]\d+)?|[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗])';

/// Longer words first: alternation takes the first branch that matches.
/// "en aning" is a vague amount, not one of something.
final String _number =
    '(?:$_digits|(?!en aning)(?:${_numberWords.keys.join('|')})(?=\\s))';

const String _approximately = r'(?:(?:ca\.?|cirka|ungefär|ungef\.|ev\.?)\s+)?';

/// A line's opening: bullet, "ca", one amount or a range ("2-3", "2 till 3").
final RegExp _amountHead = RegExp(
  '^(\\s*(?:[-•*]\\s+)?$_approximately)'
  '(?:($_number)(?:(\\s*[-–]\\s*|\\s+till\\s+)$_approximately($_number))?)?',
  caseSensitive: false,
);

/// An amount in words that is not a number.
final RegExp _vagueAmount = RegExp(
  r'^\s*(?:lite|några|en aning)\s+',
  caseSensitive: false,
);

/// Units the shared list lacks that would otherwise be read as the name.
const Set<String> _packUnits = {'tetra', 'tetror'};

/// A unit, with what may stand around it: size word and pack size.
final RegExp _unitHead = RegExp(
  r'^\s*(?:\([^)]*\)\s*)?'
  r'(?:(?:stor|stort|stora|liten|litet|små|rågad|rågade|struken|strukna)'
  r'\s+)?([A-Za-zÅÄÖåäö]+)\.?(?:\s*\([^)]*\))?(?=\s)',
);

/// [rawLine] with its ingredient swapped for [swap]: the amount and unit stay,
/// and the amount is multiplied by the swap's ratio. A note after a comma
/// ("smör, rumsvarmt") stays too.
///
/// Null when the line is not "amount, unit, name": rewriting it could lose
/// the amount, so no swap is offered for it. Null too for a counted line
/// ("4 kycklingfiléer") and a substitute not counted in pieces.
String? swappedIngredientLine(String rawLine, IngredientSubstitution swap) {
  final parts = _partsOf(rawLine);
  if (parts == null || (parts.unitless && !swap.counted)) return null;
  final amount = parts.amount;
  final first = amount[2];

  var head = parts.head;
  if (first != null && swap.ratio != 1 && swap.ratio > 0) {
    final high = amount[4];
    final scaled = [
      amount[1]!,
      _formatAmount(_readAmount(first) * swap.ratio),
      if (high != null) ...[
        amount[3]!,
        _formatAmount(_readAmount(high) * swap.ratio),
      ],
    ].join();
    head = head.replaceRange(0, amount.end, scaled);
  }
  return '${head.isEmpty ? '' : '$head '}${swap.name}${parts.note}';
}

/// A counted line in grams ("4 kycklingfiléer" as "500 g kycklingfiléer"),
/// for a substitute that is weighed; a range takes its larger amount. Null
/// when the line is not a number of pieces.
String? weighedIngredientLine(String rawLine, double gramsPerPiece) {
  final parts = _partsOf(rawLine);
  if (parts == null || !parts.unitless || gramsPerPiece <= 0) return null;
  final pieces = _readAmount(parts.amount[4] ?? parts.amount[2]!);
  final grams = _formatAmount(pieces * gramsPerPiece);
  return '${parts.amount[1]}$grams g ${parts.name}${parts.note}';
}

/// The one amount [line] states and its unit ("g", empty for pieces); null for
/// a range, an amount in words and a line without one.
({double amount, String unit})? amountOfLine(String line) {
  final parts = _partsOf(line);
  final first = parts?.amount[2];
  if (parts == null || first == null || parts.amount[4] != null) return null;
  final amount = _readAmount(first);
  return amount <= 0
      ? null
      : (
          amount: amount,
          unit: parts.head.substring(parts.amount.end).trim().toLowerCase(),
        );
}

/// Whether [line] is a number of pieces ("4 kycklingfiléer").
bool isCountedLine(String line) => _partsOf(line)?.unitless ?? false;

/// The food [line] names, as written: without its amount, its unit and a note
/// after a comma. Null when the amount cannot be told from the name.
String? foodNameOfLine(String line) => _partsOf(line)?.name;

/// [rawLine] as amount and unit, name and note; null when part of the amount
/// is still in the name. `unitless` is a counted line ("4 kycklingfiléer").
({RegExpMatch amount, String head, String name, String note, bool unitless})?
_partsOf(String rawLine) {
  final amount = _amountHead.firstMatch(rawLine)!;
  var end = amount.end;
  final first = amount[2];
  if (first == null) {
    end += _vagueAmount.firstMatch(rawLine.substring(end))?.end ?? 0;
  }
  final unit = _unitHead.firstMatch(rawLine.substring(end));
  final word = unit?[1]!.toLowerCase();
  final hasUnit =
      unit != null &&
      (UnitDefinitions.standaloneUnits.contains(word) ||
          _packUnits.contains(word));
  if (hasUnit) end += unit.end;

  final rest = rawLine.substring(end).trimLeft();
  // Not the comma of a decimal ("mjölk 1,5 %").
  final comma = rest.indexOf(RegExp(r',(?!\d)'));
  final name = comma < 0 ? rest : rest.substring(0, comma);
  final note = comma < 0 ? '' : rest.substring(comma);
  // A digit or one of these left over means part of the amount is still in the
  // name ("saften av 1 citron", "1 dl/100 g ost", "vispgrädde 2 dl").
  final outsideParens = name.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
  if (outsideParens.isEmpty ||
      RegExp(r'[\d½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗]').hasMatch(outsideParens) ||
      RegExp(r'^(?:[-–/+&]|till\s|à\s|och\s)').hasMatch(outsideParens)) {
    return null;
  }
  return (
    amount: amount,
    head: rawLine.substring(0, end).trimRight(),
    name: name.trim(),
    note: note,
    unitless: first != null && !hasUnit,
  );
}

double _readAmount(String text) {
  final word = _numberWords[text.toLowerCase()];
  if (word != null) return word;
  final mixed = RegExp(r'^(\d+)\s+(\d+)/(\d+)$').firstMatch(text);
  if (mixed != null) {
    return int.parse(mixed[1]!) + int.parse(mixed[2]!) / int.parse(mixed[3]!);
  }
  final fraction = RegExp(r'^(\d+)/(\d+)$').firstMatch(text);
  if (fraction != null) {
    return int.parse(fraction[1]!) / int.parse(fraction[2]!);
  }
  return QuantityParser.parse(text.replaceAll(' ', ''));
}

/// Halves and quarters as fractions, everything else with a decimal comma.
String _formatAmount(double value) {
  final quarters = value * 4;
  if (value > 0 && (quarters - quarters.round()).abs() < 0.004) {
    return TextFormatting.toSwedishHalfFraction(quarters.round() / 4);
  }
  if (value >= 10) return value.round().toString();
  final text = value.toStringAsFixed(value < 0.95 ? 2 : 1);
  return text.replaceFirst(RegExp(r'\.?0+$'), '').replaceFirst('.', ',');
}

/// A swap is written to the recipe, so it is offered only on a recipe this
/// account can save. [userId] null means the account is not known here; the
/// service still refuses the write then.
bool canSaveSwap(Recipe recipe, String? userId) {
  if (!recipe.isPersonal) return false;
  final owner = recipe.core.createdBy;
  return userId == null || owner == null || owner.isEmpty || owner == userId;
}
