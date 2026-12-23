import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/badges/unified_badge.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// BUT-202: Bottom sheet shown on long-press of an ingredient row in cooking
/// mode.
///
/// Kept pure-UI so it can be widget-tested without touching the cooking
/// view graph — callers inject the suggestions list + a replace callback.
class SubstitutionBottomSheet extends StatelessWidget {
  final String ingredientName;
  final List<IngredientSubstitution> suggestions;

  /// BUT-1360: when true AND [suggestions] is empty, the empty state explains
  /// that suggestions are unavailable offline instead of showing the generic
  /// "no suggestions" copy. Ignored when there are cached suggestions to show.
  final bool isOffline;

  /// Invoked when the user taps "Byt i receptet" on a chosen substitute.
  /// Receives the selected suggestion. The sheet pops itself before the
  /// callback runs, so callers don't need to manage dismissal.
  final ValueChanged<IngredientSubstitution>? onReplace;

  /// Set when the swap cannot be written: the suggestions are still shown,
  /// with this text instead of a button that could only fail.
  final String? cannotReplaceReason;

  const SubstitutionBottomSheet({
    super.key,
    required this.ingredientName,
    required this.suggestions,
    this.isOffline = false,
    this.onReplace,
    this.cannotReplaceReason,
  });

  /// Convenience helper: opens the sheet. Returns the selected substitute
  /// if the user tapped "Byt i receptet", otherwise null.
  static Future<IngredientSubstitution?> show({
    required BuildContext context,
    required String ingredientName,
    required List<IngredientSubstitution> suggestions,
    bool isOffline = false,
    String? cannotReplaceReason,
  }) {
    return showButlerySheet<IngredientSubstitution>(
      context: context,
      builder: (ctx) => SubstitutionBottomSheet(
        ingredientName: ingredientName,
        suggestions: suggestions,
        isOffline: isOffline,
        cannotReplaceReason: cannotReplaceReason,
        onReplace: (chosen) => Navigator.of(ctx).pop(chosen),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.layoutMargin,
          vertical: AppDimensions.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.l10n.outOfIngredientTitle(ingredientName),
              style: AppTextStyles.titleLargeBold.copyWith(
                color: cs.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: AppDimensions.space16),
            if (cannotReplaceReason != null && suggestions.isNotEmpty) ...[
              Text(
                cannotReplaceReason!,
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: AppDimensions.space8),
            ],
            if (suggestions.isEmpty)
              _NoSuggestionsBody(isOffline: isOffline)
            else
              // A long list must still reach Avbryt, so the card scrolls.
              Flexible(
                child: SingleChildScrollView(
                  child: ButlerySheetCard(
                    margin: false,
                    rows: [
                      for (final s in suggestions)
                        _SuggestionRow(
                          suggestion: s,
                          onReplace: cannotReplaceReason == null
                              ? () => onReplace?.call(s)
                              : null,
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: AppDimensions.space8),
            _CancelButton(
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  final IngredientSubstitution suggestion;
  final VoidCallback? onReplace;

  const _SuggestionRow({
    required this.suggestion,
    required this.onReplace,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  suggestion.name,
                  style: AppTextStyles.bodyLargeBold.copyWith(
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: AppDimensions.space8),
              _RatioBadge(ratio: suggestion.ratio),
            ],
          ),
          if (suggestion.context != null && suggestion.context!.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space4),
            Text(
              suggestion.context!,
              style: AppTextStyles.bodySmall.copyWith(
                color: context.modeColors.iconMuted,
              ),
            ),
          ],
          if (onReplace != null) const SizedBox(height: AppDimensions.space8),
          if (onReplace != null)
            SizedBox(
              height: AppDimensions.minTouchTarget,
              child: Material(
                color: cs.primary,
                // Square — sharp corners everywhere.
                borderRadius: BorderRadius.zero,
                child: Semantics(
                  label: context.l10n.a11yReplaceWithSubstitute(
                    suggestion.name,
                  ),
                  button: true,
                  child: PressFill(
                    surface: PressSurface.ink,
                    child: InkWell(
                      onTap: onReplace,
                      child: Center(
                        child: Text(
                          context.l10n.replaceInRecipe,
                          style: AppTextStyles.titleBold.copyWith(
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RatioBadge extends StatelessWidget {
  final double ratio;

  const _RatioBadge({required this.ratio});

  @override
  Widget build(BuildContext context) {
    // Human-friendly formatting: 1:1 for unity, integer % otherwise.
    // Rationale: mixed ratios surface the numeric value; an exact 1.0 reads
    // more naturally as "1:1" on a recipe card than "100%".
    final label = ratio == 1.0 ? '1:1' : '${(ratio * 100).round()}%';
    return UnifiedBadge.status(label: label);
  }
}

class _NoSuggestionsBody extends StatelessWidget {
  /// BUT-1360: offline → explain unavailability rather than the generic
  /// "no suggestions" copy, and hide the future-feature CTA (it can't work
  /// offline either).
  final bool isOffline;

  const _NoSuggestionsBody({this.isOffline = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StateWidget.empty(
          title: isOffline
              ? context.l10n.substitutionsOfflineMessage
              : context.l10n.noSubstitutionSuggestions,
          icon: isOffline ? ButleryIcons.wifiOff : ButleryIcons.searchOff,
        ),
        if (!isOffline) ...[
          const SizedBox(height: AppDimensions.space8),
          // Disabled — future feature (user-submitted substitutes).
          SizedBox(
            height: AppDimensions.minTouchTarget,
            child: Material(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.zero,
              child: InkWell(
                // null onTap = disabled; kept as a visual placeholder.
                onTap: null,
                child: Center(
                  child: Text(
                    context.l10n.suggestAlternative,
                    style: AppTextStyles.titleMedium.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CancelButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _CancelButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: AppDimensions.minTouchTarget,
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          label: context.l10n.commonCancel,
          button: true,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: onPressed,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.fromBorderSide(
                    BorderSide(
                      color: context.modeColors.iconMuted,
                      width: AppDimensions.borderWidthStandard,
                    ),
                  ),
                ),
                child: Text(
                  context.l10n.commonCancel,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
