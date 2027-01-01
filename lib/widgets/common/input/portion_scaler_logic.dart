// lib/widgets/common/input/portion_scaler_logic.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/utils/text/unit_converter.dart';
import 'package:butlery/services/shopping/english_ingredient_names.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// Contains the business logic for portion scaling and unit conversion
class PortionScalerLogic {
  // statedQuantity reads "1,0" as no amount.
  static final _decimalOne = RegExp(r'(^|\s)1[.,]0+(?!\d)');

  static const Set<String> _americanUnits = {
    'cup',
    'cups',
    'oz',
    'fl oz',
    'floz',
    'tbsp',
    'tsp',
    'lb',
    'lbs',
    'pound',
    'pounds',
    'ounce',
    'ounces',
    'pint',
    'pints',
    'quart',
    'quarts',
    'gallon',
    'gallons',
    'tablespoon',
    'tablespoons',
    'teaspoon',
    'teaspoons',
  };

  /// Detects if any ingredient contains American units
  static bool detectAmericanUnits(List<String> ingredients) {
    for (final ingredient in ingredients) {
      final parsed = IngredientParser.parseIngredient(ingredient);

      if (_americanUnits.contains(parsed.unit.toLowerCase())) {
        return true;
      }

      // Fallback: simple string check
      final lowerIngredient = ingredient.toLowerCase();
      for (final unit in _americanUnits) {
        if (lowerIngredient.contains(' $unit ') ||
            lowerIngredient.startsWith('$unit ') ||
            lowerIngredient.endsWith(' $unit')) {
          return true;
        }
      }
    }
    return false;
  }

  /// Scales ingredients from original portions to new portions
  static List<String> scaleIngredients(
    List<String> originalIngredients,
    int originalPortions,
    int newPortions,
    bool convertToSwedish,
  ) {
    if (originalPortions == 0 || newPortions == originalPortions) {
      // Even if portions are same, run conversion if convertToSwedish is true
      if (convertToSwedish) {
        final scaledList = <String>[];
        for (final ingredient in originalIngredients) {
          final converted = _scaleIndividualIngredient(
            ingredient,
            1.0,
            convertToSwedish,
          ); // Scale factor 1.0
          scaledList.add(converted);
        }
        return scaledList;
      }

      return List.from(originalIngredients);
    }

    final scaleFactor = newPortions.toDouble() / originalPortions.toDouble();
    final scaledList = <String>[];

    for (final ingredient in originalIngredients) {
      final scaled = _scaleIndividualIngredient(
        ingredient,
        scaleFactor,
        convertToSwedish,
      );
      scaledList.add(scaled);
    }

    return scaledList;
  }

  /// BUT-444: structured-first scaling. [entries] come from
  /// `Recipe.structuredIngredients` — one entry per ingredient line, with
  /// raw-only fallbacks for legacy/manually-edited recipes. Structured
  /// entries scale via the persisted `amount` (no string re-parse); range
  /// lines use the written midpoint; everything else keeps the v1 string path.
  static List<String> scaleEntries(
    List<RecipeIngredient> entries,
    int originalPortions,
    int newPortions,
    bool convertToSwedish,
  ) {
    // Mirror scaleIngredients' same-portions semantics: unchanged unless
    // unit conversion is requested (then run the pipeline at factor 1.0).
    final noScale = originalPortions == 0 || newPortions == originalPortions;
    if (noScale && !convertToSwedish) {
      return [for (final e in entries) e.raw];
    }
    return scaleEntriesByFactor(
      entries,
      noScale ? 1.0 : newPortions.toDouble() / originalPortions.toDouble(),
      convertToSwedish,
    );
  }

  /// [scaleEntries] for a recipe without portions, which has a factor only.
  static List<String> scaleEntriesByFactor(
    List<RecipeIngredient> entries,
    double factor,
    bool convertToSwedish,
  ) {
    if (factor == 1.0 && !convertToSwedish) {
      return [for (final e in entries) e.raw];
    }
    return [for (final e in entries) _scaleEntry(e, factor, convertToSwedish)];
  }

  static String _scaleEntry(
    RecipeIngredient entry,
    double factor,
    bool convertToSwedish,
  ) {
    if (entry.raw.trim().isEmpty) return entry.raw;

    // Legacy records may contain just the lower end of a range.
    final ranged = _scaleRange(entry.raw, factor, convertToSwedish);
    if (ranged != null) return ranged;

    // A fraction line is scaled from its text: the stored name can be shorter
    // than the line ("eller vinäger" would be gone).
    if (entry.amount != null && !_leadingFraction.hasMatch(entry.raw)) {
      return _rebuildStructuredEntry(entry, factor, convertToSwedish);
    }
    return _scaleIndividualIngredient(entry.raw, factor, convertToSwedish);
  }

  static final _leadingFraction = RegExp(
    r'^\s*(?:(?:ca|ev)\.?\s+)?(?:\d+\s*)?(?:\d+/\d+|[½¼¾⅓⅔⅛⅜⅝⅞])',
    caseSensitive: false,
  );

  /// Scales a structured entry numerically and rebuilds the display line.
  /// Same unit-conversion pipeline as the string path, but the quantity
  /// comes from the persisted amount instead of re-parsing the line.
  static String _rebuildStructuredEntry(
    RecipeIngredient entry,
    double factor,
    bool convertToSwedish,
  ) {
    final converted = _convertUnits(
      entry.amount!.toDouble() * factor,
      entry.unit.orEmpty(),
      convertToSwedish,
    );

    final note = (entry.note != null && entry.note!.isNotEmpty)
        ? ', ${entry.note}'
        : '';
    if (converted.unit.isNotEmpty) {
      final formatted = TextFormatting.toSwedishHalfFraction(
        converted.quantity,
      );
      return '$formatted ${converted.unit} ${entry.name}$note';
    }
    return '${_formatCountedIngredient(entry.name, converted.quantity)}$note';
  }

  /// Shared two-pass unit conversion: optional American→Swedish, then the
  /// readability promotion (e.g. 12 msk → 1,8 dl). Both scaling paths call
  /// this — unit/conversion fixes land in one place.
  static ({double quantity, String unit}) _convertUnits(
    double quantity,
    String unit,
    bool convertToSwedish,
  ) {
    var q = quantity;
    var u = unit;
    if (convertToSwedish &&
        u.isNotEmpty &&
        _americanUnits.contains(u.toLowerCase())) {
      final c = SmartUnitConverter.convertToReadableUnit(q, u);
      q = c.quantity;
      u = c.unit;
    }
    if (u.isNotEmpty &&
        SmartUnitConverter.shouldConvert(
          q,
          u,
          convertToSwedish: convertToSwedish,
        )) {
      final c = SmartUnitConverter.convertToReadableUnit(q, u);
      q = c.quantity;
      u = c.unit;
    }
    return (quantity: q, unit: u);
  }

  // Scale from the original amount so legacy stored values cannot erase
  // a range. Keep the rest of the line, including notes, in its own words.
  static final _leadingRange = RegExp(
    r'^\s*((?:ca\.?|cirka|ungefär|ungef\.|ev\.?)\s+)?'
    '(${QuantityParser.amountPattern}${QuantityParser.rangeSeparator}'
    r'(?:(?:ca|ev)\.?\s+)?'
    '${QuantityParser.amountPattern})'
    r'(?=\s|[a-zåäö]|$)(.*)$',
    caseSensitive: false,
  );

  static String? _scaleRange(
    String line,
    double factor,
    bool convertToSwedish,
  ) {
    final match = _leadingRange.firstMatch(line);
    if (match == null) return null;
    final mid = QuantityParser.midpoint(match[2]!);
    if (mid == null) return null;
    final rest = match[3].orEmpty();
    final unit = rest.trimLeft().split(RegExp(r'\s+')).first;
    final asSwedish =
        convertToSwedish && _americanUnits.contains(unit.toLowerCase());
    if (factor == 1 && !asSwedish) return line;
    final converted = asSwedish
        ? _convertUnits(mid * factor, unit, true)
        : null;
    final amount = TextFormatting.toSwedishHalfFraction(
      converted?.quantity ?? mid * factor,
    );
    final tail = converted == null
        ? rest
        : rest.replaceFirst(unit, converted.unit);
    return '${match[1].orEmpty()}$amount$tail';
  }

  /// Swedish count nouns in `SwedishPluralization._specialCases` that are not
  /// in `SwedishPluralization.irregularPlurals`.
  static const Set<String> _extraSwedishCountNouns = {
    'burk',
    'påse',
    'förpackning',
    'ask',
  };

  /// Formats a unitless counted ingredient without adding Swedish plural
  /// endings to unknown or English words (e.g. "½ leek", not "½ leekar"),
  /// and keeps fractional amounts in (0, 1] singular ("½ morot", "½ lime").
  static String _formatCountedIngredient(String name, double quantity) {
    final qtyStr = TextFormatting.toSwedishHalfFraction(quantity);
    if (quantity > 0 && quantity <= 1.0) {
      return '$qtyStr $name';
    }
    final lower = name.trim().toLowerCase();
    // Multi-word inputs are already guarded inside SwedishPluralization
    // (it preserves measurement units and leaves unknown nouns as written).
    if (lower.contains(' ')) {
      return SwedishPluralization.formatIngredient(name, quantity);
    }
    if (englishIngredientNames.containsKey(lower)) {
      return '$qtyStr $name';
    }
    if (lower.endsWith('platt') ||
        SwedishPluralization.irregularPlurals.containsKey(lower) ||
        _extraSwedishCountNouns.contains(lower) ||
        (lower.endsWith('a') && lower.length > 1)) {
      return SwedishPluralization.formatIngredient(name, quantity);
    }
    return '$qtyStr $name';
  }

  /// Scales a single ingredient by the given scale factor
  static String _scaleIndividualIngredient(
    String ingredient,
    double scaleFactor,
    bool convertToSwedish,
  ) {
    if (ingredient.trim().isEmpty) return ingredient;

    final ranged = _scaleRange(ingredient, scaleFactor, convertToSwedish);
    if (ranged != null) return ranged;

    final parsed = IngredientParser.parseIngredient(ingredient);

    // A line with no amount stays as written: the parser answers 1 for it,
    // and lowercases the name, so the name is compared without case.
    if ((parsed.quantity == 1.0 &&
            parsed.unit.isEmpty &&
            parsed.name == ingredient.trim().toLowerCase()) ||
        (IngredientParser.statedQuantity(ingredient, parsed.quantity) == null &&
            !_decimalOne.hasMatch(ingredient))) {
      return ingredient;
    }

    // Scale the quantity
    final scaledQuantity = parsed.quantity * scaleFactor;

    final converted = _convertUnits(
      scaledQuantity,
      parsed.unit,
      convertToSwedish,
    );

    // Format with Swedish fractions and units
    final formattedQuantity = TextFormatting.toSwedishHalfFraction(
      converted.quantity,
    );

    // Build together again
    if (converted.unit.isNotEmpty) {
      return '$formattedQuantity ${converted.unit} ${parsed.name}';
    } else {
      // Use pluralization for ingredients without unit
      return _formatCountedIngredient(parsed.name, scaledQuantity);
    }
  }
}
