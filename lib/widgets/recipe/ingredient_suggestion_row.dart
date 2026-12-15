// lib/widgets/recipe/ingredient_suggestion_row.dart
//
// The red line under an ingredient the household cannot eat: "Innehåller X.
// Byt till Y", one tap swaps (spår B skiva 4, PR 1b).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/error_text_style.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';

/// What the row shows once the lookups are done.
@immutable
class IngredientSuggestion {
  const IngredientSuggestion({required this.allergens, required this.swap});

  /// The household's allergens the ingredient itself contains.
  final List<String> allergens;

  /// A substitute the safety filter let through.
  final IngredientSubstitution swap;
}

/// Looks up whether [ingredientName] contains an allergen the household
/// tracks and, if so, the first safe substitute. Null whenever any step is
/// unsure, so the page shows no row rather than a wrong one.
Future<IngredientSuggestion?> findIngredientSuggestion({
  required String ingredientName,
  required Set<String> allergenKeys,
  required SubstitutionSafetyFilter filter,
  required SubstitutionSuggestionService suggestions,
}) async {
  if (allergenKeys.isEmpty) return null;
  final reading = await filter.containedKeys(
    ingredientName: ingredientName,
    allergenKeys: allergenKeys,
  );
  if (reading is! IngredientAllergenContains || !reading.lineIdentified) {
    return null;
  }
  final candidates = await suggestions.suggestFor(ingredientName);
  if (candidates.isEmpty) return null;
  final safe = await filter.safeFor(
    candidates: candidates,
    allergenKeys: allergenKeys,
  );
  if (safe.isEmpty) return null;
  return IngredientSuggestion(
    allergens: reading.keys.toList(),
    swap: safe.first,
  );
}

/// The recipe line with the ingredient name replaced and the amount and unit
/// kept as written. Falls back to the substitute's name alone when the parsed
/// name cannot be found in the line.
String swappedIngredientLine(String rawLine, IngredientSubstitution swap) {
  final name = IngredientParser.parseIngredient(rawLine).name;
  if (name.isEmpty) return swap.name;
  final at = rawLine.toLowerCase().indexOf(name.toLowerCase());
  if (at < 0) return swap.name;
  return rawLine.replaceRange(at, at + name.length, swap.name);
}

class IngredientSuggestionRow extends StatefulWidget {
  const IngredientSuggestionRow({
    super.key,
    required this.ingredientName,
    required this.allergenKeys,
    required this.onSwap,
    this.filter,
    this.suggestions,
  });

  /// The ingredient line as written; the amount is parsed away by the filter.
  final String ingredientName;
  final Set<String> allergenKeys;

  /// Called with the substitute when the row is tapped.
  final ValueChanged<IngredientSubstitution> onSwap;

  final SubstitutionSafetyFilter? filter;
  final SubstitutionSuggestionService? suggestions;

  @override
  State<IngredientSuggestionRow> createState() =>
      _IngredientSuggestionRowState();
}

class _IngredientSuggestionRowState extends State<IngredientSuggestionRow> {
  IngredientSuggestion? _suggestion;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(IngredientSuggestionRow old) {
    super.didUpdateWidget(old);
    if (old.ingredientName != widget.ingredientName ||
        old.allergenKeys != widget.allergenKeys) {
      _suggestion = null;
      _load();
    }
  }

  Future<void> _load() async {
    final filter =
        widget.filter ?? ServiceLocator.tryGet<SubstitutionSafetyFilter>();
    final suggestions =
        widget.suggestions ??
        ServiceLocator.tryGet<SubstitutionSuggestionService>();
    if (filter == null || suggestions == null) return;
    final name = widget.ingredientName;
    final keys = widget.allergenKeys;
    IngredientSuggestion? found;
    try {
      found = await findIngredientSuggestion(
        ingredientName: name,
        allergenKeys: keys,
        filter: filter,
        suggestions: suggestions,
      );
    } catch (_) {
      found = null;
    }
    if (!mounted ||
        name != widget.ingredientName ||
        keys != widget.allergenKeys) {
      return;
    }
    setState(() => _suggestion = found);
  }

  @override
  Widget build(BuildContext context) {
    final suggestion = _suggestion;
    if (suggestion == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final lead = context.l10n.ingredientSuggestionLead(
      suggestion.allergens.join(', '),
    );
    final base = errorTextStyle(cs, onRaised: true);
    return Semantics(
      label: context.l10n.a11yApplySubstitution,
      button: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: () => widget.onSwap(suggestion.swap),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: ColoredBox(
              color: context.modeColors.surfaceTintDanger,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.space8,
                  horizontal: AppDimensions.space12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: base,
                          children: [
                            TextSpan(text: '$lead '),
                            TextSpan(
                              text: suggestion.swap.name,
                              style: AppTextStyles.bodySmallBold.copyWith(
                                color: base.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space8),
                    ButleryIcon(
                      ButleryIcons.swapHorizontal,
                      size: AppDimensions.iconSizeS,
                      color: base.color,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
