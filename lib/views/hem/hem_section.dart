// lib/views/hem/hem_section.dart
//
// HEM-HERO (package 6): the top of Hem, above the recipe library.
//
// Interpretations:
// * "Visa sparad plan" opens the week menu (the Meny tab); no drawing shows
//   where it leads.
// * The ink band takes surface.ink in both modes (tokens.json:112-115); what
//   stands on it takes its on-ink values (see _TonightCard).
// * The buttons keep the 48 dp touch target (tokens.json touchTarget.min)
// * The build differs from the drawings, for lack of a token
//   that carries both drawn values:
//   - The #hemladdar skeleton and the #hemtom allergy note are drawn in
//     --r04slot-836 / -832, #E6EAD9 light and #24382C dark. No token has
//     that pair; they are built as surface.raised (primaryContainer).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/widgets/home/hem_swap_action.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/viewmodels/cookbook_viewmodel.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/views/hem/hem_not_tonight.dart';
import 'package:butlery/views/hem/hem_plan_states.dart';
import 'package:butlery/views/hem/hem_week_review.dart';
import 'package:butlery/widgets/common/butlery_focus_ring.dart';
import 'package:butlery/widgets/common/state/butlery_section_state.dart';
import 'package:butlery/widgets/guest/guest_hem_intro.dart';
import 'package:butlery/widgets/social/household_now.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';

/// The greeting for the hour of [now]: 05–11 "God
/// morgon", 11–17 "Hej", 17–22 "God kväll", 22–05 "God natt".
String hemGreeting(AppLocalizations l10n, DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 11) return l10n.hemGreetingMorning;
  if (h >= 11 && h < 17) return l10n.hemGreetingDay;
  if (h >= 17 && h < 22) return l10n.hemGreetingEvening;
  return l10n.hemGreetingNight;
}

/// The first name out of a profile's display name, or null when there is
/// none ("saknas det står bara hälsningen").
String? hemFirstName(String? displayName) {
  final trimmed = displayName.orEmpty().trim();
  if (trimmed.isEmpty) return null;
  return trimmed.split(RegExp(r'\s+')).first;
}

/// "Torsdag 9 juli": the weekday written out, no full stop, no year
String hemDate(BuildContext context, DateTime now) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final text = DateFormat('EEEE d MMMM', locale).format(now);
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// The top of Hem: the greeting and what the week's plan says about tonight.
class HemSection extends StatelessWidget {
  const HemSection({
    required this.viewModel,
    required this.now,
    required this.firstName,
    required this.libraryEmpty,
    required this.isOnline,
    required this.onStartCooking,
    required this.onOpenMenu,
    super.key,
  });

  final HemViewModel viewModel;

  /// The time the greeting and date are for.
  final DateTime now;

  /// The profile's first name, or null.
  final String? firstName;

  /// The library has no recipes: the greeting is "Välkommen" and the plan
  /// is not shown (row 4; #hemtom).
  final bool libraryEmpty;

  /// Whether the device is online; offline, the plan carries its fetch time.
  final bool isOnline;

  final ValueChanged<Recipe> onStartCooking;

  /// Opens the week menu ("Byt rätt", "Visa sparad plan").
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([viewModel, viewModel.dinnerMover]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const GuestHemIntro(),
          HemGreeting(now: now, firstName: firstName, welcome: libraryEmpty),
          // Not const: a parent rebuild is what re-reads the friend groups.
          // ignore: prefer_const_constructors
          if (!libraryEmpty) HemHousehold(),
          if (!libraryEmpty) ..._plan(context),
        ],
      ),
    );
  }

  List<Widget> _plan(BuildContext context) {
    switch (viewModel.status) {
      case HemPlanStatus.loading:
        return const [HemPlanLoading()];
      case HemPlanStatus.failed:
        // readWeek cannot tell offline from denied, so only what happened is
        // said (content-style-guide.md, the three-part error).
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.layoutMargin,
              AppDimensions.space16,
              AppDimensions.layoutMargin,
              0,
            ),
            child: ButlerySectionState.error(
              message: context.l10n.hemPlanErrorWhat,
              actionLabel: context.l10n.commonRetry,
              onAction: viewModel.load,
              secondaryLabel: context.l10n.hemShowSavedPlan,
              onSecondary: onOpenMenu,
            ),
          ),
        ];
      case HemPlanStatus.ready:
        final hero = viewModel.hero;
        if (hero == null) return [_place()];
        final fetchedAt = viewModel.fetchedAt;
        return [
          const SizedBox(height: AppDimensions.space8),
          HemTonightCard(
            hero: hero,
            onStartCooking: onStartCooking,
            onSwap: hero.isSuggestion
                ? viewModel.nextSuggestion
                : () => unawaited(swapPlannedHemDish(context, viewModel)),
            canSwap: hero.isSuggestion
                ? viewModel.canSwapSuggestion
                : viewModel.canSwapDish,
            cooksTonight: viewModel.cooksTonight,
            onNotTonight: viewModel.dinnerMover.canMove
                ? () => unawaited(
                    moveTonightDinner(context, viewModel.dinnerMover),
                  )
                : null,
          ),
          if (!isOnline && fetchedAt != null)
            HemFetchedAtLine(fetchedAt: fetchedAt),
          _place(),
        ];
    }
  }

  /// The one place under Ikväll: the moved-dinner band, else Hur gick veckan.
  Widget _place() =>
      (viewModel.dinnerMover.moved != null ||
          viewModel.dinnerMover.struck != null)
      ? HemDinnerMovedBand(mover: viewModel.dinnerMover)
      : HemWeekReview(hem: viewModel);
}

/// The date line and the greeting (#hemrecept :128-131; #hemtom :101-102).
class HemGreeting extends StatelessWidget {
  const HemGreeting({
    required this.now,
    required this.firstName,
    required this.welcome,
    super.key,
  });

  final DateTime now;
  final String? firstName;

  /// The empty state's "Välkommen" in place of the greeting by the clock.
  final bool welcome;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final greeting = welcome ? l10n.hemGreetingWelcome : hemGreeting(l10n, now);
    final name = firstName;
    final date = hemDate(context, now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space24,
        AppDimensions.layoutMargin,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drawn in capitals (text-transform); read as written.
          Semantics(
            label: date,
            child: ExcludeSemantics(
              child: Text(
                date.toUpperCase(),
                key: const ValueKey('hem-date'),
                // text.secondary: #5B6959 light, #A9B2A0 dark
                // (tokens.json:62-65), colorScheme.onSurfaceVariant.
                style: AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurfaceVariant,
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Semantics(
            header: true,
            child: Text(
              name == null
                  ? greeting
                  : l10n.hemGreetingWithName(greeting, name),
              key: const ValueKey('hem-greeting'),
              // Display compact 26/700 in text.primary (onSurface).
              style: AppTextStyles.displaySmall.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// The ink "Ikväll" band (#hemrecept :133-141).
///
/// Colours on surface.ink, the same in both modes:
/// * surface: surface.ink #24382C, colorScheme.primary in both schemes
///   (tokens.json:112-115);
/// * eyebrow: context.modeColors.accentOnInk (#hemrecept :134 draws #e09d50
///   light, #dca968 dark);
/// * the dot and "Börja laga": action.primary saffron #D68523 with
///   text.onActionPrimary #17251D (tokens.json:137-140, :81-85);
/// * title and "Byt rätt": paper #F5F4ED, colorScheme.onPrimary;
/// * "Byt rätt" outline: paper at the on-ink 0.35 step (tokens.json:40-53),
///   drawn `rgba(245,244,237,.35)`;
/// * pantry line: #A9B2A0, AppModeColors.textSecondaryOnInk, drawn
///   `color:#93a48d`;
/// * focus rings: paper, as on every dark surface (tokens.json:155-160).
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
    final label = hero.isTonight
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
    final swap = canSwap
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
                          label: l10n.hemStartCooking,
                          minimumSize: const Size(
                            0,
                            AppDimensions.minTouchTarget,
                          ),
                          onPressed: () => onStartCooking(recipe),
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
