import 'package:butlery/core/utils/logger.dart';

/// Utility for parsing quantities including Swedish fractions and ASCII fractions.
class QuantityParser {
  QuantityParser._();

  /// The dashes a range is written with, for a RegExp character class.
  static const rangeDashes = r'\-–—‒';

  static const rangeSeparator =
      r'(?:\s+(?:to|till)\s+|\s*['
      '$rangeDashes'
      r']\s*)';

  static final _thousands = RegExp(r'^[1-9]\d{0,2}(?:,\d{3})+$');
  static String _decimal(String text) => _thousands.hasMatch(text)
      ? text.replaceAll(',', '')
      : text.replaceAll(',', '.');

  // A hyphen joins the whole number to a proper fraction in US recipes.
  static final _mixedFraction = RegExp(r'^(\d+)-(\d+)/(\d+)(?=\s|$)');
  static String normalizeMixedFraction(String text) =>
      text.replaceFirstMapped(_mixedFraction, (m) {
        final n = int.tryParse(m[2]!);
        final d = int.tryParse(m[3]!);
        if (n == null || d == null || n >= d) return m[0]!;
        return '${m[1]} ${m[2]}/${m[3]}';
      });

  static const _glyphClass = '[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚⅐⅑⅒]';

  /// One amount as written: "2", "1,5", "1/2", "1 1/2", "½", "2 ½".
  static const amountPattern =
      r'(?:\d+\s+\d+/\d+|\d+/\d+|\d+\s*'
      '$_glyphClass|$_glyphClass|'
      r'\d+(?:[,.]\d+)?)';

  static final _amountOrRange = RegExp(
    r'^\s*(?:(?:ca|ev)\.?\s+)?'
    '($amountPattern)'
    '(?:$rangeSeparator'
    r'(?:(?:ca|ev)\.?\s+)?'
    '($amountPattern))?'
    r'\s*$',
    caseSensitive: false,
  );

  /// The value of one [amountPattern] match, or null when it names no number
  /// ("1/0"). Unlike [parse] it never answers 1 for what it cannot read.
  static double? amountValue(String text) {
    final amount = text.trim();
    final value =
        parseAsciiFraction(amount) ??
        (amount.contains('/')
            ? null
            : RegExp(_glyphClass).hasMatch(amount)
            ? parse(amount)
            : double.tryParse(_decimal(amount)));
    return value != null && value.isFinite ? value : null;
  }

  /// The low and high end of an amount or range ("1/2-1"), the same number
  /// twice for a single amount, null when [text] is anything else.
  static ({double low, double high})? readAmountRange(String text) {
    final match = _amountOrRange.firstMatch(
      normalizeMixedFraction(text.trim()),
    );
    if (match == null) return null;
    final low = amountValue(match.group(1)!);
    final second = match.group(2);
    final high = second == null ? low : amountValue(second);
    if (low == null || high == null || high < low) return null;
    return (low: low, high: high);
  }

  /// Cooking, nutrition and scaling use the midpoint. Shopping reads the
  /// original range separately so it can buy enough for either endpoint.
  static double? midpoint(String text) {
    final range = readAmountRange(text);
    return range == null ? null : range.low + (range.high - range.low) / 2;
  }

  /// Parses ASCII fractions like "1/2", "3/4", "1 1/2" to decimal numbers.
  /// Returns null if input is not a valid ASCII fraction.
  ///
  /// **Supported Formats:**
  /// - Simple fractions: "1/2" → 0.5, "3/4" → 0.75
  /// - Mixed fractions: "1 1/2" → 1.5, "2 1/4" → 2.25
  ///
  /// Guards against division by zero and invalid formats.
  static double? parseAsciiFraction(String text) {
    final trimmed = normalizeMixedFraction(text.trim());

    // Handle mixed fractions: "1 1/2" → 1.5
    final mixedPattern = RegExp(r'^(\d+)\s+(\d+)/(\d+)$');
    final mixedMatch = mixedPattern.firstMatch(trimmed);

    if (mixedMatch != null) {
      // tryParse (not parse) guards against pathologically long digit runs
      // that overflow a 64-bit int and would otherwise throw FormatException.
      final whole = int.tryParse(mixedMatch.group(1)!);
      final numerator = int.tryParse(mixedMatch.group(2)!);
      final denominator = int.tryParse(mixedMatch.group(3)!);

      if (whole == null ||
          numerator == null ||
          denominator == null ||
          denominator == 0) {
        return null;
      }
      return whole + (numerator / denominator);
    }

    // Handle simple fractions: "1/2" → 0.5
    final simplePattern = RegExp(r'^(\d+)/(\d+)$');
    final simpleMatch = simplePattern.firstMatch(trimmed);

    if (simpleMatch != null) {
      final numerator = int.tryParse(simpleMatch.group(1)!);
      final denominator = int.tryParse(simpleMatch.group(2)!);

      if (numerator == null || denominator == null || denominator == 0) {
        return null;
      }
      return numerator / denominator;
    }

    return null;
  }

  /// Parses Swedish quantity strings with Unicode fraction and decimal support.
  ///
  /// **Supported Formats:**
  /// - Unicode fractions: "½" → 0.5, "¼" → 0.25, "¾" → 0.75
  /// - Mixed fractions: "2 ½" → 2.5, "1 ¼" → 1.25
  /// - Decimal numbers: "2,5" → 2.5, "3.14" → 3.14
  /// - Whole numbers: "400" → 400.0
  ///
  /// Unicode fraction map covering all common vulgar-fraction characters.
  /// BUT-804 HIGH-AI7: extended with ⅙ ⅚ ⅐ ⅑ ⅒ ⅘ — the previously-missing
  /// entries from the Unicode "Number Forms" block (U+2150–U+215E).
  /// Without these, ingredient lines like "⅙ tsk salt" parsed as 1.0
  /// (the parse() fallback) instead of 0.1667.
  static const _unicodeFractions = {
    '½': 0.5,
    '¼': 0.25,
    '¾': 0.75,
    '⅓': 1 / 3,
    '⅔': 2 / 3,
    '⅛': 0.125,
    '⅜': 0.375,
    '⅝': 0.625,
    '⅞': 0.875,
    '⅕': 0.2,
    '⅖': 0.4,
    '⅗': 0.6,
    '⅘': 0.8,
    '⅙': 1 / 6,
    '⅚': 5 / 6,
    '⅐': 1 / 7,
    '⅑': 1 / 9,
    '⅒': 0.1,
  };

  static final _asciiFractionPattern = RegExp(r'^\d+/\d+$|^\d+\s+\d+/\d+$');

  /// Whether the token looks like a fraction (Unicode or ASCII).
  static bool isFraction(String token) {
    if (_unicodeFractions.containsKey(token)) return true;
    if (_asciiFractionPattern.hasMatch(token)) return true;
    // Mixed unicode: "2 ½"
    for (final key in _unicodeFractions.keys) {
      if (token.contains(key)) return true;
    }
    return false;
  }

  /// Returns 1.0 for invalid input.
  static double parse(String qtyString) {
    final trimmed = qtyString.trim();
    final fraction = parseAsciiFraction(trimmed);
    if (fraction != null) return fraction;

    // Handle standalone Unicode fractions and "N fraction" mixed formats
    for (final entry in _unicodeFractions.entries) {
      if (trimmed == entry.key) return entry.value;
      if (trimmed.contains(entry.key)) {
        final parts = trimmed.split(entry.key);
        if (parts.length == 2) {
          final whole =
              double.tryParse(parts[0].trim().replaceAll(',', '.')) ?? 0;
          // BUT-1943: this branch has its OWN parse and its own return, so a
          // finiteness check on the standard path below never reaches it.
          // `Infinity + ¼` is `Infinity`, which travels to
          // `UnifiedShoppingItem.amount` and reopens the edit dialog with the
          // word "Infinity" in the amount field — not a number, and
          // `parseSwedishDecimal` refuses to read it back.
          if (!whole.isFinite) return _invalidQuantityFallback(qtyString);
          return whole + entry.value;
        }
      }
    }

    // Standard parsing with comma → period for Swedish decimal format
    final normalized = _decimal(trimmed);
    final parsed = double.tryParse(normalized);

    if (parsed == null) {
      // Only warn when input contains digits (likely a real parsing issue);
      // non-digit input is expected when text flows through the parser
      if (RegExp(r'\d').hasMatch(qtyString)) {
        AppLogger.warning(
          'Could not parse quantity "$qtyString", defaulting to 1.0',
          'QuantityParser',
        );
      } else {
        AppLogger.debug(
          'Non-numeric input "$qtyString", defaulting to 1.0',
          'QuantityParser',
        );
      }
      return 1.0;
    }

    // BUT-959: clamp negative values to the same default as an unparseable
    // input. LLM extraction occasionally hallucinates "-2 dl flour" — a
    // negative quantity has no kitchen semantics and would scale into more
    // nonsense (negative grams after unit conversion). Defaulting to 1.0
    // matches the existing invalid-input contract.
    if (parsed < 0) {
      AppLogger.warning(
        'Negative quantity "$qtyString" coerced to 1.0',
        'QuantityParser',
      );
      return 1.0;
    }

    // BUT-1943: `double.tryParse` answers `Infinity` from 309 nines and is
    // still finite at 308 — measured. `parsed < 0` above does not catch
    // `+Infinity`, and nothing downstream does either: the value travels
    // through `IngredientProcessor` into shopping-list generation and back into
    // `formatSwedishDecimal`, which renders it as the word "Infinity". The
    // amount field then cannot be edited out of that state without retyping the
    // whole field. The bound BUT-1912 put on the FIELD does not reach this
    // path, which is fed by imported and OCR-read recipe rows.
    //
    // It shares the invalid-input fallback rather than getting a signal of its
    // own: `parse` returns 1.0 for unparseable input by its own contract, and a
    // second channel would need every one of this method's callers to handle
    // it. That a silent 1.0 is itself a quiet wrong answer is true of the
    // negative and unparseable cases already — it is the contract, not a new
    // concession.
    if (!parsed.isFinite) return _invalidQuantityFallback(qtyString);

    return parsed;
  }

  /// The 1.0 that [parse] returns for input it will not use, with a warning
  /// so the coercion is not silent.
  ///
  /// `AppLogger.warning` writes to the dev console and nothing else — it
  /// reaches neither Crashlytics nor any analytics aggregate, so this line
  /// cannot raise an alert and nobody would notice a run of them. Say what it
  /// does; a sentence promising observability is a promise no channel keeps.
  static double _invalidQuantityFallback(String qtyString) {
    AppLogger.warning(
      'Non-finite quantity "$qtyString" coerced to 1.0',
      'QuantityParser',
    );
    return 1.0;
  }

  /// The same 1.0, for a quantity ARITHMETIC result rather than parsed input
  /// (BUT-2067).
  ///
  /// [parse] bounds what enters the pipeline; nothing bounded what the
  /// pipeline then computed. A portion scale is a PRODUCT and two near-maximal
  /// doubles multiply to `Infinity`, which reaches `UnifiedShoppingItem.amount`,
  /// prints as the word "Infinity" through `formatSwedishDecimal`, and then
  /// cannot be read back by `parseSwedishDecimal` — so the user cannot edit
  /// their way out of the field without retyping it.
  ///
  /// Check the RESULT, never the inputs: both operands can be finite and the
  /// result not be. [source] labels the call site, so a warning says where the
  /// coercion happened.
  static double finiteQuantityOr1(double value, String source) {
    if (value.isFinite) return value;
    AppLogger.warning(
      'Non-finite quantity from $source coerced to 1.0',
      'QuantityParser',
    );
    return 1.0;
  }
}
