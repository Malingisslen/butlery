/// Swedish ingredient parsing system with comprehensive format support.
/// Supports traditional Swedish measurements, ASCII/Unicode fractions, compound ingredients, and scaling.

import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/utils/text/unit_converter.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';
import 'package:butlery/utils/text/unit_definitions.dart';
import 'package:butlery/utils/text/quantity_parser.dart';

/// Central ingredient parsing engine for Swedish cooking formats.
class IngredientParser {
  IngredientParser._();

  /// Regex for Swedish fraction and decimal format parsing.
  ///
  /// The mixed form ("1 ½") is tried before the bare number: alternation takes
  /// the first branch that matches, and "1" alone would leave "½" in the name.
  static final RegExp quantityRegex = RegExp(
    r'^(\d+\s*[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗]|\d+(?:[,\.]\d+)?|[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗])([A-Za-zÅÄÖåäö]+)?\s*(.+)$',
  );

  /// Comprehensive measurement unit set (delegates to UnitDefinitions).
  static Set<String> get standaloneUnits => UnitDefinitions.standaloneUnits;

  /// Spoken amounts, as dictation transcribes them ("tre deciliter mjölk").
  static const Map<String, int> _wholeNumberWords = {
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
    'elva': 11,
    'tolv': 12,
  };

  /// Longer phrases first: alternation takes the first branch that matches.
  static final Map<String, String> _numberWords = {
    'en halv': '0,5',
    'ett halvt': '0,5',
    'ett par': '2',
    'halva': '0,5',
    'halvt': '0,5',
    'halv': '0,5',
    for (final e in _wholeNumberWords.entries) e.key: '${e.value}',
  };

  /// Only the line's FIRST word is read as an amount, and only when a word
  /// follows it, so "en" inside a name ("gul lök en stor") stays text. Dart's
  /// `\b` is ASCII-only, hence the explicit whitespace lookahead. A line that
  /// is nothing but "en halv" or "ett par" has no amount to read.
  static final RegExp _leadingNumberWordRe = RegExp(
    '^(${_numberWords.keys.join('|')})'
    r'(?!\s+(?:halvt?|par)$)(?=\s+[^\d\s])',
    caseSensitive: false,
    unicode: true,
  );

  /// Spoken halves, read before [_leadingNumberWordRe] claims their "en".
  static final RegExp _andAHalfRe = RegExp(
    '^(?:halvannan|(\\d+|${_wholeNumberWords.keys.join('|')}) och en halv)'
    r'(?=\s+[^\d\s])',
    caseSensitive: false,
    unicode: true,
  );

  static String _spokenAmountToNumerals(String text) {
    final half = _andAHalfRe.firstMatch(text);
    if (half != null) {
      final base = half[1]?.toLowerCase();
      final whole = base == null
          ? 1
          : int.tryParse(base) ?? _wholeNumberWords[base]!;
      return '$whole,5${text.substring(half.end)}';
    }
    return text.replaceFirstMapped(
      _leadingNumberWordRe,
      (m) => _numberWords[m[1]!.toLowerCase()]!,
    );
  }

  /// Tidies spaces and units and writes a leading number word as a numeral.
  static String _normalizeWhitespace(String text) {
    return _spokenAmountToNumerals(
      UnitDefinitions.withMetric(text.trim()).replaceAll(RegExp(r'\s+'), ' '),
    ).replaceAllMapped(
      RegExp(r'(\d)([a-zåäöA-ZÅÄÖ])'),
      (m) => '${m[1]} ${m[2]}',
    );
  }

  /// Parses Swedish quantity strings (delegates to QuantityParser).
  static double parseQuantity(String qtyString) =>
      QuantityParser.parse(qtyString);

  static final RegExp _writtenAmountRe = RegExp(r'[\d½¼¾⅓⅔⅛⅜⅝⅞]');

  /// A "1" of its own, not in "12", "1/2", "1,5", "1%", "1°" or "1-minuts".
  static final RegExp _statedOneRe = RegExp(
    r'(?<![\d,./])1(?![\d,./]|\s*[%°]|-[A-Za-zÅÄÖåäö])',
  );
  static final RegExp _spokenOneRe = RegExp(
    r'^(en|ett)\s',
    caseSensitive: false,
  );

  /// The amount [line] states, shown as "2" rather than "2.0"; null when it
  /// names none, since [parseIngredient]'s 1 is not something the recipe said.
  static String? statedQuantity(String line, double quantity) {
    if (quantity <= 0) return null;
    final trimmed = line.trim();
    if (quantity == 1 &&
        !_statedOneRe.hasMatch(trimmed) &&
        !_spokenOneRe.hasMatch(trimmed)) {
      return null;
    }
    return quantity % 1 == 0
        ? quantity.toInt().toString()
        : quantity.toString();
  }

  static const String _amount = r'(?:\d+(?:[,.]\d+)?(?:/\d+)?|[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗])';

  static const String _mixed = QuantityParser.amountPattern;
  static const String _dash = '[${QuantityParser.rangeDashes}]';

  static final RegExp _approximatelyRe = RegExp(
    '^(?:ca\\.?|cirka|ungefär|ungef\\.|ev\\.?|about|approximately)\\s+(?=$_amount)',
    caseSensitive: false,
  );

  /// Use the midpoint for cooking. The original amount is still available
  /// to display and shopping through [writtenAmount].
  static final RegExp _rangeRe = RegExp(
    '^$_mixed${QuantityParser.rangeSeparator}'
    r'(?:(?:ca|ev)\.?\s+)?'
    '$_mixed'
    r'(?=\s|$)',
    caseSensitive: false,
  );

  static final RegExp _writtenAmountPrefixRe = RegExp(
    '^(?:(?:ca\\.?|cirka|ungefär|ungef\\.|ev\\.?|about|approximately)\\s+)?$_mixed'
    '(?:${QuantityParser.rangeSeparator}(?:(?:ca|ev)\\.?\\s+)?$_mixed)?(?=\\s)',
    caseSensitive: false,
  );

  /// The leading amount as written ("ca 2", "2-3") when it says more than
  /// [parseIngredient]'s number, so a display can keep it.
  static String? writtenAmount(String line) {
    final text = _writtenAmountPrefixRe
        .firstMatch(_normalizeWhitespace(line))
        ?.group(0);
    if (text == null ||
        !RegExp(
          r'^\p{L}|\s(?:to|till)\s|'
          '$_dash',
          unicode: true,
          caseSensitive: false,
        ).hasMatch(text)) {
      return null;
    }
    return text;
  }

  static String _leadingAmountOnly(String ingredient) =>
      QuantityParser.normalizeMixedFraction(
        ingredient.replaceFirst(_approximatelyRe, ''),
      ).replaceFirstMapped(_rangeRe, (match) {
        final mid = QuantityParser.midpoint(match[0]!);
        return mid?.toString() ?? match[0]!;
      });

  static final RegExp _startsWithAmountRe = RegExp('^$_amount(?:\\s|\$)');
  static final RegExp _wordAfterHyphenRe = RegExp(r'^[-–][A-Za-zÅÄÖåäö]');
  static final RegExp _amountOnlyRe = RegExp(
    '^$_amount(?: $_amount)?(?: [a-zåäö]+)?\$',
    caseSensitive: false,
  );

  /// Words from a comma or a parenthesis on describe the ingredient.
  static int _headEnd(List<String> words) {
    for (var k = 0; k < words.length; k++) {
      final w = words[k];
      if (w == ',' || w.startsWith('(')) return k;
      if (w.endsWith(',')) return k + 1;
    }
    return words.length;
  }

  /// Nothing, an amount (with a size: "1 stort knippe"), or one word such
  /// as "några" in "några droppar".
  static bool _canPrecedeUnit(String before) =>
      before.isEmpty || !before.contains(' ') || _amountOnlyRe.hasMatch(before);

  static double _amountBeforeUnit(String text) =>
      QuantityParser.midpoint(text) ?? parseQuantity(text);

  /// Parses an ingredient string into structured components.
  static RegexParseResult parseIngredient(String rawIngredient) {
    if (rawIngredient.isEmpty) {
      return const RegexParseResult(quantity: 1.0, unit: '', name: '');
    }

    final ingredient = _leadingAmountOnly(_normalizeWhitespace(rawIngredient));
    if (ingredient.isEmpty) {
      return const RegexParseResult(quantity: 1.0, unit: '', name: '');
    }

    final words = ingredient.split(RegExp(r'\s+'));

    // Step 1: Try ASCII fractions first
    if (words.length >= 3) {
      final possibleMixed = '${words[0]} ${words[1]}';
      final asciiQty = QuantityParser.parseAsciiFraction(possibleMixed);

      if (asciiQty != null) {
        final remainingWords = words.skip(2).toList();
        if (remainingWords.isNotEmpty &&
            UnitDefinitions.isKnownUnit(remainingWords[0])) {
          return RegexParseResult(
            quantity: asciiQty,
            unit: remainingWords[0].toLowerCase(),
            name: remainingWords.skip(1).join(' ').toLowerCase(),
          );
        } else {
          return RegexParseResult(
            quantity: asciiQty,
            unit: '',
            name: remainingWords.join(' ').toLowerCase(),
          );
        }
      }
    }

    if (words.isNotEmpty) {
      final asciiQty = QuantityParser.parseAsciiFraction(words[0]);
      if (asciiQty != null) {
        final remainingWords = words.skip(1).toList();
        if (remainingWords.isNotEmpty &&
            UnitDefinitions.isKnownUnit(remainingWords[0])) {
          return RegexParseResult(
            quantity: asciiQty,
            unit: remainingWords[0].toLowerCase(),
            name: remainingWords.skip(1).join(' ').toLowerCase(),
          );
        } else {
          return RegexParseResult(
            quantity: asciiQty,
            unit: '',
            name: remainingWords.join(' ').toLowerCase(),
          );
        }
      }
    }

    // Step 2: Unit-first detection
    final lowerWords = ingredient.toLowerCase().split(RegExp(r'\s+'));
    final headEnd = _headEnd(words);
    for (int i = 0; i < lowerWords.length; i++) {
      if (UnitDefinitions.isKnownUnit(lowerWords[i])) {
        final beforeUnit = words.take(i);
        final afterUnit = words.skip(i + 1);

        // "creme fraiche naturell, 2 dl": the amount closes the line, as on
        // Instagram, so the words before it are the name. Never fire on a
        // cutting phrase like "cut into 4 slices" or "skuren i 4 skivor".
        if (afterUnit.isEmpty &&
            i >= 2 &&
            !_startsWithAmountRe.hasMatch(ingredient) &&
            !const {
              'into',
              'in',
              'i',
              'to',
              'of',
            }.contains(lowerWords[i - 2])) {
          final amount = words[i - 1];
          if (_writtenAmountRe.hasMatch(amount[0])) {
            final name = words
                .take(i - 1)
                .join(' ')
                .replaceFirst(RegExp(r'\s*[,:]$'), '');
            return RegexParseResult(
              quantity: _amountBeforeUnit(amount),
              unit: lowerWords[i],
              name: name.toLowerCase(),
            );
          }
        }

        // "2 avokador, i bitar", "7 gula lökar (ca 900 g)", "rödlök i
        // skivor": a unit that does not follow the amount describes the
        // ingredient, and is not what it is measured in.
        // Also keep the spice "2 whole cloves" intact when "clove(s)" ends
        // the line without naming garlic.
        if (i >= headEnd || !_canPrecedeUnit(beforeUnit.join(' '))) continue;
        if (afterUnit.isEmpty &&
            (lowerWords[i] == 'clove' || lowerWords[i] == 'cloves') &&
            !beforeUnit.any((w) => w.toLowerCase() == 'garlic')) {
          continue;
        }

        // "6 tunna skivor rökt lax": the size word belongs to the name.
        final amountWords = beforeUnit.toList();
        final size =
            amountWords.length > 1 &&
                !_startsWithAmountRe.hasMatch(amountWords.last)
            ? amountWords.removeLast()
            : null;
        final quantity = amountWords.isEmpty
            ? 1.0
            : _amountBeforeUnit(amountWords.join(' '));

        return RegexParseResult(
          quantity: quantity,
          unit: lowerWords[i],
          name: [?size, ...afterUnit].join(' ').toLowerCase(),
        );
      }
    }

    // Step 3: Regex fallback for attached units
    final match = quantityRegex.firstMatch(ingredient);
    // "5-minuterssill": the digit starts the word.
    if (match != null && !_wordAfterHyphenRe.hasMatch(match.group(3)!)) {
      final qtyString = match.group(1)!;
      final attachedUnit = match.group(2);
      final rest = match.group(3)!.trim();
      final quantity = parseQuantity(qtyString);

      if (attachedUnit != null && attachedUnit.isNotEmpty) {
        return RegexParseResult(
          quantity: quantity,
          unit: attachedUnit.toLowerCase(),
          name: rest.toLowerCase(),
        );
      } else {
        final tokens = rest.split(RegExp(r'\s+'));
        if (tokens.isNotEmpty && UnitDefinitions.isKnownUnit(tokens[0])) {
          final unitName = rest.substring(tokens[0].length).trim();
          return RegexParseResult(
            quantity: quantity,
            unit: tokens[0].toLowerCase(),
            name: unitName.toLowerCase(),
          );
        } else {
          return RegexParseResult(
            quantity: quantity,
            unit: '',
            name: rest.toLowerCase(),
          );
        }
      }
    }

    // Step 4: Check if ingredient starts with a unit
    final tokens = ingredient.split(RegExp(r'\s+'));
    if (tokens.isNotEmpty && UnitDefinitions.isKnownUnit(tokens[0])) {
      return RegexParseResult(
        quantity: 1.0,
        unit: tokens[0].toLowerCase(),
        name: ingredient.substring(tokens[0].length).trim().toLowerCase(),
      );
    }

    return RegexParseResult(
      quantity: 1.0,
      unit: '',
      name: ingredient.toLowerCase(),
    );
  }

  /// Cost guard (BUT-1576): a real recipe line never legitimately chains more
  /// than a handful of "och"-separated ingredients. Capping the split bounds
  /// the worst case — without it a pathological "a och b och c och …" line
  /// fans out into an unbounded Firestore read amplifier downstream (each part
  /// walks the full lookup ladder in IngredientLookupService.lookupFromRaw).
  static const int maxCompoundParts = 8;

  /// Parses compound ingredients containing "och" (and) into separate items.
  static List<RegexParseResult> parseCompoundIngredient(String rawIngredient) {
    if (rawIngredient.isEmpty) {
      return const [RegexParseResult(quantity: 1.0, unit: '', name: '')];
    }

    final normalized = _normalizeWhitespace(rawIngredient);
    if (normalized.isEmpty) {
      return const [RegexParseResult(quantity: 1.0, unit: '', name: '')];
    }

    final ingredient = normalized.toLowerCase();
    if (!ingredient.contains(' och ')) {
      return [parseIngredient(rawIngredient)];
    }

    final allParts = ingredient.split(RegExp(r'\s+och\s+'));
    // BUT-1576: cap the fan-out at the split site (drop parts beyond the cap).
    final parts = allParts.length > maxCompoundParts
        ? allParts.sublist(0, maxCompoundParts)
        : allParts;
    final first = parseIngredient(parts[0]);
    final results = <RegexParseResult>[first];

    for (int i = 1; i < parts.length; i++) {
      final part = parts[i].trim();
      final parsed = parseIngredient(part);

      // CRIT-11: Inherit quantity OR unit from first if this part has defaults
      // "2 dl mjölk och grädde" -> inherit both quantity and unit for "grädde"
      // "2 dl mjölk och 3 grädde" -> inherit just unit, keep quantity 3
      // "2 ägg och smör" -> inherit quantity for "smör"
      // Only inherit quantity if the part didn't start with an explicit number
      final hasExplicitQuantity =
          RegExp(r'^\d|^[½¼¾⅓⅔⅛⅜⅝⅞]').hasMatch(part) ||
          _leadingNumberWordRe.hasMatch(part);
      final inheritQuantity = !hasExplicitQuantity && parsed.quantity == 1.0;
      final inheritUnit = parsed.unit.isEmpty && first.unit.isNotEmpty;

      if (inheritQuantity || inheritUnit) {
        results.add(
          RegexParseResult(
            quantity: inheritQuantity ? first.quantity : parsed.quantity,
            unit: inheritUnit ? first.unit : parsed.unit,
            name: parsed.name,
          ),
        );
      } else {
        results.add(parsed);
      }
    }

    return results;
  }

  /// Scales and formats an ingredient with smart unit conversion.
  static String scaleAndFormatIngredient(
    String rawIngredient,
    double scaleFactor,
  ) {
    if (rawIngredient.trim().isEmpty || scaleFactor <= 0) {
      return rawIngredient;
    }

    final parsed = parseIngredient(rawIngredient);

    // Guard: if parsing returned the raw input as-is, don't scale
    // Compare lowercase since parseIngredient lowercases the name
    if (parsed.quantity == 1.0 &&
        parsed.unit.isEmpty &&
        parsed.name == rawIngredient.toLowerCase()) {
      return rawIngredient;
    }

    final scaledQuantity = parsed.quantity * scaleFactor;
    String finalUnit = parsed.unit;
    double finalQuantity = scaledQuantity;

    if (parsed.unit.isNotEmpty &&
        SmartUnitConverter.shouldConvert(scaledQuantity, parsed.unit)) {
      final converted = SmartUnitConverter.convertToReadableUnit(
        scaledQuantity,
        parsed.unit,
      );
      finalQuantity = converted.quantity;
      finalUnit = converted.unit;
    }

    final formattedQuantity = TextFormatting.toSwedishHalfFraction(
      finalQuantity,
    );

    if (finalUnit.isNotEmpty) {
      return '$formattedQuantity $finalUnit ${parsed.name}';
    } else {
      return SwedishPluralization.formatIngredient(parsed.name, scaledQuantity);
    }
  }
}

/// Structured representation of a regex-parsed ingredient.
///
/// Named distinctly from the canonical [ParsedIngredient] model to avoid
/// class name collisions when both are imported.
class RegexParseResult {
  final double quantity;
  final String unit;
  final String name;

  const RegexParseResult({
    required this.quantity,
    required this.unit,
    required this.name,
  });

  /// Generates a grouping key for ingredient consolidation.
  String get key => unit.isEmpty ? name : '$unit $name';

  @override
  String toString() {
    if (unit.isEmpty) return '$quantity $name';
    return '$quantity $unit $name';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RegexParseResult &&
        other.quantity == quantity &&
        other.unit == unit &&
        other.name == name;
  }

  @override
  int get hashCode => Object.hash(quantity, unit, name);
}
