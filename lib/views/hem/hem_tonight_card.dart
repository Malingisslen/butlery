// lib/views/hem/hem_tonight_card.dart
//
// The ink "Ikväll" card at the top of Hem.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/cookbook_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';
import 'package:butlery/widgets/common/butlery_focus_ring.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';

/// The ink "Ikväll" band (#hemrecept).
///
/// Colours on surface.ink, the same in both modes:
/// * surface: surface.ink #24382C, colorScheme.primary in both schemes;
/// * eyebrow: context.modeColors.accentOnInk (#hemrecept draws #e09d50
///   light, #dca968 dark);
/// * the dot and "Börja laga": action.primary saffron #D68523 with
///   text.onActionPrimary #17251D;
/// * title and "Byt rätt": paper #F5F4ED, colorScheme.onPrimary;
/// * "Byt rätt" outline: paper at the on-ink 0.35 step,
///   drawn `rgba(245,244,237,.35)`;
/// * pantry line: #A9B2A0, AppModeColors.textSecondaryOnInk, drawn
///   `color:#93a48d`;
/// * focus rings: paper, as on every dark surface.
class HemTonightCard extends StatelessWidget {
  const HemTonightCard({
    required this.hero,
    required this.onStartCooking,
    required this.onSwap,
    this.canSwap = true,
    this.cooksTonight = false,
    this.onNotTonight,
    super.key,
  });

  final HemHero hero;
  final ValueChanged<Recipe> onStartCooking;
  final VoidCallback onSwap;

  /// False for a suggestion with nothing else to change to.
  final bool canSwap;

  /// The signed-in person is the cook of tonight's dish.
  final bool cooksTonight;

  /// "Inte i kväll"; null hides the button.
  final VoidCallback? onNotTonight;

  static const Key notTonightKey = ValueKey('hem-not-tonight');
  static const Key startCookingKey = ValueKey('hem-start-cooking');
  static const Key swapKey = ValueKey('hem-swap-dish');
  static const Key cardKey = ValueKey('hem-tonight-card');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final recipe = hero.recipe;
    final paper = cs.onPrimary;
    final entry = hero.entry;
    final minutes = recipe?.timeMinutes;
    final label =
        hero.forTonight && minutes != null && minutes <= hemQuickMinutes
        ? l10n.hemQuickTonight
        : hero.isTonight
        ? l10n.hemTonight
        : entry == null
        ? l10n.hemSuggestion
        : _weekday(context, entry.day.isoWeekday);
    final meta = [
      label,
      if (recipe?.timeMinutes != null)
        l10n.hemMetaMinutes(recipe!.timeMinutes!),
      if (recipe?.portions != null) l10n.hemMetaPortions(recipe!.portions!),
      if (cooksTonight) l10n.hemCookingTonight,
    ].join(' · ');

    final photo = recipe == null ? null : CookbookViewModel.recipePhoto(recipe);
    // After "Inte i kväll" the swap is a named button beside "Laga den".
    final swap = canSwap && !hero.forTonight
        ? AppIconButton(
            key: swapKey,
            outlinedOnInk: true,
            icon: ButleryIcons.swapHorizontal,
            semanticLabel: hero.isSuggestion
                ? l10n.hemSwapSuggestion
                : l10n.hemSwapDish,
            onPressed: onSwap,
          )
        : null;

    final metaLine = Semantics(
      label: meta,
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ButleryDisc(
              size: AppDimensions.hemMarkerDiscSize,
              color: cs.secondary,
            ),
            const SizedBox(width: AppDimensions.space8),
            Expanded(
              child: Text(
                meta.toUpperCase(),
                style: AppTextStyles.labelMedium.copyWith(
                  color: context.modeColors.accentOnInk,
                  letterSpacing: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      key: cardKey,
      color: cs.primary,
      constraints: const BoxConstraints(minHeight: _bandHeight),
      child: Stack(
        children: [
          if (photo != null) ...[
            Positioned.fill(child: NetworkImageWidget(imageUrl: photo)),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      cs.primary.withValues(alpha: _scrimTop),
                      cs.primary.withValues(alpha: _scrimBottom),
                    ],
                  ),
                ),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.layoutMargin,
              AppDimensions.space12,
              AppDimensions.layoutMargin,
              AppDimensions.space12,
            ),
            child: FocusRingSurface(
              brightness: Brightness.dark,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isLargeText(context) && swap != null) ...[
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: swap,
                    ),
                    metaLine,
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: swap == null ? 0 : AppDimensions.space12,
                            ),
                            child: metaLine,
                          ),
                        ),
                        if (swap != null) ...[
                          const SizedBox(width: AppDimensions.space8),
                          swap,
                        ],
                      ],
                    ),
                  const SizedBox(height: AppDimensions.space4),
                  Text(
                    (recipe?.title ?? entry?.recipeTitle).orEmpty(),
                    key: const ValueKey('hem-tonight-title'),
                    style: AppTextStyles.headlineSmall.copyWith(color: paper),
                  ),
                  const SizedBox(height: AppDimensions.space8),
                  Wrap(
                    spacing: AppDimensions.space8,
                    runSpacing: AppDimensions.space8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (recipe != null)
                        HeroButton(
                          key: startCookingKey,
                          label: hero.forTonight
                              ? l10n.hemCookIt
                              : l10n.hemStartCooking,
                          minimumSize: const Size(
                            0,
                            AppDimensions.minTouchTarget,
                          ),
                          onPressed: () => onStartCooking(recipe),
                        ),
                      if (hero.forTonight && canSwap)
                        ActionButtons.actionButton(
                          context,
                          key: swapKey,
                          label: l10n.hemSwapSuggestion,
                          style: ActionButtonStyle.outlinedOnInk,
                          onPressed: onSwap,
                        ),
                      if (onNotTonight != null)
                        ActionButtons.actionButton(
                          context,
                          key: notTonightKey,
                          label: l10n.hemNotTonight,
                          style: ActionButtonStyle.outlinedOnInk,
                          onPressed: onNotTonight,
                        ),
                      if (hero.allInPantry)
                        Text(
                          l10n.hemAllInPantry,
                          key: const ValueKey('hem-all-in-pantry'),
                          style: AppTextStyles.labelMedium.copyWith(
                            color: AppModeColors.textSecondaryOnInk(),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const double _bandHeight = 150;
  // The title is paper on a photo of unknown brightness; the scrim ends
  // near-opaque ink so the buttons keep their ink-surface contrast.
  static const double _scrimTop = 0.6;
  static const double _scrimBottom = 0.92;

  static String _weekday(BuildContext context, int isoWeekday) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    // 2024-01-01 is a Monday.
    final day = DateTime(2024, 1, isoWeekday);
    final text = DateFormat('EEEE', locale).format(day);
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }
}
